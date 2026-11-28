import Foundation

/// One to-do. Carry-over and daily history are derived from these dates,
/// so a task is never copied from one day to the next.
public struct TaskItem: Codable, Identifiable, Equatable, Sendable {
    public enum Status: Sendable { case open, closed, deleted }

    public let id: UUID
    public var title: String
    public let createdAt: Date
    /// Set when ticked off. `nil` while open.
    public var closedAt: Date?
    /// Set when deleted. Deleted tasks stay in history and show greyed out with a skull.
    public var deletedAt: Date?
    /// When to send a reminder notification. Only fires while the task is open.
    public var remindAt: Date?
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date,
        closedAt: Date? = nil,
        deletedAt: Date? = nil,
        remindAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.closedAt = closedAt
        self.deletedAt = deletedAt
        self.remindAt = remindAt
        self.updatedAt = deletedAt ?? closedAt ?? createdAt
    }

    public var status: Status {
        if deletedAt != nil { return .deleted }
        if closedAt != nil { return .closed }
        return .open
    }

    /// The reminder time if it is still to come and the task is open.
    public func pendingReminder(now: Date) -> Date? {
        guard status == .open, let remindAt, remindAt > now else { return nil }
        return remindAt
    }
}
