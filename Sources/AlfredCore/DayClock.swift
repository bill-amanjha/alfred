import Foundation

/// Works out "which day is it" when a day runs from 4 am to 4 am,
/// so anything done at 1 am still counts towards the previous day.
public struct DayClock: Sendable {
    public var calendar: Calendar
    /// Hour (local time) at which a new day starts.
    public var startHour: Int

    public init(calendar: Calendar = .current, startHour: Int = 4) {
        self.calendar = calendar
        self.startHour = startHour
    }

    /// The calendar date (at midnight) that names the day `date` belongs to.
    /// For example 28 Nov 01:30 → 27 Nov.
    public func label(for date: Date) -> Date {
        let shifted = calendar.date(byAdding: .hour, value: -startHour, to: date) ?? date
        return calendar.startOfDay(for: shifted)
    }

    /// The instant the day containing `date` began (that day's 4 am).
    public func dayStart(containing date: Date) -> Date {
        let midnight = label(for: date)
        return calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: midnight) ?? midnight
    }

    /// The instant the next day begins.
    public func dayEnd(containing date: Date) -> Date {
        let start = dayStart(containing: date)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }

    /// Whether `date` falls in the day that starts at `dayStart` (end exclusive).
    public func isDate(_ date: Date, inDayStarting dayStart: Date) -> Bool {
        date >= dayStart && date < dayEnd(containing: dayStart)
    }

    /// Whole days between two instants, counted in 4 am days.
    public func daysBetween(_ from: Date, _ to: Date) -> Int {
        calendar.dateComponents([.day], from: label(for: from), to: label(for: to)).day ?? 0
    }

    /// Start of the day `offset` days before the day containing `date`.
    public func dayStart(daysBefore offset: Int, from date: Date) -> Date {
        let start = dayStart(containing: date)
        return calendar.date(byAdding: .day, value: -offset, to: start) ?? start
    }
}
