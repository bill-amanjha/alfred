import AlfredCore
import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = TaskStore(fileStore: .standard())
    let ui = UIState()
    let avatar = AvatarStore()

    private var cropper: AvatarCropController!
    private var bubble: BubbleController!
    private var overlay: OverlayController!
    private var history: HistoryWindowController!
    private var statusItem: NSStatusItem!
    private var dayTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlay = OverlayController(store: store, ui: ui)
        history = HistoryWindowController(store: store)
        bubble = BubbleController(store: store, ui: ui, avatar: avatar)
        cropper = AvatarCropController(avatar: avatar)

        bubble.onClick = { [weak self] in self?.toggleOverlay() }
        bubble.onMoved = { [weak self] in
            guard let self, self.overlay.isVisible else { return }
            self.overlay.place(nextTo: self.bubble.bubbleRect, on: self.bubble.screen)
        }
        bubble.onRightClick = { [weak self] event, view in
            guard let self else { return }
            NSMenu.popUpContextMenu(self.makeMenu(), with: event, for: view)
        }
        bubble.show()

        setUpStatusItem()
        watchForNewDay()
        ReminderScheduler.shared.start(store: store)

        // `open Alfred.app --args --open` starts with the overlay showing.
        if CommandLine.arguments.contains("--open") { openOverlay() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.flush()
    }

    // MARK: Overlay

    @objc func toggleOverlay() {
        if overlay.isVisible {
            overlay.hide()
        } else if !overlay.justHidden {
            overlay.show(nextTo: bubble.bubbleRect, on: bubble.screen)
        }
    }

    @objc func openOverlay() {
        if !bubble.isVisible { bubble.show() }
        overlay.show(nextTo: bubble.bubbleRect, on: bubble.screen)
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Assets.menuBarIcon
            ?? NSImage(systemSymbolName: "checklist", accessibilityDescription: "Alfred")
        statusItem.button?.toolTip = "Alfred"
        let menu = makeMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Same menu for the menu bar icon and right-clicking the bubble.
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Open Alfred", #selector(openOverlay)))
        menu.addItem(item("History…", #selector(showHistory), key: "y"))
        menu.addItem(.separator())
        let bubbleItem = item("Show Bubble", #selector(toggleBubble))
        bubbleItem.state = (bubble?.isVisible ?? true) ? .on : .off
        menu.addItem(bubbleItem)

        let settings = NSMenu()
        settings.autoenablesItems = false
        settings.addItem(item("Change Bubble Image…", #selector(changeBubbleImage)))
        let resetImage = item("Use Default Bubble Image", #selector(resetBubbleImage))
        resetImage.isEnabled = avatar.hasCustomImage
        settings.addItem(resetImage)
        settings.addItem(.separator())
        settings.addItem(item("Reset Bubble Position", #selector(resetBubble)))
        let loginItem = item("Launch at Login", #selector(toggleLaunchAtLogin))
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        settings.addItem(loginItem)
        let settingsItem = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        settingsItem.submenu = settings
        menu.addItem(settingsItem)

        let about = NSMenu()
        about.addItem(link("Website: amanjha.me", url: "https://amanjha.me", symbol: "globe"))
        about.addItem(link("GitHub: bill-amanjha", url: "https://github.com/bill-amanjha/",
                           symbol: "chevron.left.forwardslash.chevron.right"))
        let aboutItem = NSMenuItem(title: "About", action: nil, keyEquivalent: "")
        aboutItem.submenu = about
        menu.addItem(aboutItem)
        menu.addItem(.separator())
        menu.addItem(item("Quit Alfred", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = target ?? self
        return i
    }

    /// Rebuild the menu each time it opens so the checkmarks are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for i in makeMenu().items {
            i.menu?.removeItem(i)
            menu.addItem(i)
        }
    }

    @objc private func showHistory() {
        overlay.hide()
        history.show()
    }

    @objc private func changeBubbleImage() {
        overlay.hide()
        cropper.chooseImage()
    }

    /// A menu item with an SF Symbol that opens `url` in the default browser.
    private func link(_ title: String, url: String, symbol: String) -> NSMenuItem {
        let i = item(title, #selector(openLink(_:)))
        i.representedObject = URL(string: url)
        i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return i
    }

    @objc private func openLink(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func resetBubbleImage() {
        avatar.resetToDefault()
    }

    @objc private func toggleBubble() {
        if bubble.isVisible {
            overlay.hide()
            bubble.hide()
        } else {
            bubble.show()
        }
    }

    @objc private func resetBubble() {
        if !bubble.isVisible { bubble.show() }
        bubble.resetPosition()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = "\(error.localizedDescription)\n\nThis works best when Alfred is in /Applications (run `make install`)."
            NSApp.activate()
            alert.runModal()
        }
    }

    // MARK: Day change

    /// A new day starts at 4 am. Check once a minute and whenever the Mac wakes,
    /// so carried-over labels and yesterday's done items update on their own.
    private func watchForNewDay() {
        dayTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.store.refreshDay() }
        }
        dayTimer?.tolerance = 10
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.store.refreshDay() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: refresh)
        NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange, object: nil, queue: .main, using: refresh)
        NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main, using: refresh)
    }
}
