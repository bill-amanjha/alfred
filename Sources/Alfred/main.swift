import AppKit

MainActor.assumeIsolated {
    if Snapshot.runIfRequested() { exit(0) }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // no Dock icon, matches LSUIElement
    app.run()
}
