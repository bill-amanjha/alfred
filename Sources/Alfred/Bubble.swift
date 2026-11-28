import AlfredCore
import AppKit
import SwiftUI

// MARK: - View

/// The avatar with a white ring, shadow and red open-count badge.
/// Sizes are the Figma's, multiplied by `BubbleController.scale`.
struct BubbleView: View {
    private let s = BubbleController.scale

    @ObservedObject var store: TaskStore
    @ObservedObject var ui: UIState
    @ObservedObject var avatar: AvatarStore
    /// ImageRenderer can't draw AppKit views, so snapshots show a GIF's first frame.
    var stillOnly = false

    var body: some View {
        let count = store.openCount
        ZStack {
            Color.white
            if let picture = avatar.image, avatar.isAnimated, !stillOnly {
                AnimatedImageView(image: picture, circular: true)
                    .frame(width: BubbleController.diameter, height: BubbleController.diameter)
            } else if let picture = avatar.image {
                Image(nsImage: picture)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: BubbleController.diameter, height: BubbleController.diameter)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: 34 * s))
                    .foregroundStyle(Theme.placeholder)
            }
        }
        .frame(width: BubbleController.diameter, height: BubbleController.diameter)
        .clipShape(Circle())
        // White ring sits outside the image, so the full picture stays visible.
        .padding(BubbleController.ring)
        .background(Circle().fill(.white))
        .shadow(color: .black.opacity(0.25), radius: 2 * s, x: 0, y: 4 * s)
        .overlay(alignment: .topTrailing) {
            // No badge when nothing is open, and none while the overlay is showing (as in the Figma).
            if count > 0 && !ui.overlayVisible {
                BadgeView(count: count)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct BadgeView: View {
    let count: Int
    private let s = BubbleController.badgeScale

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(Theme.inter(12 * s))
            .foregroundStyle(.white)
            .padding(.horizontal, 6 * s)
            .padding(.vertical, 5 * s)
            .frame(minWidth: 25 * s, minHeight: 25 * s)
            .background(Capsule().fill(Theme.badge))
            .fixedSize()
    }
}

// MARK: - Mouse handling

/// Sits over the bubble and decides whether a press is a click or a drag.
final class DragClickView: NSView {
    var onClick: () -> Void = {}
    var onRightClick: (NSEvent) -> Void = { _ in }
    var onDragMoved: () -> Void = {}
    var onDragEnded: () -> Void = {}
    /// Transparent margin around the circle (room for the shadow).
    var margin: CGFloat = 0

    private var startMouse: NSPoint = .zero
    private var startOrigin: NSPoint = .zero
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Only the circle itself is clickable; the shadow margin isn't.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let circle = bounds.insetBy(dx: margin, dy: margin)
        let distance = hypot(local.x - circle.midX, local.y - circle.midY)
        return distance <= circle.width / 2 + 2 ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        startMouse = NSEvent.mouseLocation
        startOrigin = window?.frame.origin ?? .zero
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let now = NSEvent.mouseLocation
        if !dragging && PanelGeometry.isDrag(from: startMouse, to: now) {
            dragging = true
            NSCursor.closedHand.push()
        }
        guard dragging, let window else { return }
        window.setFrameOrigin(NSPoint(
            x: startOrigin.x + now.x - startMouse.x,
            y: startOrigin.y + now.y - startMouse.y
        ))
        onDragMoved()
    }

    override func mouseUp(with event: NSEvent) {
        if dragging {
            dragging = false
            NSCursor.pop()
            onDragEnded()
        } else {
            onClick()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick(event)
    }
}

// MARK: - Panel

/// A panel that never takes focus, so the app you're working in keeps it.
final class BubblePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class BubbleController {
    /// Size relative to the Figma (76 pt picture, 6 pt ring). 0.75 = 25% smaller.
    static let scale: CGFloat = 0.75
    /// Badge is 25% bigger than the bubble's scale, so the count stays easy to read.
    static let badgeScale: CGFloat = scale * 1.25
    /// The picture itself.
    static let diameter: CGFloat = 76 * scale
    /// White ring drawn outside the picture.
    static let ring: CGFloat = 6 * scale
    /// Picture plus ring: the visible bubble.
    static let outerDiameter: CGFloat = diameter + ring * 2
    /// Room around the circle for its shadow.
    static let margin: CGFloat = 12
    private static let originKey = "bubbleOrigin"

    let panel: BubblePanel
    let dragView: DragClickView

    var onClick: () -> Void = {}
    var onRightClick: (NSEvent, NSView) -> Void = { _, _ in }
    var onMoved: () -> Void = {}

    init(store: TaskStore, ui: UIState, avatar: AvatarStore) {
        let side = Self.outerDiameter + Self.margin * 2
        panel = BubblePanel(
            contentRect: NSRect(x: 0, y: 0, width: side, height: side),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.configureAsFloating()
        panel.hasShadow = false // SwiftUI draws the shadow

        dragView = DragClickView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        dragView.margin = Self.margin
        let hosting = NSHostingView(rootView: BubbleView(store: store, ui: ui, avatar: avatar))
        hosting.frame = dragView.bounds
        hosting.autoresizingMask = [.width, .height]
        dragView.addSubview(hosting)
        panel.contentView = dragView

        dragView.onClick = { [weak self] in self?.onClick() }
        dragView.onRightClick = { [weak self] event in
            guard let self else { return }
            self.onRightClick(event, self.dragView)
        }
        dragView.onDragMoved = { [weak self] in self?.onMoved() }
        dragView.onDragEnded = { [weak self] in
            self?.keepOnScreen()
            self?.savePosition()
            self?.onMoved()
        }

        panel.setFrameOrigin(restoredOrigin())
        keepOnScreen()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.keepOnScreen()
                self?.onMoved()
            }
        }
    }

    /// The visible circle, in screen coordinates.
    var bubbleRect: NSRect {
        panel.frame.insetBy(dx: Self.margin, dy: Self.margin)
    }

    /// The screen the bubble is on (by its centre), falling back to the main screen.
    var screen: NSScreen? {
        let centre = NSPoint(x: bubbleRect.midX, y: bubbleRect.midY)
        return NSScreen.screens.first { $0.frame.contains(centre) } ?? panel.screen ?? NSScreen.main
    }

    var isVisible: Bool { panel.isVisible }
    func show() { panel.orderFrontRegardless() }
    func hide() { panel.orderOut(nil) }

    func resetPosition() {
        UserDefaults.standard.removeObject(forKey: Self.originKey)
        panel.setFrameOrigin(defaultOrigin())
        onMoved()
    }

    // MARK: Position

    private func keepOnScreen() {
        guard let visible = screen?.visibleFrame else { return }
        let clamped = PanelGeometry.clamp(bubbleRect, to: visible)
        panel.setFrameOrigin(NSPoint(x: clamped.minX - Self.margin, y: clamped.minY - Self.margin))
    }

    private func savePosition() {
        let o = panel.frame.origin
        UserDefaults.standard.set([o.x, o.y], forKey: Self.originKey)
    }

    private func restoredOrigin() -> NSPoint {
        if let saved = UserDefaults.standard.array(forKey: Self.originKey) as? [CGFloat], saved.count == 2 {
            return NSPoint(x: saved[0], y: saved[1])
        }
        return defaultOrigin()
    }

    /// Bottom-left of the main screen, as in the Figma.
    private func defaultOrigin() -> NSPoint {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: visible.minX + 20 - Self.margin, y: visible.minY + 20 - Self.margin)
    }
}

extension NSPanel {
    /// Floats above normal windows, on every Space, including over full-screen apps.
    func configureAsFloating() {
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        isMovable = false
        isReleasedWhenClosed = false
    }
}
