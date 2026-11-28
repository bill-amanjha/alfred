import Foundation

/// What happened on one day.
public struct DaySummary: Identifiable, Equatable, Sendable {
    public var id: Date { start }
    /// When the day began (4 am).
    public let start: Date
    /// Calendar date naming the day, for display.
    public let label: Date
    public let added: [TaskItem]
    public let closed: [TaskItem]
    public let deleted: [TaskItem]
    /// Tasks still open when the day ended (or right now, for today).
    public let openAtEnd: Int
}

/// Pure functions over the task list. Nothing here touches disk or the clock.
public enum DayStats {
    /// Tasks counted on the badge.
    public static func openCount(_ tasks: [TaskItem]) -> Int {
        tasks.reduce(0) { $0 + ($1.status == .open ? 1 : 0) }
    }

    /// What the overlay shows for today: every open task (including ones carried over),
    /// then tasks closed today, then tasks deleted today.
    /// Closed or deleted tasks from earlier days drop off.
    public static func todayList(_ tasks: [TaskItem], now: Date, clock: DayClock) -> [TaskItem] {
        let today = clock.dayStart(containing: now)
        let open = tasks.filter { $0.status == .open }
            .sorted { $0.createdAt < $1.createdAt }
        let closed = tasks.filter {
            $0.status == .closed && clock.isDate($0.closedAt!, inDayStarting: today)
        }.sorted { $0.closedAt! < $1.closedAt! }
        let deleted = tasks.filter {
            $0.status == .deleted && clock.isDate($0.deletedAt!, inDayStarting: today)
        }.sorted { $0.deletedAt! < $1.deletedAt! }
        return open + closed + deleted
    }

    /// How many days an open task has been carried over (0 = added today).
    public static func carriedDays(_ task: TaskItem, now: Date, clock: DayClock) -> Int {
        max(0, clock.daysBetween(task.createdAt, now))
    }

    public static func summary(forDayStarting start: Date, tasks: [TaskItem], now: Date, clock: DayClock) -> DaySummary {
        let end = min(clock.dayEnd(containing: start), max(now, start))
        let inDay: (Date?) -> Bool = { date in
            guard let date else { return false }
            return clock.isDate(date, inDayStarting: start)
        }
        let added = tasks.filter { inDay($0.createdAt) }.sorted { $0.createdAt < $1.createdAt }
        let closed = tasks.filter { inDay($0.closedAt) }.sorted { $0.closedAt! < $1.closedAt! }
        let deleted = tasks.filter { inDay($0.deletedAt) }.sorted { $0.deletedAt! < $1.deletedAt! }
        let openAtEnd = tasks.filter { task in
            task.createdAt < end
                && (task.closedAt.map { $0 >= end } ?? true)
                && (task.deletedAt.map { $0 >= end } ?? true)
        }.count
        return DaySummary(
            start: start,
            label: clock.label(for: start),
            added: added,
            closed: closed,
            deleted: deleted,
            openAtEnd: openAtEnd
        )
    }

    /// Newest first, from today back to the day of the oldest task, at most `limit` days.
    public static func history(_ tasks: [TaskItem], now: Date, clock: DayClock, limit: Int = 90) -> [DaySummary] {
        guard let oldest = tasks.map(\.createdAt).min() else { return [] }
        let span = min(limit - 1, max(0, clock.daysBetween(oldest, now)))
        return (0...span).map { offset in
            summary(
                forDayStarting: clock.dayStart(daysBefore: offset, from: now),
                tasks: tasks, now: now, clock: clock
            )
        }
    }
}
