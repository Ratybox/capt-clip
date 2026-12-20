// Core: settings, naming, clipboard, global hotkeys, launch at login.
import Cocoa
import Carbon.HIToolbox
import ServiceManagement
import ImageIO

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
    var modifiers: UInt32   // Carbon flags (cmdKey, shiftKey…)
    var key: String         // key label, as typed (e.g. "6")

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + key
    }

    static let defaultCapture = HotKeySpec(keyCode: UInt32(kVK_ANSI_6), modifiers: UInt32(cmdKey | shiftKey), key: "6")
    static let defaultClaude = HotKeySpec(keyCode: UInt32(kVK_ANSI_7), modifiers: UInt32(cmdKey | shiftKey), key: "7")
    static let defaultFullScreen = HotKeySpec(keyCode: UInt32(kVK_ANSI_8), modifiers: UInt32(cmdKey | shiftKey), key: "8")

    static func carbonFlags(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        return m
    }
}

// MARK: - Settings

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var captureHotKey: HotKeySpec { didSet { store(captureHotKey, "captureHotKey"); onHotKeysChanged?() } }
    @Published var claudeHotKey: HotKeySpec { didSet { store(claudeHotKey, "claudeHotKey"); onHotKeysChanged?() } }
    @Published var fullScreenHotKey: HotKeySpec { didSet { store(fullScreenHotKey, "fullScreenHotKey"); onHotKeysChanged?() } }
    @Published var folderPath: String { didSet { d.set(folderPath, forKey: "folderPath"); onFolderChanged?() } }
    @Published var thumbnailDuration: Double { didSet { d.set(thumbnailDuration, forKey: "thumbnailDuration") } }
    @Published var showThumbnail: Bool { didSet { d.set(showThumbnail, forKey: "showThumbnail") } }
    @Published var playSound: Bool { didSet { d.set(playSound, forKey: "playSound") } }
    @Published var hotKeyErrors: Set<String> = []   // "capture" / "claude" if registration failed

    var onHotKeysChanged: (() -> Void)?
    var onFolderChanged: (() -> Void)?

    static let defaultFolder = "~/Desktop/Captures"

    private init() {
        captureHotKey = Self.load("captureHotKey") ?? .defaultCapture
        claudeHotKey = Self.load("claudeHotKey") ?? .defaultClaude
        fullScreenHotKey = Self.load("fullScreenHotKey") ?? .defaultFullScreen
        folderPath = d.string(forKey: "folderPath") ?? Self.defaultFolder
        thumbnailDuration = d.object(forKey: "thumbnailDuration") as? Double ?? 8
        showThumbnail = d.object(forKey: "showThumbnail") as? Bool ?? true
        playSound = d.object(forKey: "playSound") as? Bool ?? true
    }

    var captureDir: URL {
        URL(fileURLWithPath: (folderPath as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// True if two hotkeys use the same combination.
    var hasDuplicateHotKeys: Bool {
        let all = [captureHotKey, claudeHotKey, fullScreenHotKey].map { "\($0.keyCode)-\($0.modifiers)" }
        return Set(all).count < all.count
    }

    private func store(_ spec: HotKeySpec, _ key: String) {
        if let data = try? JSONEncoder().encode(spec) { d.set(data, forKey: key) }
    }
    private static func load(_ key: String) -> HotKeySpec? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotKeySpec.self, from: data)
    }
}

// MARK: - Naming

func slug(_ s: String) -> String {
    let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
    var out = ""
    for ch in folded.unicodeScalars {
        if ch.isASCII && CharacterSet.alphanumerics.contains(ch) { out.unicodeScalars.append(ch) }
        else if !out.isEmpty && !out.hasSuffix("-") { out += "-" }
    }
    let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return trimmed.isEmpty ? "screen" : String(trimmed.prefix(40)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
}

let captureDateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
    return df
}()

func nextCaptureURL(appName: String, in dir: URL, date: Date = Date()) -> URL {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let base = "\(captureDateFormatter.string(from: date))_\(slug(appName))"
    var url = dir.appendingPathComponent(base + ".png")
    var i = 2
    while FileManager.default.fileExists(atPath: url.path) {
        url = dir.appendingPathComponent("\(base)-\(i).png")
        i += 1
    }
    return url
}

/// "2026-12-08_14-32-05_google-chrome-2.png" -> "Google Chrome"
func appLabel(for url: URL) -> String {
    let name = url.deletingPathExtension().lastPathComponent
    let parts = name.split(separator: "_", maxSplits: 2)
    guard parts.count == 3 else { return name }
    var app = String(parts[2])
    if let r = app.range(of: #"-\d+$"#, options: .regularExpression) { app.removeSubrange(r) }
    return app.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
}

// MARK: - Clipboard

func copyImageToClipboard(_ url: URL) {
    guard let data = try? Data(contentsOf: url) else { return }
    let item = NSPasteboardItem()
    item.setData(data, forType: .png)                       // paste = the image
    item.setString(url.absoluteString, forType: .fileURL)   // paste in Finder = the file
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.writeObjects([item])
}

func copyTextToClipboard(_ s: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(s, forType: .string)
}

// MARK: - Thumbnails

func makeThumbnail(_ url: URL, maxPixel: Int = 480) -> NSImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
    return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
}

// MARK: - Global hotkeys (Carbon: no permission needed)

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
        let hkID = EventHotKeyID(signature: OSType(0x43415054) /* 'CAPT' */, id: id)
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
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Capt: launch at login (\(on)) failed: \(error)")
        }
    }

    /// On the very first launch, enables launch at login.
    static func enableOnFirstLaunch() {
        let key = "didSetupLoginItem"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if status != .enabled { set(true) }
    }
}
