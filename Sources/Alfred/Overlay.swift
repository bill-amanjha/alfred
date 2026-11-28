import AlfredCore
import AppKit
import SwiftUI

// MARK: - Expanded view: task card + quote card (Figma frame 153:158)

struct OverlayView: View {
    @ObservedObject var store: TaskStore
    @ObservedObject var ui: UIState
    var onClose: () -> Void
    /// Snapshots can't draw a ScrollView, so they lay rows out in a plain stack.
    var plainListForSnapshot = false

    var body: some View {
        VStack(spacing: OverlayController.cardGap) {
            TaskCard(store: store, ui: ui, onClose: onClose, plainListForSnapshot: plainListForSnapshot)
            if let quote = ui.quote {
                QuoteCard(quote: quote)
            }
        }
        .frame(width: OverlayController.width)
        .environment(\.colorScheme, .light) // the cards are designed light only
        .onExitCommand(perform: onClose)
    }
}

// MARK: - Task card ("Daily to-do", 146:11)

struct TaskCard: View {
    @ObservedObject var store: TaskStore
    @ObservedObject var ui: UIState
    var onClose: () -> Void
    var plainListForSnapshot: Bool

    @State private var draft = ""
    @State private var minutesText = ""
    @State private var minutesInvalid = false
    @State private var editingID: TaskItem.ID?
    @FocusState private var focus: Field?

    private enum Field { case title, minutes }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, MMM d"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            taskList
            addField
        }
        .padding(.top, 24)
        .padding(.bottom, 20)
        .padding(.horizontal, 22)
        .frame(width: OverlayController.width, height: OverlayController.taskCardHeight)
        .background {
            ZStack {
                Color(hex: 0xFAF9F4)
                if let bg = Assets.cardBackground {
                    Image(nsImage: bg).resizable().scaledToFill()
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .onChange(of: ui.focusRequest) {
            editingID = nil
            focus = .title
        }
    }

    private var header: some View {
        HStack {
            Text(Self.dateFormatter.string(from: store.clock.label(for: store.currentDayStart)).uppercased())
                .font(Theme.inter(10, .medium))
                .foregroundStyle(Theme.date)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.closeButton))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .frame(height: 28)
    }

    @ViewBuilder private var taskList: some View {
        if plainListForSnapshot {
            rows.frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    rows
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .onChange(of: store.tasks.count) { old, new in
                    // Scroll to a task that was just added.
                    guard new > old, let last = store.tasks.last else { return }
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id) }
                }
            }
        }
    }

    private var rows: some View {
        let items = store.todayItems
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(items) { task in
                TaskRow(
                    task: task,
                    carriedDays: store.carriedDays(task),
                    reminder: task.pendingReminder(now: store.now),
                    isEditing: editingID == task.id,
                    onToggle: { store.toggleClosed(task.id) },
                    onDelete: { store.delete(task.id) },
                    onRestore: { store.restore(task.id) },
                    onSetReminder: { store.setReminder(task.id, inMinutes: $0) },
                    onBeginEdit: { editingID = task.id },
                    onCommitEdit: { title in
                        store.rename(task.id, to: title)
                        editingID = nil
                        focus = .title
                    },
                    onCancelEdit: {
                        editingID = nil
                        focus = .title
                    }
                )
                .id(task.id)
            }
            if items.isEmpty {
                Text("Nothing open. Add a mission below.")
                    .font(Theme.inter(12))
                    .foregroundStyle(Theme.placeholder)
                    .padding(.top, 16)
            }
        }
    }

    private var addField: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                if draft.isEmpty {
                    Text("Add a mission...")
                        .font(Theme.inter(12))
                        .foregroundStyle(Theme.placeholder)
                        .allowsHitTesting(false)
                }
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .font(Theme.inter(12))
                    .foregroundStyle(Theme.text)
                    .focused($focus, equals: .title)
                    .onSubmit(addDraft)
            }

            reminderField

            Button(action: addDraft) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.black)
                    if let bat = Assets.addButton {
                        Image(nsImage: bat).resizable().frame(width: 24, height: 10)
                    } else {
                        Image(systemName: "plus").foregroundStyle(.white)
                    }
                }
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Add (Return)")
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.input))
    }

    /// Optional "remind me in N minutes" box. Accepts 90, 1h30 or 1:30.
    private var reminderField: some View {
        HStack(spacing: 3) {
            Image(systemName: "alarm")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(minutesInvalid ? Color.red : Theme.placeholder)
            ZStack(alignment: .leading) {
                if minutesText.isEmpty {
                    Text("min")
                        .font(Theme.inter(11))
                        .foregroundStyle(Theme.faint)
                        .allowsHitTesting(false)
                }
                TextField("", text: $minutesText)
                    .textFieldStyle(.plain)
                    .font(Theme.inter(11))
                    .foregroundStyle(Theme.text)
                    .focused($focus, equals: .minutes)
                    .onSubmit(addDraft)
                    .onChange(of: minutesText) { minutesInvalid = false }
            }
            .frame(width: 32)
        }
        .padding(.horizontal, 7)
        .frame(height: 26)
        .background(Capsule().fill(.white.opacity(0.75)))
        .overlay(Capsule().strokeBorder(minutesInvalid ? Color.red.opacity(0.6) : .clear, lineWidth: 1))
        .help("Remind me after this many minutes (e.g. 90, 1h30 or 1:30). Leave empty for no reminder.")
        .onTapGesture { focus = .minutes }
    }

    private func addDraft() {
        let rawMinutes = minutesText.trimmingCharacters(in: .whitespaces)
        var minutes: Int?
        if !rawMinutes.isEmpty {
            guard let parsed = ReminderInput.minutes(from: rawMinutes) else {
                minutesInvalid = true
                focus = .minutes
                return
            }
            minutes = parsed
        }
        if let task = store.add(draft, remindInMinutes: minutes) {
            draft = ""
            minutesText = ""
            if task.remindAt != nil { ReminderScheduler.shared.requestPermissionIfNeeded() }
        }
        focus = .title
    }
}

// MARK: - Row

struct TaskRow: View {
    let task: TaskItem
    let carriedDays: Int
    let reminder: Date?
    let isEditing: Bool
    var onToggle: () -> Void
    var onDelete: () -> Void
    var onRestore: () -> Void
    var onSetReminder: (Int?) -> Void
    var onBeginEdit: () -> Void
    var onCommitEdit: (String) -> Void
    var onCancelEdit: () -> Void

    @State private var hovering = false
    @State private var editText = ""
    @FocusState private var editFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggle) { checkbox }
                .buttonStyle(.plain)
                .disabled(task.status == .deleted)
                .help(task.status == .open ? "Mark done" : task.status == .closed ? "Reopen" : "")

            if isEditing {
                TextField("", text: $editText)
                    .textFieldStyle(.plain)
                    .font(Theme.inter(12))
                    .foregroundStyle(Theme.text)
                    .focused($editFocused)
                    .onSubmit { onCommitEdit(editText) }
                    .onExitCommand(perform: onCancelEdit)
                    .onAppear {
                        editText = task.title
                        editFocused = true
                    }
            } else {
                title
            }

            Spacer(minLength: 0)
            trailing
        }
        .frame(height: 51)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { menu }
    }

    @ViewBuilder private var checkbox: some View {
        switch task.status {
        case .open:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Theme.checkboxBorder, lineWidth: 1.2)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        case .closed:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Theme.checked)
                .frame(width: 20, height: 20)
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .black))
                        .foregroundStyle(.white)
                )
        case .deleted:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Theme.deleted)
                .frame(width: 20, height: 20)
                .overlay {
                    if let skull = Assets.skull {
                        Image(nsImage: skull).resizable().frame(width: 20, height: 20)
                    }
                }
        }
    }

    private var title: some View {
        let color: Color = switch task.status {
        case .open: Theme.text
        case .closed: Theme.closedText
        case .deleted: Theme.deleted
        }
        return Text(task.title)
            .font(Theme.inter(12))
            .foregroundStyle(color)
            .strikethrough(task.status == .closed, color: Theme.closedText)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(task.title)
            .onTapGesture(count: 2) {
                if task.status != .deleted { onBeginEdit() }
            }
    }

    @ViewBuilder private var trailing: some View {
        if hovering && !isEditing {
            if task.status == .deleted {
                iconButton("arrow.uturn.backward", help: "Restore", action: onRestore)
            } else {
                iconButton("xmark", help: "Delete", action: onDelete)
            }
        } else {
            HStack(spacing: 6) {
                if let reminder {
                    HStack(spacing: 2) {
                        Image(systemName: "bell.fill").font(.system(size: 8))
                        Text(Self.reminderText(reminder))
                    }
                    .font(Theme.inter(10))
                    .foregroundStyle(Theme.placeholder)
                    .help("Reminder at \(Self.reminderText(reminder))")
                }
                if task.status == .open && carriedDays > 0 {
                    Text("\(carriedDays)d")
                        .font(Theme.inter(10))
                        .foregroundStyle(Theme.placeholder)
                        .help("Carried over for \(carriedDays) day\(carriedDays == 1 ? "" : "s")")
                }
            }
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_IN")
        f.dateFormat = "h:mm a"
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        return f
    }()

    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_IN")
        f.dateFormat = "d MMM, h:mm a"
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        return f
    }()

    static func reminderText(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? timeFormatter.string(from: date) : dayTimeFormatter.string(from: date)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.placeholder)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder private var reminderMenu: some View {
        Menu("Remind Me") {
            Button("In 15 Minutes") { onSetReminder(15) }
            Button("In 30 Minutes") { onSetReminder(30) }
            Button("In 1 Hour") { onSetReminder(60) }
            Button("In 90 Minutes") { onSetReminder(90) }
            Button("In 2 Hours") { onSetReminder(120) }
            if reminder != nil {
                Divider()
                Button("Remove Reminder") { onSetReminder(nil) }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        switch task.status {
        case .open:
            Button("Mark Done", action: onToggle)
            Button("Edit", action: onBeginEdit)
            reminderMenu
            Divider()
            Button("Delete", action: onDelete)
        case .closed:
            Button("Reopen", action: onToggle)
            Button("Edit", action: onBeginEdit)
            Divider()
            Button("Delete", action: onDelete)
        case .deleted:
            Button("Restore", action: onRestore)
        }
    }
}

// MARK: - Quote card (152:83)

struct QuoteCard: View {
    let quote: Quote

    var body: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(quote.text)
                    .font(Theme.inter(12))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text("~ \(quote.author)")
                    .font(Theme.inter(12))
                    .italic()
                    .foregroundStyle(Theme.author)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack(spacing: 12) {
                Circle()
                    .fill(Theme.principleIcon)
                    .overlay(Circle().strokeBorder(Theme.principleIconBorder, lineWidth: 1.2))
                    .overlay(Text(quote.icon).font(.system(size: 14)))
                    .frame(width: 26, height: 26)
                Text(quote.principle)
                    .font(Theme.inter(12, .bold))
                    .foregroundStyle(.black)
                    .lineLimit(1)
            }
            .padding(.trailing, 10)
            .background(Capsule().fill(.white))
        }
        .padding(22) // 12 pt padding inside a 10 pt white border
        .frame(width: OverlayController.width)
        .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Theme.quoteCard))
        .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(.white, lineWidth: 10))
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
}

// MARK: - Panel

/// A panel that can take keyboard focus (for typing) without activating the app.
final class OverlayPanel: NSPanel {
    var onEscape: () -> Void = {}
    var onResignKey: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { onEscape() }

    override func resignKey() {
        super.resignKey()
        onResignKey()
    }
}

@MainActor
final class OverlayController {
    static let width: CGFloat = 299
    static let taskCardHeight: CGFloat = 480
    static let cardGap: CGFloat = 19
    static let gap: CGFloat = 7
    /// The bubble's centre lines up with the middle of the gap between the cards.
    static let anchorFromTop: CGFloat = taskCardHeight + cardGap / 2

    let panel: OverlayPanel
    private let hosting: NSHostingView<OverlayView>
    private let store: TaskStore
    private let ui: UIState
    private var lastHidden = Date.distantPast

    init(store: TaskStore, ui: UIState) {
        self.store = store
        self.ui = ui
        panel = OverlayPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 600),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.configureAsFloating()
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = false

        hosting = NSHostingView(rootView: OverlayView(store: store, ui: ui, onClose: {}))
        hosting.sizingOptions = [] // we size the window ourselves
        panel.contentView = hosting
        hosting.rootView = OverlayView(store: store, ui: ui, onClose: { [weak self] in self?.hide() })

        panel.onEscape = { [weak self] in self?.hide() }
        // Clicking anywhere outside (another app, the desktop) closes it.
        panel.onResignKey = { [weak self] in self?.hide() }
    }

    var isVisible: Bool { panel.isVisible }

    /// True for a moment after the overlay closed, so the click that closed it
    /// (by taking focus away) doesn't immediately reopen it.
    var justHidden: Bool { Date().timeIntervalSince(lastHidden) < 0.3 }

    func show(nextTo bubble: NSRect, on screen: NSScreen?) {
        store.refreshDay()
        place(nextTo: bubble, on: screen)
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        ui.overlayVisible = true
        ui.focusRequest += 1
    }

    func place(nextTo bubble: NSRect, on screen: NSScreen?) {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let frame = PanelGeometry.overlayFrame(
            bubble: bubble,
            size: CGSize(width: Self.width, height: contentHeight()),
            // With a quote card, the bubble sits level with the gap between the cards.
            // Without one, the task card's bottom lines up with the bubble's bottom.
            anchorFromTop: ui.quote == nil ? Self.taskCardHeight - bubble.height / 2 : Self.anchorFromTop,
            gap: Self.gap,
            visible: visible
        )
        panel.setFrame(frame, display: panel.isVisible)
    }

    /// Task card + gap + the current quote card (its height depends on the quote's length).
    /// Just the task card when there are no quotes.
    private func contentHeight() -> CGFloat {
        guard let quote = ui.quote else { return Self.taskCardHeight }
        let measure = NSHostingView(rootView: QuoteCard(quote: quote).environment(\.colorScheme, .light))
        return Self.taskCardHeight + Self.cardGap + measure.fittingSize.height
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        lastHidden = Date()
        ui.overlayVisible = false
        // Pick the next quote now, so it is laid out and sized before the next opening.
        ui.nextQuote()
    }
}
