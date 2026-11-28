import Foundation

/// Reads and writes tasks as JSON in Application Support, with one backup per day.
public struct JSONFileStore: Sendable {
    struct FileContents: Codable {
        var version: Int
        var tasks: [TaskItem]
    }

    public let directory: URL
    public var fileURL: URL { directory.appendingPathComponent("tasks.json") }
    var backupDirectory: URL { directory.appendingPathComponent("backups") }
    let backupsToKeep = 14

    public init(directory: URL) {
        self.directory = directory
    }

    /// ~/Library/Application Support/Alfred
    public static func standard() -> JSONFileStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return JSONFileStore(directory: base.appendingPathComponent("Alfred", isDirectory: true))
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// Loads tasks. A missing file means a fresh start. A file that can't be read
    /// is moved aside (never overwritten) and the app starts empty.
    public func load() -> [TaskItem] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: fileURL)
            return try Self.decoder.decode(FileContents.self, from: data).tasks
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = directory.appendingPathComponent("tasks.unreadable-\(stamp).json")
            try? fm.moveItem(at: fileURL, to: aside)
            NSLog("Alfred: could not read tasks.json (\(error)). Moved it to \(aside.lastPathComponent).")
            return []
        }
    }

    public func save(_ tasks: [TaskItem]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Self.encoder.encode(FileContents(version: 1, tasks: tasks))
        try data.write(to: fileURL, options: .atomic)
    }

    /// Copies today's file to backups/tasks-YYYY-MM-DD.json once per day and keeps the last 14.
    public func backUpIfNeeded(today: Date, calendar: Calendar = .current) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }
        let c = calendar.dateComponents([.year, .month, .day], from: today)
        let name = String(format: "tasks-%04d-%02d-%02d.json", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        let target = backupDirectory.appendingPathComponent(name)
        do {
            try fm.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: target.path) {
                try fm.copyItem(at: fileURL, to: target)
            }
            let backups = try fm.contentsOfDirectory(atPath: backupDirectory.path)
                .filter { $0.hasPrefix("tasks-") && $0.hasSuffix(".json") }
                .sorted()
            for old in backups.dropLast(backupsToKeep) {
                try? fm.removeItem(at: backupDirectory.appendingPathComponent(old))
            }
        } catch {
            NSLog("Alfred: backup failed: \(error)")
        }
    }
}
