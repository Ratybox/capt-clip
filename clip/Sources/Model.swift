// Model: items, snippets, settings, classification, transforms, search, storage.
import Cocoa
import CryptoKit

// MARK: - Item

enum ClipKind: String, Codable, CaseIterable {
    case text, link, color, code, image, file
}

struct ClipItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: ClipKind
    var text: String?              // text, or file paths separated by \n
    var hasRTF = false
    var hasHTML = false
    var imageFile: String?         // PNG file name in images/
    var imageWidth: Double?
    var imageHeight: Double?
    var fileURLs: [String]?
    var sourceBundleID: String?
    var sourceName: String?
    var isRemote = false           // comes from iPhone / iPad (Universal Clipboard)
    var isCapture = false          // comes from Capt
    var date = Date()
    var pinned = false
    var ocrText: String?
    var hash: String

    /// Text the search runs against.
    var searchText: String {
        [text, ocrText, sourceName, fileURLs?.map { ($0 as NSString).lastPathComponent }.joined(separator: " "),
         isCapture ? "capture screenshot" : nil, isRemote ? "iphone" : nil]
            .compactMap { $0 }.joined(separator: " ")
    }

    var isTextual: Bool { [.text, .link, .color, .code].contains(kind) }
}

struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var content: String
}

// MARK: - Settings

final class ClipSettings: ObservableObject {
    static let shared = ClipSettings()
    private let d = UserDefaults.standard

    @Published var panelHotKey: HotKeySpec { didSet { store(panelHotKey, "panelHotKey"); onHotKeysChanged?() } }
    @Published var pasteOnClick: Bool { didSet { d.set(pasteOnClick, forKey: "pasteOnClick") } }
    @Published var maxItems: Int { didSet { d.set(maxItems, forKey: "maxItems"); onLimitsChanged?() } }
    @Published var retentionDays: Int { didSet { d.set(retentionDays, forKey: "retentionDays"); onLimitsChanged?() } }
    @Published var ocrEnabled: Bool { didSet { d.set(ocrEnabled, forKey: "ocrEnabled") } }
    @Published var excludedApps: [String] { didSet { d.set(excludedApps, forKey: "excludedApps") } }
    @Published var hotKeyErrors: Set<String> = []

    var onHotKeysChanged: (() -> Void)?
    var onLimitsChanged: (() -> Void)?

    /// Password managers and keychain: never recorded.
    static let defaultExcluded = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.dashlane.dashlanephonefinal", "com.lastpass.LastPass", "com.apple.keychainaccess",
        "com.apple.Passwords", "org.keepassxc.keepassxc", "com.nordpass.macos.NordPass",
    ]

    private init() {
        panelHotKey = Self.load("panelHotKey") ?? .defaultPanel
        pasteOnClick = d.object(forKey: "pasteOnClick") as? Bool ?? true
        maxItems = d.object(forKey: "maxItems") as? Int ?? 300
        retentionDays = d.object(forKey: "retentionDays") as? Int ?? 30
        ocrEnabled = d.object(forKey: "ocrEnabled") as? Bool ?? true
        excludedApps = d.stringArray(forKey: "excludedApps") ?? Self.defaultExcluded
    }

    private func store(_ spec: HotKeySpec, _ key: String) {
        if let data = try? JSONEncoder().encode(spec) { d.set(data, forKey: key) }
    }
    private static func load(_ key: String) -> HotKeySpec? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotKeySpec.self, from: data)
    }
}

// MARK: - Classification

enum Classifier {
    static func classify(_ raw: String) -> ClipKind {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if isLink(s) { return .link }
        if parseColor(s) != nil { return .color }
        if isCode(raw) { return .code }
        return .text
    }

    static func isLink(_ s: String) -> Bool {
        guard !s.isEmpty, !s.contains(where: { $0.isWhitespace }) else { return false }
        var candidate = s
        if candidate.lowercased().hasPrefix("www.") { candidate = "https://" + candidate }
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "mailto" { return true }
        return ["http", "https", "ftp"].contains(scheme) && (url.host?.contains(".") ?? false || url.host == "localhost")
    }

    /// #RGB, #RRGGBB, #RRGGBBAA, rgb(…), rgba(…)
    static func parseColor(_ s: String) -> NSColor? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") {
            let hex = String(t.dropFirst())
            guard [3, 6, 8].contains(hex.count), hex.allSatisfy({ $0.isHexDigit }) else { return nil }
            var full = hex
            if hex.count == 3 { full = hex.map { "\($0)\($0)" }.joined() }
            guard let v = UInt64(full, radix: 16) else { return nil }
            let hasAlpha = full.count == 8
            let r = Double((v >> (hasAlpha ? 24 : 16)) & 0xFF) / 255
            let g = Double((v >> (hasAlpha ? 16 : 8)) & 0xFF) / 255
            let b = Double((v >> (hasAlpha ? 8 : 0)) & 0xFF) / 255
            let a = hasAlpha ? Double(v & 0xFF) / 255 : 1
            return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        }
        let lower = t.lowercased()
        if lower.hasPrefix("rgb"), let open = lower.firstIndex(of: "("), lower.hasSuffix(")") {
            let inner = lower[lower.index(after: open)..<lower.index(before: lower.endIndex)]
            let parts = inner.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" }).compactMap { Double($0) }
            guard parts.count == 3 || parts.count == 4, parts.prefix(3).allSatisfy({ (0...255).contains($0) }) else { return nil }
            let a = parts.count == 4 ? (parts[3] > 1 ? parts[3] / 100 : parts[3]) : 1
            return NSColor(srgbRed: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: a)
        }
        return nil
    }

    static func isCode(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 8 else { return false }
        if (t.hasPrefix("{") && t.hasSuffix("}")) || (t.hasPrefix("[") && t.hasSuffix("]")),
           let d = t.data(using: .utf8), (try? JSONSerialization.jsonObject(with: d)) != nil { return true }
        let lines = t.split(separator: "\n", omittingEmptySubsequences: false)
        let markers = ["func ", "function ", "def ", "class ", "import ", "const ", "let ", "var ", "return ",
                       "=>", "};", "#include", "public ", "private ", "SELECT ", "select ", "</", "/>", "elif ",
                       "fn ", "package ", "#!/", "console.log", "print(", "$ ", "npm ", "git ", "sudo ", "export "]
        var score = 0
        for m in markers where t.contains(m) { score += 1 }
        let symbolLines = lines.filter { l in
            let x = l.trimmingCharacters(in: .whitespaces)
            return x.hasSuffix(";") || x.hasSuffix("{") || x.hasSuffix("}") || x.hasSuffix(":") && x.hasPrefix("def ")
        }.count
        if lines.count >= 2 && symbolLines * 3 >= lines.count { score += 2 }
        if lines.contains(where: { $0.hasPrefix("    ") || $0.hasPrefix("\t") }) && lines.count >= 2 { score += 1 }
        return score >= 2
    }
}

// MARK: - Transformations

enum Transform: String, CaseIterable, Identifiable {
    case uppercase, lowercase, capitalize, cleanSpaces, formatJSON, minifyJSON, cleanURL
    var id: String { rawValue }

    var title: String {
        switch self {
        case .uppercase: return tr("UPPERCASE", "MAJUSCULES")
        case .lowercase: return tr("lowercase", "minuscules")
        case .capitalize: return tr("Title Case", "Première Lettre En Majuscule")
        case .cleanSpaces: return tr("Clean up spaces", "Nettoyer les espaces")
        case .formatJSON: return tr("Format JSON", "Formater le JSON")
        case .minifyJSON: return tr("Minify JSON", "Compacter le JSON")
        case .cleanURL: return tr("Remove link tracking (utm…)", "Retirer le suivi des liens (utm…)")
        }
    }

    var symbol: String {
        switch self {
        case .uppercase: return "textformat.size.larger"
        case .lowercase: return "textformat.size.smaller"
        case .capitalize: return "textformat"
        case .cleanSpaces: return "eraser"
        case .formatJSON: return "curlybraces"
        case .minifyJSON: return "arrow.down.right.and.arrow.up.left"
        case .cleanURL: return "link.badge.plus"
        }
    }

    /// nil if the transform does not apply (e.g. invalid JSON) or changes nothing.
    func apply(_ s: String) -> String? {
        let out: String?
        switch self {
        case .uppercase: out = s.uppercased()
        case .lowercase: out = s.lowercased()
        case .capitalize: out = s.capitalized
        case .cleanSpaces: out = Transform.cleanSpaces(s)
        case .formatJSON: out = Transform.json(s, pretty: true)
        case .minifyJSON: out = Transform.json(s, pretty: false)
        case .cleanURL: out = Transform.cleanURLs(in: s)
        }
        guard let out, out != s else { return nil }
        return out
    }

    static func cleanSpaces(_ s: String) -> String {
        var lines = s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                line.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
                    .trimmingCharacters(in: .whitespaces)
            }
        var collapsed: [String] = []
        for l in lines {
            if l.isEmpty && (collapsed.last?.isEmpty ?? true) { continue }
            collapsed.append(l)
        }
        while collapsed.last?.isEmpty == true { collapsed.removeLast() }
        lines = collapsed
        return lines.joined(separator: "\n")
    }

    static func json(_ s: String, pretty: Bool) -> String? {
        guard let d = s.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]),
              obj is [Any] || obj is [String: Any] else { return nil }
        var opts: JSONSerialization.WritingOptions = [.withoutEscapingSlashes, .sortedKeys]
        if pretty { opts.insert(.prettyPrinted) }
        guard let out = try? JSONSerialization.data(withJSONObject: obj, options: opts) else { return nil }
        return String(data: out, encoding: .utf8)
    }

    static let trackingParams: Set<String> = [
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "ttclid", "li_fat_id",
        "mc_cid", "mc_eid", "igshid", "igsh", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsctatracking",
        "ref_src", "ref_url", "si", "spm", "scid", "mkt_tok", "oly_anon_id", "oly_enc_id", "vero_id", "_ga", "_gl",
    ]

    static func cleanURL(_ url: URL) -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false), let items = comps.queryItems else { return url }
        let kept = items.filter { item in
            let n = item.name.lowercased()
            return !n.hasPrefix("utm_") && !trackingParams.contains(n)
        }
        comps.queryItems = kept.isEmpty ? nil : kept
        return comps.url ?? url
    }

    static func cleanURLs(in s: String) -> String {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return s }
        var result = s
        let ns = s as NSString
        let matches = detector.matches(in: s, range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() {
            let original = ns.substring(with: m.range)
            guard let url = URL(string: original), url.scheme?.hasPrefix("http") == true else { continue }
            let cleaned = cleanURL(url).absoluteString
            if cleaned != original, let r = Range(m.range, in: result) { result.replaceSubrange(r, with: cleaned) }
        }
        return result
    }
}

// MARK: - Search

enum Search {
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    /// Score > 0 if every query word is present (substring), otherwise subsequence match for a single word.
    static func score(_ query: String, in haystack: String) -> Int {
        let q = fold(query).trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return 1 }
        let h = fold(haystack)
        let tokens = q.split(separator: " ").map(String.init)
        var total = 0
        var allFound = true
        for t in tokens {
            guard let r = h.range(of: t) else { allFound = false; break }
            var s = 10
            if r.lowerBound == h.startIndex { s += 8 }
            else {
                let before = h[h.index(before: r.lowerBound)]
                if !before.isLetter && !before.isNumber { s += 5 }   // word start
            }
            total += s
        }
        if allFound { return total }
        // tolerance: letters in order (e.g. "gthb" -> "github")
        if tokens.count == 1, q.count >= 3, isSubsequence(q, of: h) { return 2 }
        return 0
    }

    static func isSubsequence(_ needle: String, of hay: String) -> Bool {
        var it = needle.makeIterator()
        var c = it.next()
        for ch in hay where ch == c { c = it.next(); if c == nil { return true } }
        return c == nil
    }
}

// MARK: - Storage

final class ClipStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []   // most recent first
    @Published var snippets: [Snippet] = [] { didSet { saveSnippets() } }

    let dir: URL
    var imagesDir: URL { dir.appendingPathComponent("images", isDirectory: true) }
    var richDir: URL { dir.appendingPathComponent("rich", isDirectory: true) }
    private var indexURL: URL { dir.appendingPathComponent("history.json") }
    private var snippetsURL: URL { dir.appendingPathComponent("snippets.json") }
    private var saveWork: DispatchWorkItem?
    var autosave = true

    init(dir: URL) {
        self.dir = dir
        for d in [dir, imagesDir, richDir] {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            // clipboard history is private: owner-only access
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: d.path)
        }
        load()
    }

    static var defaultDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Clip", isDirectory: true)
    }

    // Load / save

    func load() {
        let dec = JSONDecoder()
        if let d = try? Data(contentsOf: indexURL), let list = try? dec.decode([ClipItem].self, from: d) { items = list }
        if let d = try? Data(contentsOf: snippetsURL), let list = try? dec.decode([Snippet].self, from: d) { snippets = list }
    }

    func saveNow() {
        saveWork?.cancel()
        let snapshot = items
        if let d = try? JSONEncoder().encode(snapshot) { try? d.write(to: indexURL, options: .atomic) }
    }

    private func scheduleSave() {
        guard autosave else { return }
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    private func saveSnippets() {
        if let d = try? JSONEncoder().encode(snippets) { try? d.write(to: snippetsURL, options: .atomic) }
    }

    // Hash

    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func hash(text: String) -> String { hash(Data(("t:" + text).utf8)) }
    static func hash(files: [String]) -> String { hash(Data(("f:" + files.joined(separator: "\n")).utf8)) }

    // Add (with deduplication: existing content moves back to the top)

    @discardableResult
    func add(_ item: ClipItem, image: Data? = nil, rtf: Data? = nil, html: Data? = nil) -> ClipItem {
        if let i = items.firstIndex(where: { $0.hash == item.hash }) {
            var existing = items.remove(at: i)
            existing.date = item.date
            existing.sourceBundleID = item.sourceBundleID ?? existing.sourceBundleID
            existing.sourceName = item.sourceName ?? existing.sourceName
            existing.isRemote = item.isRemote
            if item.isCapture { existing.isCapture = true; existing.fileURLs = item.fileURLs }
            items.insert(existing, at: 0)
            scheduleSave()
            return existing
        }
        var new = item
        if let image {
            let name = new.id.uuidString + ".png"
            try? image.write(to: imagesDir.appendingPathComponent(name))
            new.imageFile = name
        }
        if let rtf { try? rtf.write(to: richDir.appendingPathComponent(new.id.uuidString + ".rtf")); new.hasRTF = true }
        if let html { try? html.write(to: richDir.appendingPathComponent(new.id.uuidString + ".html")); new.hasHTML = true }
        items.insert(new, at: 0)
        prune()
        scheduleSave()
        return new
    }

    func item(_ id: UUID) -> ClipItem? { items.first { $0.id == id } }

    func bump(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var it = items.remove(at: i)
        it.date = Date()
        items.insert(it, at: 0)
        scheduleSave()
    }

    func togglePin(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        scheduleSave()
    }

    func setOCR(_ id: UUID, _ text: String?) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].ocrText = text
        scheduleSave()
    }

    func delete(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        removeFiles(items[i])
        items.remove(at: i)
        scheduleSave()
    }

    /// Clears the history; pinned items are kept.
    func clearAll() {
        for it in items where !it.pinned { removeFiles(it) }
        items.removeAll { !$0.pinned }
        scheduleSave()
    }

    /// Count and age limits (pinned items are never deleted).
    func prune(maxItems: Int = ClipSettings.shared.maxItems, retentionDays: Int = ClipSettings.shared.retentionDays, now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86400)
        var kept: [ClipItem] = []
        var unpinned = 0
        for it in items {
            if it.pinned { kept.append(it); continue }
            if it.date < cutoff || unpinned >= maxItems { removeFiles(it); continue }
            unpinned += 1
            kept.append(it)
        }
        if kept.count != items.count { items = kept; scheduleSave() }
    }

    private func removeFiles(_ it: ClipItem) {
        if let f = it.imageFile { try? FileManager.default.removeItem(at: imagesDir.appendingPathComponent(f)) }
        try? FileManager.default.removeItem(at: richDir.appendingPathComponent(it.id.uuidString + ".rtf"))
        try? FileManager.default.removeItem(at: richDir.appendingPathComponent(it.id.uuidString + ".html"))
    }

    // Data access

    func imageURL(_ it: ClipItem) -> URL? { it.imageFile.map { imagesDir.appendingPathComponent($0) } }
    func rtf(_ it: ClipItem) -> Data? { it.hasRTF ? try? Data(contentsOf: richDir.appendingPathComponent(it.id.uuidString + ".rtf")) : nil }
    func html(_ it: ClipItem) -> Data? { it.hasHTML ? try? Data(contentsOf: richDir.appendingPathComponent(it.id.uuidString + ".html")) : nil }
}
