// Sends a screenshot to the terminal (Claude Code) or the Claude app.
import Cocoa
import Carbon.HIToolbox
import ApplicationServices
import SwiftUI

enum ClaudeBridge {
    static let claudeDesktopID = "com.anthropic.claudefordesktop"
    static let targets: [String: String] = [
        "com.mitchellh.ghostty": "Ghostty",
        "com.apple.Terminal": "Terminal",
        "com.googlecode.iterm2": "iTerm",
        "dev.warp.Warp-Stable": "Warp",
        "net.kovidgoyal.kitty": "kitty",
        "org.alacritty": "Alacritty",
        "com.github.wez.wezterm": "WezTerm",
        "com.microsoft.VSCode": "VS Code",
        "com.todesktop.230313mzl4w4u92": "Cursor",
        claudeDesktopID: "Claude",
    ]

    /// Last target app activated by the user (terminal or Claude).
    static var lastTarget: NSRunningApplication?

    static func start() {
        if let front = NSWorkspace.shared.frontmostApplication, isTarget(front) { lastTarget = front }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, isTarget(app) {
                lastTarget = app
            }
        }
    }

    static func isTarget(_ app: NSRunningApplication) -> Bool {
        targets[app.bundleIdentifier ?? ""] != nil
    }

    static func resolveTarget() -> NSRunningApplication? {
        if let t = lastTarget, !t.isTerminated { return t }
        let running = NSWorkspace.shared.runningApplications.filter(isTarget)
        return running.first { $0.bundleIdentifier != claudeDesktopID } ?? running.first
    }

    static func targetName(_ app: NSRunningApplication) -> String {
        targets[app.bundleIdentifier ?? ""] ?? app.localizedName ?? "terminal"
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Text pasted into a terminal: escaped path + space, ready for the question.
    /// nil if the path contains control characters (a newline would run a command in the terminal).
    static func terminalText(for url: URL) -> String? {
        let path = url.path
        guard !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+,@%=:")
        var out = ""
        for ch in path.unicodeScalars {
            // backslash-escape everything shell-special ($ ` ; & | ( ) ' " ! * ? space…); non-ASCII letters are kept as is
            if safe.contains(ch) || (!ch.isASCII && CharacterSet.letters.contains(ch)) { out.unicodeScalars.append(ch) }
            else { out += "\\"; out.unicodeScalars.append(ch) }
        }
        return out + " "
    }

    static func send(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            HUD.show(tr("Screenshot not found", "Capture introuvable"), symbol: "exclamationmark.triangle.fill"); return
        }
        guard let target = resolveTarget(), let bundleURL = target.bundleURL else {
            HUD.show(tr("No terminal or Claude app open", "Aucun terminal ni Claude ouvert"), symbol: "exclamationmark.triangle.fill"); return
        }
        guard isTrusted else {
            requestTrust()
            HUD.show(tr("Allow Capt in Accessibility, then try again", "Autorise Capt dans Accessibilité, puis réessaie"), symbol: "lock.fill")
            return
        }
        let id = target.bundleIdentifier ?? ""
        let name = targetName(target)

        if id == claudeDesktopID { copyImageToClipboard(url) }
        else {
            guard let text = terminalText(for: url) else {
                HUD.show(tr("Unsafe file name, not sent", "Nom de fichier dangereux, non envoyé"), symbol: "exclamationmark.triangle.fill")
                return
            }
            copyTextToClipboard(text)
        }

        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: cfg) { _, _ in
            DispatchQueue.main.async { pasteWhenFrontmost(id: id, name: name, url: url, tries: 0) }
        }
    }

    /// Pastes ONLY if the target is actually frontmost (never into the wrong app).
    private static func pasteWhenFrontmost(id: String, name: String, url: URL, tries: Int) {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == id {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                postCommandV()
                HUD.show(tr("Sent to \(name)", "Envoyée à \(name)"), symbol: "checkmark.circle.fill")
                // put the image back on the clipboard after pasting
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { copyImageToClipboard(url) }
            }
        } else if tries < 20 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                pasteWhenFrontmost(id: id, name: name, url: url, tries: tries + 1)
            }
        } else {
            copyImageToClipboard(url)
            HUD.show(tr("\(name) couldn't be brought to the front", "\(name) n'a pas pu passer au premier plan"), symbol: "exclamationmark.triangle.fill")
        }
    }

    static func postCommandV() {
        // Realistic sequence (⌘ down, V, key ups, short pauses): some apps ignore a lone V merely "flagged ⌘"
        let src = CGEventSource(stateID: .hidSystemState)
        func key(_ code: Int, _ down: Bool, _ flags: CGEventFlags) {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
        key(kVK_Command, true, .maskCommand); usleep(15_000)
        key(kVK_ANSI_V, true, .maskCommand); usleep(15_000)
        key(kVK_ANSI_V, false, .maskCommand); usleep(15_000)
        key(kVK_Command, false, [])
    }
}

// MARK: - HUD (small macOS-style confirmation bubble)

enum HUD {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?

    static func show(_ text: String, symbol: String) {
        hideWork?.cancel()
        panel?.orderOut(nil)

        let host = NSHostingView(rootView: HUDView(text: text, symbol: symbol))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let p = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.minY + 70))
        }
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; p.animator().alphaValue = 1 }
        panel = p

        let work = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; p.animator().alphaValue = 0 }) {
                p.orderOut(nil)
                if panel === p { panel = nil }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    static var currentText: String? { panel == nil ? nil : (panel?.contentView as? NSHostingView<HUDView>)?.rootView.text }
}

struct HUDView: View {
    let text: String
    let symbol: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).symbolRenderingMode(.hierarchical)
            Text(text).font(.system(size: 13, weight: .medium))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .padding(1)
    }
}
