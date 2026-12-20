// AppDelegate: menu bar, floating panel, keyboard, wiring, test hooks.
import Cocoa
import SwiftUI
import Carbon.HIToolbox

final class ClipPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let settings = ClipSettings.shared
    var store: ClipStore!
    var watcher: ClipboardWatcher!
    var paster: Paster!
    var model: PanelModel!
    var panel: ClipPanel!
    var statusItem: NSStatusItem!
    var settingsWindow: NSWindow?
    var keyMonitor: Any?
    var pruneTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = ClipStore(dir: ClipStore.defaultDir)
        store.prune()
        watcher = ClipboardWatcher(store: store)
        paster = Paster(store: store, watcher: watcher)
        watcher.onNewItem = { [weak self] item in self?.didCopy(item) }
        watcher.start()

        model = PanelModel(store: store)
        wireModel()
        setupPanel()
        setupStatusItem()

        settings.onHotKeysChanged = { [weak self] in self?.registerHotKeys() }
        settings.onLimitsChanged = { [weak self] in self?.store.prune() }
        registerHotKeys()
        LoginItem.enableOnFirstLaunch()
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.store.prune() }
        #if DEBUG
        setupDebugHooks()
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) { store.saveNow() }

    // MARK: New copy

    func didCopy(_ item: ClipItem) {
        if item.kind == .image, item.ocrText == nil, settings.ocrEnabled, let url = store.imageURL(item) {
            OCR.recognize(url) { [weak self] text in
                DispatchQueue.main.async { self?.store.setOCR(item.id, text) }
            }
        }
    }

    // MARK: Hotkeys

    func registerHotKeys() {
        let c = HotKeyCenter.shared
        c.unregisterAll()
        var errors = Set<String>()
        if c.register(id: 1, spec: settings.panelHotKey, handler: { [weak self] in self?.togglePanel(fromStatusItem: false) }) != noErr {
            errors.insert("panel")
        }
        if settings.hotKeyErrors != errors { settings.hotKeyErrors = errors }
    }

    // MARK: Menu bar

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let b = statusItem.button else { return }
        b.image = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: "Clip")
        b.target = self
        b.action = #selector(statusClicked)
        b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        b.toolTip = tr("Clip — click: history · right-click: menu", "Clip — clic : historique · clic droit : menu")
    }

    @objc func statusClicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { showMenu() }
        else { togglePanel(fromStatusItem: true) }
    }

    func showMenu() {
        hidePanel()
        let menu = NSMenu()
        func item(_ t: String, _ sel: Selector, _ symbol: String, _ key: String = "") -> NSMenuItem {
            let i = NSMenuItem(title: t, action: sel, keyEquivalent: key)
            i.target = self
            i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return i
        }
        menu.addItem(item(tr("Open Clip (\(settings.panelHotKey.display))", "Ouvrir Clip (\(settings.panelHotKey.display))"), #selector(menuOpen), "list.clipboard"))
        menu.addItem(.separator())
        menu.addItem(item(tr("Settings…", "Réglages…"), #selector(openSettings), "gearshape", ","))
        menu.addItem(item(tr("Clear history…", "Effacer l'historique…"), #selector(menuClear), "trash"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: tr("Quit Clip", "Quitter Clip"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc func menuOpen() { togglePanel(fromStatusItem: true) }
    @objc func menuClear() { showPanel(fromStatusItem: true); model.overlay = .confirmClear }

    // MARK: Panel

    func setupPanel() {
        let size = PanelView.size
        panel = ClipPanel(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.delegate = self
        let host = NSHostingView(rootView: PanelView(model: model, store: store))
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
    }

    func wireModel() {
        model.onClose = { [weak self] in self?.hidePanel() }
        model.onSettings = { [weak self] in self?.openSettings() }
        model.onActivate = { [weak self] row, plain, paste in self?.activate(row, plain: plain, paste: paste) }
        model.onTransform = { [weak self] item, t in
            guard let self, let text = item.text, let out = t.apply(text) else { return }
            self.hidePanel()
            self.paster.useText(out, paste: self.settings.pasteOnClick, label: "Clip · \(t.title)")
        }
        model.onOCR = { [weak self] item in self?.runOCR(item) }
        model.onUseResult = { [weak self] text, paste in
            guard let self else { return }
            self.hidePanel()
            self.paster.useText(text, paste: paste, label: tr("Clip · Text in image", "Clip · Texte de l'image"))
        }
    }

    func activate(_ row: Row, plain: Bool, paste: Bool) {
        hidePanel()
        switch row {
        case .clip(let c):
            paster.use(c, plain: plain, paste: paste)
        case .snippet(let s):
            watcher.markOwn(PasteboardWriter.writeText(s.content))
            if paste { paster.pasteCurrent(fallbackMessage: tr("Snippet copied", "Snippet copié")) } else { HUD.show(tr("Snippet copied", "Snippet copié")) }
        }
    }

    func runOCR(_ item: ClipItem) {
        if let t = item.ocrText { model.overlay = .textResult(title: tr("Text in image", "Texte de l'image"), text: t, loading: false); return }
        guard let url = store.imageURL(item) else { return }
        model.overlay = .textResult(title: tr("Text in image", "Texte de l'image"), text: nil, loading: true)
        OCR.recognize(url) { [weak self] text in
            DispatchQueue.main.async {
                guard let self else { return }
                self.store.setOCR(item.id, text)
                if case .textResult(_, _, true) = self.model.overlay {
                    self.model.overlay = .textResult(title: tr("Text in image", "Texte de l'image"), text: text, loading: false)
                }
            }
        }
    }

    func togglePanel(fromStatusItem: Bool) {
        panel.isVisible ? hidePanel() : showPanel(fromStatusItem: fromStatusItem)
    }

    func showPanel(fromStatusItem: Bool) {
        model.reset()
        let size = PanelView.size
        let origin = fromStatusItem ? originBelowStatusItem(size) : originNearCaret(size)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
        installKeyMonitor()
    }

    func hidePanel() {
        guard panel.isVisible else { return }
        removeKeyMonitor()
        model.overlay = .none
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === panel { hidePanel() }
    }

    // Placement

    func screen(containing p: NSPoint) -> NSScreen {
        NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func clamp(_ origin: NSPoint, _ size: CGSize, in vf: NSRect) -> NSPoint {
        NSPoint(x: min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8),
                y: min(max(origin.y, vf.minY + 8), vf.maxY - size.height - 8))
    }

    func originBelowStatusItem(_ size: CGSize) -> NSPoint {
        guard let b = statusItem.button, let w = b.window else { return originNearMouse(size) }
        let r = w.convertToScreen(b.convert(b.bounds, to: nil))
        let vf = screen(containing: NSPoint(x: r.midX, y: r.midY)).visibleFrame
        return clamp(NSPoint(x: r.maxX - size.width, y: r.minY - size.height - 6), size, in: vf)
    }

    /// Below the text caret if the app allows it, otherwise near the mouse.
    func originNearCaret(_ size: CGSize) -> NSPoint {
        guard let caret = Accessibility.caretRect() else { return originNearMouse(size) }
        let mainH = NSScreen.screens[0].frame.height
        let caretBottom = mainH - caret.maxY   // in Cocoa coordinates
        let caretTop = mainH - caret.minY
        let vf = screen(containing: NSPoint(x: caret.midX, y: caretBottom)).visibleFrame
        var y = caretBottom - size.height - 6
        if y < vf.minY { y = caretTop + 6 }    // no room below: go above
        return clamp(NSPoint(x: caret.minX - 12, y: y), size, in: vf)
    }

    func originNearMouse(_ size: CGSize) -> NSPoint {
        let m = NSEvent.mouseLocation
        let vf = screen(containing: m).visibleFrame
        return clamp(NSPoint(x: m.x - 20, y: m.y - size.height - 10), size, in: vf)
    }

    // MARK: Keyboard

    func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.panel.isKeyWindow else { return e }
            return self.handleKey(e)
        }
    }

    func removeKeyMonitor() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
    }

    static let digitKeyCodes: [Int] = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                                       kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    /// Returns nil if the key is consumed by Clip.
    func handleKey(_ e: NSEvent) -> NSEvent? {
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let code = Int(e.keyCode)
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        let inOverlay = model.overlay != .none

        switch code {
        case kVK_Escape: model.escape(); return nil
        case kVK_DownArrow where !inOverlay: model.move(1); return nil
        case kVK_UpArrow where !inOverlay: model.move(-1); return nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if case .preview(let id) = model.overlay, let row = model.row(for: id) {
                activate(row, plain: mods.contains(.option), paste: settings.pasteOnClick && !mods.contains(.command))
                return nil
            }
            if case .textResult(_, let text?, false) = model.overlay {
                model.overlay = .none
                model.onUseResult(text, settings.pasteOnClick && !mods.contains(.command))
                return nil
            }
            if inOverlay { return e }
            model.activateSelected(plain: mods.contains(.option), copyOnly: mods.contains(.command))
            return nil
        case kVK_Tab where !inOverlay:
            model.cycleFilter(mods.contains(.shift) ? -1 : 1); return nil
        case kVK_Space where mods.isEmpty && model.query.isEmpty:
            model.togglePreview(); return nil
        default: break
        }
        if mods == .command {
            if let i = Self.digitKeyCodes.firstIndex(of: code), !inOverlay { model.activate(index: i); return nil }
            if code == kVK_Delete && !inOverlay { model.deleteSelected(); return nil }
            switch ch {
            case "p" where !inOverlay: model.pinSelected(); return nil
            case "y": model.togglePreview(); return nil
            case ",": openSettings(); return nil
            case "s" where !inOverlay:
                if let c = model.selectedClip, c.isTextual { model.saveAsSnippet(c) }
                return nil
            default: break
            }
        }
        return e
    }

    // MARK: Settings

    @objc func openSettings() {
        hidePanel()
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(store: store))
            let w = NSWindow(contentViewController: host)
            w.title = tr("Clip Settings", "Réglages de Clip")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

#if DEBUG
    // Only compiled in debug builds (swiftc -D DEBUG): never shipped in the installed app.
    // MARK: Test hooks (defaults write local.clip debugHooks -bool true)

    func setupDebugHooks() {
        guard UserDefaults.standard.bool(forKey: "debugHooks") else { return }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("local.clip.debug"), object: nil, queue: .main
        ) { [weak self] note in self?.debug(note.object as? String ?? "") }
    }

    func debug(_ cmd: String) {
        let parts = cmd.split(separator: ":", maxSplits: 1).map(String.init)
        let name = parts.first ?? ""
        let arg = parts.count > 1 ? parts[1] : ""
        switch name {
        case "open": showPanel(fromStatusItem: arg == "status")
        case "close": hidePanel()
        case "query": model.query = arg
        case "filter": if let f = ClipFilter(rawValue: arg) { model.filter = f }
        case "key":
            // simulates a key press in the panel: down, up, return, opt-return, esc, tab, space, cmd-1, cmd-p, cmd-delete
            let map: [String: (Int, NSEvent.ModifierFlags, String)] = [
                "down": (kVK_DownArrow, [], ""), "up": (kVK_UpArrow, [], ""), "return": (kVK_Return, [], "\r"),
                "opt-return": (kVK_Return, .option, "\r"), "cmd-return": (kVK_Return, .command, "\r"),
                "esc": (kVK_Escape, [], "\u{1b}"), "tab": (kVK_Tab, [], "\t"), "space": (kVK_Space, [], " "),
                "cmd-1": (kVK_ANSI_1, .command, "&"), "cmd-2": (kVK_ANSI_2, .command, "é"),
                "cmd-p": (kVK_ANSI_P, .command, "p"), "cmd-delete": (kVK_Delete, .command, ""),
                "cmd-s": (kVK_ANSI_S, .command, "s"),
            ]
            if let (code, mods, chars) = map[arg],
               let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0,
                                        windowNumber: panel.windowNumber, context: nil, characters: chars,
                                        charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code)) {
                _ = handleKey(e)
            }
        case "transform": if let c = model.selectedClip, let t = Transform(rawValue: arg) { model.onTransform(c, t) }
        case "ocr": if let c = model.selectedClip { model.onOCR(c) }
        case "clear": store.clearAll()
        case "wipe": for it in store.items { store.delete(it.id) }; store.snippets = []
        case "snippet":
            let p = arg.split(separator: "|", maxSplits: 1).map(String.init)
            store.snippets.insert(Snippet(title: p.first ?? "", content: p.count > 1 ? p[1] : ""), at: 0)
        case "settings":
            if arg == "close" { settingsWindow?.close() } else { openSettings() }
        case "settings-tab":
            if let t = SettingsTab(rawValue: arg) { NotificationCenter.default.post(name: .init("clip.settingsTab"), object: t) }
        case "snapshot": snapshot(arg.isEmpty ? "panel" : arg)
        case "save": store.saveNow()
        default: break
        }
        writeStatus()
    }

    func snapshot(_ name: String) {
        let view: NSView? = name == "settings" ? settingsWindow?.contentView : panel.contentView
        guard let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.clip")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("snap-\(name).png"))
    }

    func writeStatus() {
        let rows = model.rows
        func describe(_ r: Row) -> [String: Any] {
            switch r {
            case .snippet(let s): return ["type": "snippet", "title": s.title]
            case .clip(let c):
                return ["type": c.kind.rawValue, "text": String((c.text ?? "").prefix(60)), "source": c.sourceName ?? "",
                        "pinned": c.pinned, "remote": c.isRemote, "capture": c.isCapture,
                        "ocr": String((c.ocrText ?? "").prefix(60)), "rtf": c.hasRTF, "html": c.hasHTML,
                        "image": c.imageFile != nil]
            }
        }
        let pb = NSPasteboard.general
        let status: [String: Any] = [
            "count": store.items.count,
            "items": store.items.prefix(8).map { describe(.clip($0)) },
            "rows": rows.prefix(8).map(describe),
            "rowCount": rows.count,
            "selection": model.selection,
            "query": model.query,
            "filter": model.filter.rawValue,
            "overlay": "\(model.overlay)",
            "panelVisible": panel.isVisible,
            "panelKey": panel.isKeyWindow,
            "panelFrame": NSStringFromRect(panel.frame),
            "axTrusted": Accessibility.isTrusted,
            "hotkeys": HotKeyCenter.shared.statuses.map { "\($0.key)=\($0.value)" },
            "loginItem": LoginItem.status.rawValue,
            "snippets": store.snippets.map(\.title),
            "clipboard": pb.string(forType: .string) ?? "",
            "clipboardTypes": pb.types?.map(\.rawValue) ?? [],
            "hud": HUD.lastText,
            "settingsVisible": settingsWindow?.isVisible ?? false,
        ]
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.clip")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: status, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: dir.appendingPathComponent("status.json"))
        }
    }
#endif
}
