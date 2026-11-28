import Combine
import Foundation

/// The single place tasks change. Views read from it; every change is saved.
@MainActor
public final class TaskStore: ObservableObject {
    @Published public private(set) var tasks: [TaskItem]
    /// Start of the current day (4 am). Changes when a new day begins,
    /// which makes views recompute carried-over labels and drop yesterday's closed items.
    @Published public private(set) var currentDayStart: Date

    public let clock: DayClock
    private let fileStore: JSONFileStore?
    private let nowProvider: () -> Date
    private var pendingSave: DispatchWorkItem?

    /// `initialTasks` is for previews and tests; normally tasks come from `fileStore`.
    public init(
        fileStore: JSONFileStore?,
        clock: DayClock = DayClock(),
        now: @escaping () -> Date = Date.init,
        initialTasks: [TaskItem]? = nil
    ) {
        self.fileStore = fileStore
        self.clock = clock
        self.nowProvider = now
        self.tasks = initialTasks ?? fileStore?.load() ?? []
        self.currentDayStart = clock.dayStart(containing: now())
        fileStore?.backUpIfNeeded(today: now(), calendar: clock.calendar)
    }

    public var now: Date { nowProvider() }
    public var openCount: Int { DayStats.openCount(tasks) }
    public var todayItems: [TaskItem] { DayStats.todayList(tasks, now: now, clock: clock) }
    public func carriedDays(_ task: TaskItem) -> Int { DayStats.carriedDays(task, now: now, clock: clock) }
    public func history(limit: Int = 90) -> [DaySummary] { DayStats.history(tasks, now: now, clock: clock, limit: limit) }

    /// Call periodically and on wake. Publishes only when the day has actually changed.
    public func refreshDay() {
        let start = clock.dayStart(containing: now)
        if start != currentDayStart {
            currentDayStart = start
            fileStore?.backUpIfNeeded(today: now, calendar: clock.calendar)
        }
    }

    // MARK: - Changes

    /// Adds a task, optionally with a reminder `remindInMinutes` from now.
    @discardableResult
    public func add(_ title: String, remindInMinutes: Int? = nil) -> TaskItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let now = self.now
        let remindAt = remindInMinutes.flatMap { $0 > 0 ? now.addingTimeInterval(TimeInterval($0 * 60)) : nil }
        let task = TaskItem(title: trimmed, createdAt: now, remindAt: remindAt)
        tasks.append(task)
        scheduleSave()
        return task
    }

    /// Sets a reminder `minutes` from now, or removes it when `minutes` is nil.
    public func setReminder(_ id: TaskItem.ID, inMinutes minutes: Int?) {
        mutate(id) { task, now in
            task.remindAt = minutes.flatMap { $0 > 0 ? now.addingTimeInterval(TimeInterval($0 * 60)) : nil }
        }
    }

    /// Open tasks with a reminder still to come.
    public var pendingReminders: [TaskItem] {
        let now = self.now
        return tasks.filter { $0.pendingReminder(now: now) != nil }
    }

    /// Open → closed, closed → open. Deleted tasks are left alone.
    public func toggleClosed(_ id: TaskItem.ID) {
        mutate(id) { task, now in
            guard task.deletedAt == nil else { return }
            task.closedAt = task.closedAt == nil ? now : nil
        }
    }

    public func delete(_ id: TaskItem.ID) {
        mutate(id) { task, now in
            if task.deletedAt == nil { task.deletedAt = now }
        }
    }

    public func restore(_ id: TaskItem.ID) {
        mutate(id) { task, _ in task.deletedAt = nil }
    }

    public func rename(_ id: TaskItem.ID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate(id) { task, _ in task.title = trimmed }
    }

    /// Writes any pending change immediately (call on quit).
    public func flush() {
        guard let pendingSave else { return }
        pendingSave.cancel()
        self.pendingSave = nil
        saveNow()
    }

    // MARK: - Private

    private func mutate(_ id: TaskItem.ID, _ change: (inout TaskItem, Date) -> Void) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        var task = tasks[index]
        let before = task
        let now = self.now
        change(&task, now)
        guard task != before else { return }
        task.updatedAt = now
        tasks[index] = task
        scheduleSave()
    }

    private func scheduleSave() {
        guard fileStore != nil else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingSave = nil
                self?.saveNow()
            }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func saveNow() {
        do {
            try fileStore?.save(tasks)
        } catch {
            NSLog("Alfred: save failed: \(error)")
        }
    }
}
