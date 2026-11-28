import AlfredCore
import AppKit
import Combine
import UserNotifications

/// Turns task reminders into macOS notifications, with "Mark Done" and "Snooze 10 min" buttons.
/// If notifications aren't allowed, it falls back to an alert from Alfred while the app is running.
@MainActor
final class ReminderScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderScheduler()

    private static let category = "TASK_REMINDER"
    private static let doneAction = "MARK_DONE"
    private static let snoozeAction = "SNOOZE_10"
    private static let prefix = "task-"

    private weak var store: TaskStore?
    private var cancellable: AnyCancellable?
    private var fallbackTimer: Timer?
    private var lastFallbackCheck = Date()
    private var authorized = false
    private var center: UNUserNotificationCenter { .current() }

    func start(store: TaskStore) {
        self.store = store
        center.delegate = self
        let done = UNNotificationAction(identifier: Self.doneAction, title: "Mark Done")
        let snooze = UNNotificationAction(identifier: Self.snoozeAction, title: "Snooze 10 min")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [done, snooze], intentIdentifiers: [])
        ])

        refreshAuthorization()
        if !store.pendingReminders.isEmpty { requestPermissionIfNeeded() }

        // Re-sync whenever tasks change (added, closed, deleted, reminder changed).
        cancellable = store.$tasks
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.sync() }
            }

        // Fallback for when notifications are off: check every 15 seconds.
        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fallbackCheck() }
        }
    }

    /// Asks for notification permission the first time a reminder is set.
    func requestPermissionIfNeeded() {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
                if let error { NSLog("Alfred: notification permission error: \(error)") }
                Task { @MainActor in
                    self.authorized = granted
                    self.sync()
                }
            }
        }
    }

    private func refreshAuthorization() {
        center.getNotificationSettings { settings in
            let ok = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            Task { @MainActor in
                self.authorized = ok
                self.sync()
            }
        }
    }

    /// Replaces Alfred's pending notifications with one per open task that has a future reminder.
    private func sync() {
        guard let store else { return }
        let now = store.now
        let wanted = store.pendingReminders
        center.getPendingNotificationRequests { requests in
            let ours = requests.map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
            Task { @MainActor in
                self.center.removePendingNotificationRequests(withIdentifiers: ours)
                guard self.authorized else { return }
                for task in wanted {
                    guard let at = task.pendingReminder(now: now) else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = "Alfred"
                    content.body = task.title
                    content.sound = .default
                    content.categoryIdentifier = Self.category
                    content.userInfo = ["taskID": task.id.uuidString]
                    let trigger = UNTimeIntervalNotificationTrigger(
                        timeInterval: max(1, at.timeIntervalSince(now)), repeats: false)
                    let request = UNNotificationRequest(
                        identifier: Self.prefix + task.id.uuidString, content: content, trigger: trigger)
                    Task {
                        do { try await self.center.add(request) }
                        catch { NSLog("Alfred: could not schedule reminder: \(error)") }
                    }
                }
            }
        }
    }

    // MARK: Notification delegate

    /// Show the banner even though Alfred counts as the running app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        guard let idString = response.notification.request.content.userInfo["taskID"] as? String,
              let id = UUID(uuidString: idString) else { return }
        await MainActor.run {
            self.handle(action: action, taskID: id)
        }
    }

    private func handle(action: String, taskID: UUID) {
        guard let store, let task = store.tasks.first(where: { $0.id == taskID }) else { return }
        switch action {
        case Self.doneAction:
            if task.status == .open { store.toggleClosed(taskID) }
        case Self.snoozeAction:
            store.setReminder(taskID, inMinutes: 10)
        default:
            break // banner clicked: nothing extra
        }
    }

    // MARK: Fallback alert

    private func fallbackCheck() {
        guard let store else { return }
        let now = store.now
        defer { lastFallbackCheck = now }
        guard !authorized else { return }
        let due = store.tasks.filter { task in
            guard task.status == .open, let at = task.remindAt else { return false }
            return at > lastFallbackCheck && at <= now
        }
        for task in due { showAlert(for: task) }
    }

    private func showAlert(for task: TaskItem) {
        NSSound(named: "Glass")?.play()
        let alert = NSAlert()
        alert.messageText = "Reminder"
        alert.informativeText = task.title
        if let icon = NSApp.applicationIconImage { alert.icon = icon }
        alert.addButton(withTitle: "Mark Done")
        alert.addButton(withTitle: "Snooze 10 min")
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: handle(action: Self.doneAction, taskID: task.id)
        case .alertSecondButtonReturn: handle(action: Self.snoozeAction, taskID: task.id)
        default: break
        }
    }
}
