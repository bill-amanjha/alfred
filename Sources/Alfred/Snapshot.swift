import AlfredCore
import AppKit
import SwiftUI

/// Dev aid: `Alfred.app/Contents/MacOS/Alfred --snapshot <dir>` renders the bubble and
/// the overlay with sample tasks to PNGs, then exits. Doesn't touch saved data.
@MainActor
enum Snapshot {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return false }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let now = Date()
        let hour: TimeInterval = 3600
        let sample = [
            TaskItem(title: "Reply to Saurab", createdAt: now - 50 * hour),
            TaskItem(title: "Review project notes", createdAt: now - 26 * hour),
            TaskItem(title: "Plan tomorrow", createdAt: now - 1 * hour),
            TaskItem(title: "Eat lunch", createdAt: now - 0.1 * hour, remindAt: now + 1.5 * hour),
            TaskItem(title: "Take a mindful break", createdAt: now - 3 * hour, closedAt: now - 0.5 * hour),
            TaskItem(title: "Take a mindful break", createdAt: now - 3 * hour, deletedAt: now - 0.2 * hour),
        ]
        let store = TaskStore(fileStore: nil, now: { now }, initialTasks: sample)
        let ui = UIState()
        let avatar = AvatarStore()

        let side = BubbleController.outerDiameter + BubbleController.margin * 2
        render(BubbleView(store: store, ui: ui, avatar: avatar, stillOnly: true).frame(width: side, height: side), to: dir.appendingPathComponent("bubble.png"))
        render(OverlayView(store: store, ui: ui, onClose: {}, plainListForSnapshot: true), to: dir.appendingPathComponent("overlay.png"))

        let many = TaskStore(fileStore: nil, now: { now }, initialTasks: (1...120).map {
            TaskItem(title: "Task \($0)", createdAt: now - Double($0) * hour)
        })
        render(BubbleView(store: many, ui: ui, avatar: avatar, stillOnly: true).frame(width: side, height: side), to: dir.appendingPathComponent("bubble-99plus.png"))
        if let url = Bundle.main.url(forResource: "expanded-background", withExtension: "jpg"),
           let photo = AvatarCropController.loadOriented(url) {
            render(CropView(image: photo, onCancel: {}, onChooseAnother: {}, onSave: { _, _ in }),
                   to: dir.appendingPathComponent("crop.png"))
        }
        print("Snapshots written to \(dir.path)")
        return true
    }

    private static func render(_ view: some View, to url: URL) {
        let renderer = ImageRenderer(content: view.padding(20).background(Color(hex: 0x2A2622)))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return print("Could not render \(url.lastPathComponent)") }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
