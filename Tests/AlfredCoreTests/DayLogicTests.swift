import Foundation
import Testing
@testable import AlfredCore

/// Fixed IST calendar so tests don't depend on the Mac's settings.
let ist: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()
let clock = DayClock(calendar: ist, startHour: 4)

func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    ist.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
}

@Suite("4 am day boundary")
struct DayClockTests {
    @Test func oneAmBelongsToPreviousDay() {
        #expect(clock.label(for: at(28, 1, 30)) == ist.startOfDay(for: at(27, 12)))
        #expect(clock.dayStart(containing: at(28, 1, 30)) == at(27, 4))
    }

    @Test func fourAmStartsTheNewDay() {
        #expect(clock.dayStart(containing: at(28, 4)) == at(28, 4))
        #expect(clock.dayStart(containing: at(28, 3, 59)) == at(27, 4))
        #expect(clock.dayEnd(containing: at(28, 10)) == at(29, 4))
    }

    @Test func daysBetweenCountsFourAmDays() {
        #expect(clock.daysBetween(at(27, 23), at(28, 2)) == 0)   // same logical day
        #expect(clock.daysBetween(at(27, 23), at(28, 5)) == 1)
        #expect(clock.daysBetween(at(25, 10), at(28, 10)) == 3)
    }
}

@Suite("Carry-over and today's list")
struct TodayListTests {
    @Test func openTasksCarryOverAndOldDoneOnesDropOff() {
        let carried = TaskItem(title: "Carried", createdAt: at(26, 10))
        let closedYesterday = TaskItem(title: "Closed yesterday", createdAt: at(26, 10), closedAt: at(27, 18))
        let deletedYesterday = TaskItem(title: "Deleted yesterday", createdAt: at(26, 10), deletedAt: at(27, 18))
        let addedToday = TaskItem(title: "New", createdAt: at(28, 9))
        let closedToday = TaskItem(title: "Done", createdAt: at(27, 9), closedAt: at(28, 9, 30))
        let deletedToday = TaskItem(title: "Dropped", createdAt: at(28, 9), deletedAt: at(28, 9, 45))
        let all = [deletedToday, closedToday, addedToday, deletedYesterday, closedYesterday, carried]

        let list = DayStats.todayList(all, now: at(28, 12), clock: clock).map(\.title)
        #expect(list == ["Carried", "New", "Done", "Dropped"])
        #expect(DayStats.openCount(all) == 2)
        #expect(DayStats.carriedDays(carried, now: at(28, 12), clock: clock) == 2)
        #expect(DayStats.carriedDays(addedToday, now: at(28, 12), clock: clock) == 0)
    }

    @Test func closedAtOneAmStillShowsUntilFourAm() {
        let task = TaskItem(title: "Late", createdAt: at(27, 22), closedAt: at(28, 1))
        #expect(DayStats.todayList([task], now: at(28, 3), clock: clock).count == 1)
        #expect(DayStats.todayList([task], now: at(28, 4, 1), clock: clock).isEmpty)
    }
}

@Suite("Daily history")
struct HistoryTests {
    @Test func summaryCountsAddedClosedDeletedAndOpenAtEnd() {
        let tasks = [
            TaskItem(title: "A", createdAt: at(26, 10)),                         // open throughout
            TaskItem(title: "B", createdAt: at(26, 11), closedAt: at(27, 15)),  // closed on 27th
            TaskItem(title: "C", createdAt: at(27, 9), deletedAt: at(27, 20)),  // added + deleted on 27th
            TaskItem(title: "D", createdAt: at(27, 12), closedAt: at(28, 10)),  // open at end of 27th
        ]
        let day27 = DayStats.summary(forDayStarting: at(27, 4), tasks: tasks, now: at(28, 12), clock: clock)
        #expect(day27.added.map(\.title) == ["C", "D"])
        #expect(day27.closed.map(\.title) == ["B"])
        #expect(day27.deleted.map(\.title) == ["C"])
        #expect(day27.openAtEnd == 2) // A and D

        let history = DayStats.history(tasks, now: at(28, 12), clock: clock)
        #expect(history.count == 3) // 28th, 27th, 26th
        #expect(history.first?.start == at(28, 4))
        #expect(history.first?.openAtEnd == 1) // only A is open right now
    }

    @Test func emptyHistory() {
        #expect(DayStats.history([], now: at(28, 12), clock: clock).isEmpty)
    }
}

@Suite("Store actions")
@MainActor
struct StoreTests {
    final class FakeNow: @unchecked Sendable { var value = at(28, 10) }

    @Test func addCloseReopenDeleteRestore() throws {
        let now = FakeNow()
        let store = TaskStore(fileStore: nil, clock: clock, now: { now.value })
        #expect(store.add("   ") == nil)
        let task = try #require(store.add("  Reply to Saurab "))
        #expect(task.title == "Reply to Saurab")
        #expect(store.openCount == 1)

        store.toggleClosed(task.id)
        #expect(store.openCount == 0)
        store.toggleClosed(task.id)
        #expect(store.openCount == 1)

        store.delete(task.id)
        #expect(store.openCount == 0)
        store.toggleClosed(task.id) // ignored while deleted
        #expect(store.tasks[0].closedAt == nil)
        #expect(store.todayItems.first?.status == .deleted)

        store.restore(task.id)
        #expect(store.openCount == 1)
    }

    @Test func dayRollsOverAtFourAm() {
        let now = FakeNow()
        now.value = at(28, 23)
        let store = TaskStore(fileStore: nil, clock: clock, now: { now.value })
        let done = store.add("Done tonight")!
        store.toggleClosed(done.id)
        now.value = at(29, 2)
        store.refreshDay()
        #expect(store.currentDayStart == at(28, 4))
        #expect(store.todayItems.count == 1)
        now.value = at(29, 4, 5)
        store.refreshDay()
        #expect(store.currentDayStart == at(29, 4))
        #expect(store.todayItems.isEmpty)
    }

    @Test func savesAndLoadsFromDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alfred-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = JSONFileStore(directory: dir)
        let store = TaskStore(fileStore: file, clock: clock, now: { at(28, 10) })
        store.add("Persist me")
        store.flush()
        let reloaded = TaskStore(fileStore: file, clock: clock, now: { at(28, 11) })
        #expect(reloaded.tasks.map(\.title) == ["Persist me"])
    }

    @Test func unreadableFileIsMovedAsideNotOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alfred-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = JSONFileStore(directory: dir)
        try Data("not json".utf8).write(to: file.fileURL)
        #expect(file.load().isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.contains { $0.hasPrefix("tasks.unreadable-") })
    }
}

@Suite("Panel geometry")
struct GeometryTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 299, height: 480)

    @Test func opensToTheRightWithBottomsAligned() {
        let bubble = CGRect(x: 20, y: 20, width: 76, height: 76)
        let f = PanelGeometry.overlayFrame(bubble: bubble, size: size, gap: 7, visible: screen)
        #expect(f.minX == 103)
        #expect(f.minY == 20)
    }

    @Test func flipsLeftAndTopAlignsNearTopRight() {
        let bubble = CGRect(x: 1350, y: 800, width: 76, height: 76)
        let f = PanelGeometry.overlayFrame(bubble: bubble, size: size, gap: 7, visible: screen)
        #expect(f.maxX == 1343)
        #expect(f.maxY == 876)
    }

    @Test func clampKeepsBubbleOnScreen() {
        let f = PanelGeometry.clamp(CGRect(x: -50, y: 2000, width: 92, height: 92), to: screen)
        #expect(f.origin == CGPoint(x: 0, y: 808))
    }

    @Test func smallMovesAreClicks() {
        #expect(!PanelGeometry.isDrag(from: .zero, to: CGPoint(x: 2, y: 3)))
        #expect(PanelGeometry.isDrag(from: .zero, to: CGPoint(x: 5, y: 0)))
    }
}
