// AppDelegate: menu bar, history popover, capture, thumbnails, settings.
import Cocoa
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings.shared
    let history = HistoryModel()
    var statusItem: NSStatusItem!
    let popover = NSPopover()
    var outsideClickMonitor: Any?
    var settingsWindow: NSWindow?
    var thumbnails: [ThumbnailPanel] = []
    var capturing = false
    var lastExternalApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.createDirectory(at: settings.captureDir, withIntermediateDirectories: true)
        setupStatusItem()
        setupPopover()
        ClaudeBridge.start()
        trackExternalApps()
        settings.onHotKeysChanged = { [weak self] in self?.registerHotKeys() }
        settings.onFolderChanged = { [weak self] in self?.history.refresh() }
        registerHotKeys()
        LoginItem.enableOnFirstLaunch()
        history.refresh()
        #if DEBUG
        setupDebugHooks()
        #endif
    }

    // MARK: Hotkeys

    func registerHotKeys() {
        let c = HotKeyCenter.shared
        c.unregisterAll()
        var errors = Set<String>()
        if c.register(id: 1, spec: settings.captureHotKey, handler: { [weak self] in self?.capture(send: false) }) != noErr {
            errors.insert("capture")
        }
        if c.register(id: 2, spec: settings.claudeHotKey, handler: { [weak self] in self?.capture(send: true) }) != noErr {
            errors.insert("claude")
        }
        if c.register(id: 3, spec: settings.fullScreenHotKey, handler: { [weak self] in self?.captureFullScreen() }) != noErr {
            errors.insert("fullscreen")
        }
        if settings.hotKeyErrors != errors { settings.hotKeyErrors = errors }
    }

    // MARK: Menu bar

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Capt")
        button.target = self
        button.action = #selector(statusClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = tr("Capt — click: history · right-click: menu", "Capt — clic : historique · clic droit : menu")
    }

    @objc func statusClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true { showMenu() }
        else { togglePopover() }
    }

    func showMenu() {
        closePopover()
        let menu = NSMenu()
        func item(_ title: String, _ sel: Selector, _ key: String = "", symbol: String? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            i.target = self
            if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            return i
        }
        menu.addItem(item(tr("Capture Area (\(settings.captureHotKey.display))", "Capturer une zone (\(settings.captureHotKey.display))"), #selector(menuCapture), symbol: "camera.viewfinder"))
        menu.addItem(item(tr("Capture Entire Screen (\(settings.fullScreenHotKey.display))", "Capturer l'écran entier (\(settings.fullScreenHotKey.display))"), #selector(menuCaptureFull), symbol: "display"))
        menu.addItem(item(tr("Capture and Send to Claude (\(settings.claudeHotKey.display))", "Capturer et envoyer à Claude (\(settings.claudeHotKey.display))"), #selector(menuCaptureClaude), symbol: "terminal"))
        menu.addItem(.separator())
        menu.addItem(item(tr("Open Captures Folder", "Ouvrir le dossier Captures"), #selector(openFolder), symbol: "folder"))
        menu.addItem(item(tr("Settings…", "Réglages…"), #selector(openSettings), ",", symbol: "gearshape"))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: tr("Quit Capt", "Quitter Capt"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc func menuCapture() { capture(send: false) }
    @objc func menuCaptureClaude() { capture(send: true) }
    @objc func menuCaptureFull() { captureFullScreen() }

    @objc func openFolder() {
        try? FileManager.default.createDirectory(at: settings.captureDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(settings.captureDir)
    }

    // MARK: Popover

    func setupPopover() {
        history.onCapture = { [weak self] in self?.capture(send: false) }
        history.onCaptureFull = { [weak self] in self?.captureFullScreen() }
        history.onSettings = { [weak self] in self?.openSettings() }
        history.onClose = { [weak self] in self?.closePopover() }
        let host = NSHostingController(rootView: HistoryView(model: history))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .applicationDefined   // closed by an outside click (not during a drag)
        popover.animates = true
    }

    func togglePopover() { popover.isShown ? closePopover() : openPopover() }

    func openPopover() {
        guard let button = statusItem.button else { return }
        history.refresh()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    func closePopover() {
        if popover.isShown { popover.performClose(nil) }
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
    }

    // MARK: Settings

    @objc func openSettings() {
        closePopover()
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView())
            let w = NSWindow(contentViewController: host)
            w.title = tr("Capt Settings", "Réglages de Capt")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Capture

    /// The frontmost app, ignoring Capt itself (popover, settings).
    func trackExternalApps() {
        let me = Bundle.main.bundleIdentifier
        if let f = NSWorkspace.shared.frontmostApplication, f.bundleIdentifier != me { lastExternalApp = f }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier != me { self?.lastExternalApp = app }
        }
    }

    func currentAppName() -> String {
        let front = NSWorkspace.shared.frontmostApplication
        let app = front?.bundleIdentifier == Bundle.main.bundleIdentifier ? lastExternalApp : front
        return app?.localizedName ?? "screen"
    }

    func capture(send: Bool) {
        guard !capturing else { return }
        closePopover()
        let dest = nextCaptureURL(appName: currentAppName(), in: settings.captureDir)
        var args = ["-i", "-t", "png"]          // -i: same UI as ⌘⇧4 (Space = window, Esc = cancel)
        if !settings.playSound { args.append("-x") }
        args.append(dest.path)
        runScreencapture(args, dest: dest, send: send)
    }

    /// Captures the entire screen under the mouse (no interaction).
    func captureFullScreen() {
        guard !capturing else { return }
        // unlike interactive selection, direct capture requires the permission
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            HUD.show(tr("Allow Capt in Screen Recording, then try again", "Autorise Capt dans Enregistrement de l'écran, puis réessaie"), symbol: "lock.fill")
            return
        }
        let appName = currentAppName()
        let wasOpen = popover.isShown
        closePopover()
        let dest = nextCaptureURL(appName: appName, in: settings.captureDir)
        var args = ["-t", "png", "-D", String(displayIndexUnderMouse())]
        if !settings.playSound { args.append("-x") }
        args.append(dest.path)
        // let the popover finish fading out so it doesn't show up in the screenshot
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasOpen ? 0.3 : 0)) {
            self.runScreencapture(args, dest: dest, send: false)
        }
    }

    /// Display number for `screencapture -D` (1 = main display).
    func displayIndexUnderMouse() -> Int {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        // NSEvent: origin at bottom left; CGDisplayBounds: origin at top left
        let m = NSEvent.mouseLocation
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let p = CGPoint(x: m.x, y: mainHeight - m.y)
        if let i = ids.firstIndex(where: { CGDisplayBounds($0).insetBy(dx: -1, dy: -1).contains(p) }) { return i + 1 }
        return 1
    }

    func runScreencapture(_ args: [String], dest: URL, send: Bool,
                          executable: String = "/usr/sbin/screencapture", rawArgs: [String]? = nil) {
        capturing = true
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = rawArgs ?? args
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.capturing = false
                guard FileManager.default.fileExists(atPath: dest.path) else { return }   // cancelled
                self.didCapture(dest, send: send)
            }
        }
        do { try p.run() } catch {
            capturing = false
            HUD.show(tr("Screenshot failed", "La capture a échoué"), symbol: "exclamationmark.triangle.fill")
        }
    }

    func didCapture(_ url: URL, send: Bool) {
        copyImageToClipboard(url)
        history.refresh()
        if send { ClaudeBridge.send(url) }
        else if settings.showThumbnail { showThumbnail(url) }
    }

    // MARK: Thumbnails

    func showThumbnail(_ url: URL) {
        guard let image = NSImage(contentsOf: url) else { return }
        if thumbnails.count >= 5 { thumbnails.first?.dismiss() }
        let panel = ThumbnailPanel(url: url, image: image) { [weak self] p in
            self?.thumbnails.removeAll { $0 === p }
            self?.layoutThumbnails(animated: true)
        }
        thumbnails.append(panel)
        layoutThumbnails(animated: true)
        panel.present()
    }

    func layoutThumbnails(animated: Bool) {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        var y = vf.minY + 20
        for panel in thumbnails.reversed() where !panel.closing {   // most recent at the bottom
            let f = NSRect(x: vf.maxX - panel.frame.width - 20, y: y, width: panel.frame.width, height: panel.frame.height)
            panel.move(to: f, animated: animated)
            y += f.height + 12
        }
    }

#if DEBUG
    // Only compiled in debug builds (swiftc -D DEBUG): never shipped in the installed app.
    // MARK: Test hooks (disabled by default: defaults write local.capt debugHooks -bool true)

    func setupDebugHooks() {
        guard UserDefaults.standard.bool(forKey: "debugHooks") else { return }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("local.capt.debug"), object: nil, queue: .main
        ) { [weak self] note in self?.debug(note.object as? String ?? "") }
    }

    func debug(_ cmd: String) {
        switch cmd {
        case "capture-test", "capture-test-claude":
            let dest = nextCaptureURL(appName: currentAppName(), in: settings.captureDir)
            runScreencapture(["-x", "-R", "200,150,720,450", dest.path], dest: dest, send: cmd.hasSuffix("claude"))
        case let c where c.hasPrefix("capture-fixture:"):
            // simulates screencapture output with an existing image (tests without screen permission)
            let src = String(c.dropFirst("capture-fixture:".count))
            let dest = nextCaptureURL(appName: currentAppName(), in: settings.captureDir)
            runScreencapture([], dest: dest, send: false, executable: "/bin/cp", rawArgs: [src, dest.path])
        case "snapshot":
            snapshotUI()
        case "capture-full": captureFullScreen()
        case "popover-open": openPopover()
        case "popover-close": closePopover()
        case "settings-open": openSettings()
        case "settings-close": settingsWindow?.close()
        case "menu": showMenu()
        case "send-last": if let u = history.items.first?.url { ClaudeBridge.send(u) }
        case "reload-hotkeys": registerHotKeys()
        default: break
        }
        writeStatus()
    }

    /// Renders the views (popover, settings, thumbnail) to PNG for visual checks.
    func snapshotUI() {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.capt")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func save(_ view: NSView?, _ name: String) {
            guard let view, view.bounds.width > 0, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("snap-\(name).png"))
        }
        save(popover.contentViewController?.view.window?.contentView?.superview ?? popover.contentViewController?.view, "popover")
        save(settingsWindow?.contentView, "settings")
        if let t = thumbnails.last { save(t.contentView, "thumbnail") }
    }

    func writeStatus() {
        let pb = NSPasteboard.general
        let status: [String: Any] = [
            "hotkeyStatuses": HotKeyCenter.shared.statuses.map { "\($0.key)=\($0.value)" },
            "hotKeyErrors": Array(settings.hotKeyErrors),
            "captureHotKey": settings.captureHotKey.display,
            "claudeHotKey": settings.claudeHotKey.display,
            "fullScreenHotKey": settings.fullScreenHotKey.display,
            "displayIndex": displayIndexUnderMouse(),
            "loginItemStatus": LoginItem.status.rawValue,
            "axTrusted": ClaudeBridge.isTrusted,
            "lastTarget": ClaudeBridge.resolveTarget()?.bundleIdentifier ?? "none",
            "captureDir": settings.captureDir.path,
            "historyCount": history.totalCount,
            "historyFirst": history.items.prefix(3).map { $0.url.lastPathComponent },
            "thumbnails": thumbnails.count,
            "popoverShown": popover.isShown,
            "settingsVisible": settingsWindow?.isVisible ?? false,
            "clipboardTypes": pb.types?.map(\.rawValue) ?? [],
            "clipboardString": pb.string(forType: .string) ?? "",
            "hud": HUD.currentText ?? "",
            "thumbnailDuration": settings.thumbnailDuration,
            "screenRecording": CGPreflightScreenCaptureAccess(),
        ]
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.capt")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: status, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("status.json"))
        }
    }
#endif
}
