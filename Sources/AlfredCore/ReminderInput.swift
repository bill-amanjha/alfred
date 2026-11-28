import Foundation

/// Reads the "remind me in" field.
public enum ReminderInput {
    /// Longest allowed reminder: one week.
    public static let maxMinutes = 7 * 24 * 60

    /// Accepts "90", "90m", "1h", "1h30", "1h 30m" and "1:30". Returns minutes,
    /// or nil for an empty, zero or unreadable value.
    public static func minutes(from raw: String) -> Int? {
        let s = raw.lowercased().replacingOccurrences(of: " ", with: "")
        guard !s.isEmpty else { return nil }

        var total: Int?
        if let n = Int(s) {
            total = n
        } else if s.hasSuffix("m"), !s.contains("h"), let n = Int(s.dropLast()) {
            total = n
        } else if s.contains(":") {
            let parts = s.split(separator: ":", omittingEmptySubsequences: false)
            if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0..<60).contains(m) {
                total = h * 60 + m
            }
        } else if let hIndex = s.firstIndex(of: "h") {
            let hours = Int(s[..<hIndex])
            var rest = s[s.index(after: hIndex)...]
            if rest.hasSuffix("m") { rest = rest.dropLast() }
            let mins = rest.isEmpty ? 0 : Int(rest)
            if let hours, let mins, (0..<60).contains(mins) {
                total = hours * 60 + mins
            }
        }
        guard let total, total > 0, total <= maxMinutes else { return nil }
        return total
    }
}
