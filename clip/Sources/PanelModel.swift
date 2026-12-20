// Panel state: search, filters, selection, actions.
import Cocoa
import SwiftUI

enum ClipFilter: String, CaseIterable, Identifiable {
    case all, pinned, text, images, links, files, snippets
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return tr("All", "Tout")
        case .pinned: return tr("Pinned", "Épinglés")
        case .text: return tr("Text", "Texte")
        case .images: return tr("Images", "Images")
        case .links: return tr("Links", "Liens")
        case .files: return tr("Files", "Fichiers")
        case .snippets: return tr("Snippets", "Snippets")
        }
    }
    var symbol: String {
        switch self {
        case .all: return "tray.full"
        case .pinned: return "pin.fill"
        case .text: return "text.alignleft"
        case .images: return "photo"
        case .links: return "link"
        case .files: return "doc"
        case .snippets: return "text.badge.star"
        }
    }
    func matches(_ it: ClipItem) -> Bool {
        switch self {
        case .all, .snippets: return true
        case .pinned: return it.pinned
        case .text: return it.kind == .text || it.kind == .code || it.kind == .color
        case .images: return it.kind == .image
        case .links: return it.kind == .link
        case .files: return it.kind == .file
        }
    }
}

enum Row: Identifiable, Equatable {
    case clip(ClipItem)
    case snippet(Snippet)
    var id: String {
        switch self {
        case .clip(let c): return "c-\(c.id)"
        case .snippet(let s): return "s-\(s.id)"
        }
    }
}

enum Overlay: Equatable {
    case none
    case preview(String)                  // row id
    case textResult(title: String, text: String?, loading: Bool)
    case confirmClear
}

final class PanelModel: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { selection = 0 } } }
    @Published var filter: ClipFilter = .all { didSet { selection = 0 } }
    @Published var selection = 0
    @Published var overlay: Overlay = .none
    @Published var focusToken = 0
    @Published var lastMouse = NSPoint.zero

    let store: ClipStore

    // actions wired up by the AppDelegate
    var onActivate: (Row, _ plain: Bool, _ paste: Bool) -> Void = { _, _, _ in }
    var onClose: () -> Void = {}
    var onSettings: () -> Void = {}
    var onTransform: (ClipItem, Transform) -> Void = { _, _ in }
    var onOCR: (ClipItem) -> Void = { _ in }
    var onUseResult: (String, _ paste: Bool) -> Void = { _, _ in }

    init(store: ClipStore) {
        self.store = store
    }

    func reset() {
        query = ""
        filter = .all
        selection = 0
        overlay = .none
        lastMouse = NSEvent.mouseLocation   // hover only counts after a real mouse movement
        focusToken += 1
    }

    var rows: [Row] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if filter == .snippets { return snippetRows(q) }
        let list = store.items.filter(filter.matches)
        var result: [Row]
        if q.isEmpty {
            let pinned = filter == .all ? list.filter(\.pinned) : []
            let rest = filter == .all ? list.filter { !$0.pinned } : list
            result = (pinned + rest).map(Row.clip)
        } else {
            result = list.map { ($0, Search.score(q, in: $0.searchText)) }
                .filter { $0.1 > 0 }
                .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.date > $1.0.date }
                .map { Row.clip($0.0) }
            if filter == .all { result += snippetRows(q) }
        }
        return result
    }

    private func snippetRows(_ q: String) -> [Row] {
        store.snippets
            .map { ($0, Search.score(q, in: $0.title + " " + $0.content)) }
            .filter { $0.1 > 0 }
            .sorted { q.isEmpty ? false : $0.1 > $1.1 }
            .map { Row.snippet($0.0) }
    }

    var selectedRow: Row? {
        let r = rows
        return r.indices.contains(selection) ? r[selection] : nil
    }

    var selectedClip: ClipItem? {
        if case .clip(let c) = selectedRow { return c }
        return nil
    }

    // Navigation

    func move(_ delta: Int) {
        let count = rows.count
        guard count > 0 else { return }
        lastMouse = NSEvent.mouseLocation   // keyboard stays in control as long as the mouse doesn't move
        selection = max(0, min(count - 1, selection + delta))
    }

    func cycleFilter(_ delta: Int) {
        let all = ClipFilter.allCases
        let i = all.firstIndex(of: filter) ?? 0
        filter = all[(i + delta + all.count) % all.count]
    }

    func activateSelected(plain: Bool, copyOnly: Bool) {
        guard let row = selectedRow else { return }
        onActivate(row, plain, !copyOnly && ClipSettings.shared.pasteOnClick)
    }

    func activate(index: Int, plain: Bool = false) {
        let r = rows
        guard r.indices.contains(index) else { return }
        selection = index
        onActivate(r[index], plain, ClipSettings.shared.pasteOnClick)
    }

    func togglePreview() {
        if case .preview = overlay { overlay = .none; return }
        if let row = selectedRow { overlay = .preview(row.id) }
    }

    func pinSelected() {
        guard let c = selectedClip else { return }
        store.togglePin(c.id)
    }

    func deleteSelected() {
        switch selectedRow {
        case .clip(let c): store.delete(c.id)
        case .snippet(let s): store.snippets.removeAll { $0.id == s.id }
        case nil: return
        }
        selection = min(selection, max(0, rows.count - 1))
    }

    /// Escape: closes the preview, then clears the search, then closes the panel.
    func escape() {
        if overlay != .none { overlay = .none }
        else if !query.isEmpty { query = "" }
        else if filter != .all { filter = .all }
        else { onClose() }
    }

    func saveAsSnippet(_ it: ClipItem) {
        guard let t = it.text else { return }
        let title = t.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first.map(String.init) ?? "Snippet"
        store.snippets.insert(Snippet(title: String(title.prefix(40)), content: t), at: 0)
        HUD.show(tr("Saved to snippets", "Enregistré dans les snippets"), symbol: "text.badge.star")
    }

    func row(for id: String) -> Row? {
        if id.hasPrefix("c-"), let u = UUID(uuidString: String(id.dropFirst(2))), let c = store.item(u) { return .clip(c) }
        if id.hasPrefix("s-"), let u = UUID(uuidString: String(id.dropFirst(2))), let s = store.snippets.first(where: { $0.id == u }) {
            return .snippet(s)
        }
        return nil
    }
}

// MARK: - App icons (cache)

enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    static func icon(_ bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let i = cache[bundleID] { return i }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = img
        return img
    }
}

let relativeFormatter: RelativeDateTimeFormatter = {
    let f = RelativeDateTimeFormatter()
    f.locale = Lang.locale
    f.unitsStyle = .short
    return f
}()
