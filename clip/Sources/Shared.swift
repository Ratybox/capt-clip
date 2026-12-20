// Shared building blocks: global hotkeys, launch at login, HUD bubble, thumbnails, simulated paste.
import Cocoa
import Carbon.HIToolbox
import ServiceManagement
import ImageIO
import SwiftUI

// MARK: - Language (English by default, French when the system's first language is French)
// Override: defaults write <bundle id> language -string en|fr

enum Lang {
    static var isFrench: Bool {
        if let forced = UserDefaults.standard.string(forKey: "language") { return forced.lowercased().hasPrefix("fr") }
        return Locale.preferredLanguages.first?.lowercased().hasPrefix("fr") ?? false
    }
    static var locale: Locale { Locale(identifier: isFrench ? "fr_FR" : "en_US") }
}

/// User-facing text: tr("English", "Français").
func tr(_ en: String, _ fr: String) -> String { Lang.isFrench ? fr : en }

// MARK: - Hotkey

struct HotKeySpec: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon flags
    var key: String

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + key
    }

    static let defaultPanel = HotKeySpec(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | cmdKey), key: "V")

    static func carbonFlags(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        return m
    }
}

final class HotKeyCenter {
    static let shared = HotKeyCenter()
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private(set) var statuses: [UInt32: OSStatus] = [:]

    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKeyCenter.shared.handlers[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    @discardableResult
    func register(id: UInt32, spec: HotKeySpec, handler: @escaping () -> Void) -> OSStatus {
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x434C4950) /* 'CLIP' */, id: id)
        let status = RegisterEventHotKey(spec.keyCode, spec.modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
        statuses[id] = status
        if status == noErr, let ref { refs[id] = ref; handlers[id] = handler }
        return status
    }

    func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers.removeValue(forKey: id)
    }

    func unregisterAll() { for id in Array(refs.keys) { unregister(id: id) } }
}

// MARK: - Launch at login

enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }
    static var isEnabled: Bool { status == .enabled }
    static var needsApproval: Bool { status == .requiresApproval }
    static func set(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { NSLog("Clip: launch at login (\(on)) failed: \(error)") }
    }
    static func enableOnFirstLaunch() {
        let key = "didSetupLoginItem"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if status != .enabled { set(true) }
    }
}

// MARK: - Accessibility & simulated paste

enum Accessibility {
    static var isTrusted: Bool { AXIsProcessTrusted() }
    static func request() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
    /// Password field or terminal in "secure input" mode: macOS blocks simulated keystrokes.
    static var secureInputActive: Bool { IsSecureEventInputEnabled() }

    static func postCommandV() {
        // Realistic sequence (⌘ down, V, releases, short pauses): some apps ignore a lone "⌘-flagged" V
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

    /// Text caret position in the frontmost app (screen coordinates, top-left origin).
    static func caretRect() -> CGRect? {
        guard isTrusted else { return nil }
        let sys = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let el = focused as! AXUIElement
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let range else { return nil }
        var bounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         range, &bounds) == .success,
              let bounds, CFGetTypeID(bounds) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(bounds as! AXValue, .cgRect, &rect) else { return nil }
        if rect.origin == .zero && rect.size == .zero { return nil }
        if rect.height <= 0 || rect.height > 300 { return nil }
        return rect
    }
}

// MARK: - Thumbnails

let thumbnailCache = NSCache<NSString, NSImage>()

func makeThumbnail(_ url: URL, maxPixel: Int = 240) -> NSImage? {
    let key = "\(url.path)#\(maxPixel)" as NSString
    if let c = thumbnailCache.object(forKey: key) { return c }
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
    let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    thumbnailCache.setObject(img, forKey: key)
    return img
}

// MARK: - HUD

enum HUD {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?
    private(set) static var lastText: String = ""

    static func show(_ text: String, symbol: String = "checkmark.circle.fill") {
        lastText = text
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
        if let vf = screen?.visibleFrame { p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.minY + 70)) }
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
