import Foundation
import Testing
@testable import AlfredCore

@Suite("Reminder input")
struct ReminderInputTests {
    @Test(arguments: [
        ("90", 90), ("90m", 90), ("1h", 60), ("1h30", 90), ("1h 30m", 90), ("1:30", 90), (" 5 ", 5), ("2H", 120),
    ])
    func reads(_ raw: String, _ expected: Int) {
        #expect(ReminderInput.minutes(from: raw) == expected)
    }

    @Test(arguments: ["", "0", "-5", "abc", "1:75", "1h75", "99999", "1.5"])
    func rejects(_ raw: String) {
        #expect(ReminderInput.minutes(from: raw) == nil)
    }
}

@Suite("Reminders in the store")
@MainActor
struct ReminderStoreTests {
    @Test func addWithReminderAndClearOnClose() throws {
        let start = at(28, 12)
        let store = TaskStore(fileStore: nil, clock: clock, now: { start })
        let lunch = try #require(store.add("Eat lunch", remindInMinutes: 90))
        #expect(lunch.remindAt == at(28, 13, 30))
        #expect(store.pendingReminders.map(\.id) == [lunch.id])

        store.toggleClosed(lunch.id)
        #expect(store.pendingReminders.isEmpty) // closed tasks don't remind

        store.toggleClosed(lunch.id)
        store.setReminder(lunch.id, inMinutes: 10)
        #expect(store.tasks[0].remindAt == at(28, 12, 10))
        store.setReminder(lunch.id, inMinutes: nil)
        #expect(store.pendingReminders.isEmpty)
    }

    @Test func noReminderWhenBlank() throws {
        let store = TaskStore(fileStore: nil, clock: clock, now: { at(28, 12) })
        let task = try #require(store.add("Plain"))
        #expect(task.remindAt == nil)
    }

    @Test func oldFilesWithoutRemindAtStillLoad() throws {
        let json = #"{"version":1,"tasks":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Old","createdAt":"2026-11-27T10:00:00Z","updatedAt":"2026-11-27T10:00:00Z"}]}"#
        let decoded = try JSONFileStore.decoder.decode(JSONFileStore.FileContents.self, from: Data(json.utf8))
        #expect(decoded.tasks.first?.remindAt == nil)
    }
}

@Suite("Quotes")
struct QuoteTests {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alfred-quotes-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func loadsTheExampleFile() throws {
        // The example shipped in the repo must stay valid, since people copy it.
        let example = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/quotes.example.json")
        let quotes = Quotes.load(from: [example])
        #expect(!quotes.isEmpty)
        for q in quotes {
            #expect(!q.principle.isEmpty && !q.icon.isEmpty && !q.text.isEmpty && !q.author.isEmpty)
        }
    }

    @Test func firstValidFileWinsAndBrokenOnesAreSkipped() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let missing = dir.appendingPathComponent("missing.json")
        let broken = dir.appendingPathComponent("broken.json")
        let good = dir.appendingPathComponent("good.json")
        try Data("not json".utf8).write(to: broken)
        try Data(#"[{"principle":"P","icon":"⭐️","text":"T","author":"A"}]"#.utf8).write(to: good)

        #expect(Quotes.load(from: [missing, broken, good]) == [Quote(principle: "P", icon: "⭐️", text: "T", author: "A")])
        #expect(Quotes.load(from: [missing, broken]).isEmpty)
    }

    @Test func noQuotesMeansNoIndex() {
        #expect(Quotes.nextIndex(after: nil, count: 0) == nil)
        #expect(Quotes.nextIndex(after: 3, count: 1) == 0)
    }

    @Test func neverRepeatsTheLastOne() {
        var rng = SystemRandomNumberGenerator()
        var previous: Int? = nil
        var seen = Set<Int>()
        for _ in 0..<500 {
            let next = try! #require(Quotes.nextIndex(after: previous, count: 12, using: &rng))
            #expect(next != previous)
            #expect((0..<12).contains(next))
            seen.insert(next)
            previous = next
        }
        #expect(seen.count == 12)
    }
}

@Suite("Overlay placement with quote card")
struct AnchoredGeometryTests {
    @Test func bubbleCentreLinesUpWithGapBetweenCards() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let bubble = CGRect(x: 20, y: 300, width: 66, height: 66)
        let size = CGSize(width: 299, height: 615)
        let f = PanelGeometry.overlayFrame(bubble: bubble, size: size, anchorFromTop: 489.5, gap: 7, visible: screen)
        #expect(f.minX == 93)
        #expect(f.maxY - 489.5 == bubble.midY)
    }

    @Test func clampsWhenBubbleIsLow() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let bubble = CGRect(x: 20, y: 10, width: 66, height: 66)
        let f = PanelGeometry.overlayFrame(
            bubble: bubble, size: CGSize(width: 299, height: 615), anchorFromTop: 489.5, gap: 7, visible: screen)
        #expect(f.minY == 0)
    }
}
