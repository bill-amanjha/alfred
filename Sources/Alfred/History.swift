import AlfredCore
import AppKit
import SwiftUI

/// Day-by-day record of what was added, closed and deleted. Opened from the menu.
struct HistoryView: View {
    @ObservedObject var store: TaskStore

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_IN")
        f.dateFormat = "EEE, d MMM yyyy"
        return f
    }()

    var body: some View {
        let days = store.history()
        let today = store.currentDayStart
        List {
            if days.isEmpty {
                Text("No history yet. Add a task to get started.")
                    .foregroundStyle(.secondary)
            }
            ForEach(days) { day in
                DisclosureGroup {
                    detail(for: day)
                } label: {
                    HStack {
                        Text(day.start == today ? "Today" : Self.dayFormatter.string(from: day.label))
                            .fontWeight(.medium)
                        Spacer()
                        Text(stats(day))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Text("A day runs from 4 am to 4 am. Open tasks carry over automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(.bar)
        }
        .frame(minWidth: 420, minHeight: 420)
    }

    private func stats(_ day: DaySummary) -> String {
        var parts = ["\(day.added.count) added", "\(day.closed.count) closed"]
        if !day.deleted.isEmpty { parts.append("\(day.deleted.count) deleted") }
        parts.append("\(day.openAtEnd) open")
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func detail(for day: DaySummary) -> some View {
        if day.added.isEmpty && day.closed.isEmpty && day.deleted.isEmpty {
            Text("Nothing added or closed.").foregroundStyle(.secondary)
        }
        section("Added", day.added, symbol: "plus.circle", color: .secondary)
        section("Closed", day.closed, symbol: "checkmark.square.fill", color: Theme.checked)
        section("Deleted", day.deleted, symbol: "xmark.square", color: .secondary)
    }

    @ViewBuilder private func section(_ title: String, _ tasks: [TaskItem], symbol: String, color: Color) -> some View {
        if !tasks.isEmpty {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(tasks) { task in
                Label {
                    Text(task.title)
                } icon: {
                    Image(systemName: symbol).foregroundStyle(color)
                }
            }
        }
    }
}

@MainActor
final class HistoryWindowController {
    private let store: TaskStore
    private var window: NSWindow?

    init(store: TaskStore) {
        self.store = store
    }

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            w.title = "Alfred History"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: HistoryView(store: store))
            w.center()
            window = w
        }
        store.refreshDay()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
