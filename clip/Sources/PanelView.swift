// Panel UI (SwiftUI).
import SwiftUI
import Cocoa

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var store: ClipStore
    @FocusState private var searchFocused: Bool

    static let size = CGSize(width: 420, height: 520)

    var body: some View {
        let rows = model.rows
        VStack(spacing: 0) {
            header
            chips
            Divider().opacity(0.5)
            ZStack {
                if rows.isEmpty { emptyState } else { list(rows) }
                overlayView
            }
            .frame(maxHeight: .infinity)
            Divider().opacity(0.5)
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(VisualEffect(material: .popover))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { _ in searchFocused = true }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 14, weight: .medium))
            TextField(tr("Search clipboard", "Rechercher dans le presse-papiers"), text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
            if !model.query.isEmpty {
                Button { model.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }.buttonStyle(.plain)
            }
            IconButton(symbol: "gearshape", help: tr("Settings", "Réglages")) { model.onSettings() }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var chips: some View {
        HStack(spacing: 4) {
            ForEach(ClipFilter.allCases) { f in
                Button { withAnimation(.easeOut(duration: 0.15)) { model.filter = f } } label: {
                    Text(f.title)
                        .font(.system(size: 11, weight: model.filter == f ? .semibold : .regular))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(model.filter == f ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05)))
                        .foregroundStyle(model.filter == f ? Color.accentColor : Color.primary.opacity(0.8))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 9)
    }

    // MARK: List

    private func list(_ rows: [Row]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        RowView(row: row, index: index, selected: index == model.selection, model: model, store: store)
                            .id(row.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .onChange(of: model.selection) { sel in
                guard rows.indices.contains(sel) else { return }
                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(rows[sel].id, anchor: nil) }
            }
            .onChange(of: model.filter) { _ in if let f = rows.first { proxy.scrollTo(f.id, anchor: .top) } }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: model.query.isEmpty ? "clipboard" : "magnifyingglass")
                .font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary)
            Text(model.query.isEmpty ? (model.filter == .snippets ? tr("No snippets", "Aucun snippet") : tr("Nothing here yet", "Rien ici pour l'instant"))
                                     : tr("No results", "Aucun résultat"))
                .font(.system(size: 13, weight: .semibold))
            Text(model.query.isEmpty
                 ? (model.filter == .snippets ? tr("Right-click a text › Save as snippet, or Settings › Snippets", "Clic droit sur un texte › Enregistrer comme snippet, ou Réglages › Snippets")
                                              : tr("Copy something with ⌘C and it will show up here", "Copie quelque chose avec ⌘C, il apparaîtra ici"))
                 : tr("Try another word", "Essaie un autre mot"))
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Overlays

    @ViewBuilder private var overlayView: some View {
        switch model.overlay {
        case .none:
            EmptyView()
        case .preview(let id):
            if let row = model.row(for: id) {
                OverlayCard {
                    PreviewContent(row: row, store: store)
                } actions: {
                    Button(tr("Close", "Fermer")) { model.overlay = .none }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(tr("Copy", "Copier")) { model.overlay = .none; model.onActivate(row, false, false) }
                    Button(tr("Paste", "Coller")) { model.overlay = .none; model.onActivate(row, false, true) }.buttonStyle(.borderedProminent)
                }
            }
        case .textResult(let title, let text, let loading):
            OverlayCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if loading {
                        HStack { ProgressView().controlSize(.small); Text(tr("Reading text in image…", "Lecture du texte de l'image…")).foregroundStyle(.secondary) }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let text {
                        ScrollView { Text(text).font(.system(size: 13)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    } else {
                        Text(tr("No text found in this image.", "Aucun texte trouvé dans cette image.")).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            } actions: {
                Button(tr("Close", "Fermer")) { model.overlay = .none }
                Spacer()
                if let text, !loading {
                    Button(tr("Copy", "Copier")) { model.overlay = .none; model.onUseResult(text, false) }
                    Button(tr("Paste", "Coller")) { model.overlay = .none; model.onUseResult(text, true) }.buttonStyle(.borderedProminent)
                }
            }
        case .confirmClear:
            OverlayCard {
                VStack(spacing: 10) {
                    Image(systemName: "trash").font(.system(size: 28, weight: .light)).foregroundStyle(.secondary)
                    Text(tr("Clear all history?", "Effacer tout l'historique ?")).font(.system(size: 14, weight: .semibold))
                    Text(tr("Pinned items and snippets are kept.", "Les éléments épinglés et les snippets sont conservés.")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } actions: {
                Button(tr("Cancel", "Annuler")) { model.overlay = .none }
                Spacer()
                Button(tr("Clear", "Effacer"), role: .destructive) { store.clearAll(); model.overlay = .none; model.selection = 0 }
                    .buttonStyle(.borderedProminent).tint(.red)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            KeyHint(key: "↩", label: ClipSettings.shared.pasteOnClick ? tr("Paste", "Coller") : tr("Copy", "Copier"))
            KeyHint(key: "⌥↩", label: tr("Plain text", "Texte brut"))
            KeyHint(key: "␣", label: tr("Preview", "Aperçu"))
            KeyHint(key: "⌘P", label: tr("Pin", "Épingler"))
            Spacer()
            Menu {
                Button(tr("Clear history…", "Effacer l'historique…")) { model.overlay = .confirmClear }
                Divider()
                Button(tr("Settings…", "Réglages…")) { model.onSettings() }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Row

struct RowView: View {
    let row: Row
    let index: Int
    let selected: Bool
    @ObservedObject var model: PanelModel
    let store: ClipStore

    var body: some View {
        HStack(spacing: 10) {
            LeadingVisual(row: row, store: store)
            VStack(alignment: .leading, spacing: 2) {
                content
                meta
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.2) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            // only follow the mouse if it really moved (otherwise keyboard scrolling "jumps")
            let m = NSEvent.mouseLocation
            let moved = abs(m.x - model.lastMouse.x) + abs(m.y - model.lastMouse.y) > 2
            if inside && moved { model.lastMouse = m; model.selection = index }
        }
        .onTapGesture { model.activate(index: index, plain: NSEvent.modifierFlags.contains(.option)) }
        .onDrag { dragProvider() }
        .contextMenu { contextMenu }
    }

    @ViewBuilder private var content: some View {
        switch row {
        case .snippet(let s):
            Text(s.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Text(s.content.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        case .clip(let c):
            switch c.kind {
            case .image:
                Text(c.isCapture ? tr("Screenshot", "Capture d'écran") : tr("Image", "Image"))
                    .font(.system(size: 13, weight: .medium))
                + Text(c.imageWidth.map { "  \(Int($0))×\(Int(c.imageHeight ?? 0))" } ?? "")
                    .font(.system(size: 11)).foregroundColor(.secondary)
            case .file:
                let names = (c.fileURLs ?? []).map { ($0 as NSString).lastPathComponent }
                Text(names.first ?? tr("File", "Fichier")).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if names.count > 1 {
                    Text(tr("+ \(names.count - 1) more", "+ \(names.count - 1) autre\(names.count > 2 ? "s" : "")")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            case .link:
                let u = URL(string: c.text ?? "")
                Text(u?.host ?? c.text ?? "").font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(c.text ?? "").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            case .color:
                Text(c.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
            case .code:
                Text(preview(c.text, lines: 2)).font(.system(size: 11.5, design: .monospaced)).lineLimit(2)
            case .text:
                Text(preview(c.text, lines: 2)).font(.system(size: 13)).lineLimit(2)
            }
        }
    }

    @ViewBuilder private var meta: some View {
        if case .clip(let c) = row {
            HStack(spacing: 5) {
                if c.pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.orange) }
                if c.isRemote { Image(systemName: "iphone").font(.system(size: 9)) }
                if c.isCapture { Image(systemName: "camera.viewfinder").font(.system(size: 9)) }
                Text(relativeFormatter.localizedString(for: c.date, relativeTo: Date())
                     + " · " + c.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.locale)))
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        } else {
            Label("Snippet", systemImage: "text.badge.star").font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
    }

    private func preview(_ s: String?, lines: Int) -> String {
        let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = t.split(separator: "\n", omittingEmptySubsequences: true).prefix(lines)
        return parts.map { String($0.prefix(200)) }.joined(separator: "\n")
    }

    private func dragProvider() -> NSItemProvider {
        switch row {
        case .snippet(let s): return NSItemProvider(object: s.content as NSString)
        case .clip(let c):
            switch c.kind {
            case .image:
                if let u = store.imageURL(c), let p = NSItemProvider(contentsOf: u) { return p }
            case .file:
                if let f = c.fileURLs?.first, let p = NSItemProvider(contentsOf: URL(fileURLWithPath: f)) { return p }
            default: break
            }
            return NSItemProvider(object: (c.text ?? "") as NSString)
        }
    }

    @ViewBuilder private var contextMenu: some View {
        Button(tr("Paste", "Coller")) { model.onActivate(row, false, true) }
        if case .clip(let c) = row {
            if c.isTextual { Button(tr("Paste as plain text", "Coller en texte brut")) { model.onActivate(row, true, true) } }
            Button(tr("Copy", "Copier")) { model.onActivate(row, false, false) }
            Button(tr("Preview", "Aperçu")) { model.overlay = .preview(row.id) }
            Divider()
            Button(c.pinned ? tr("Unpin", "Désépingler") : tr("Pin", "Épingler")) { store.togglePin(c.id) }
            if c.isTextual, let text = c.text {
                Button(tr("Save as snippet", "Enregistrer comme snippet")) { model.saveAsSnippet(c) }
                Menu(tr("Transform and paste", "Transformer et coller")) {
                    ForEach(Transform.allCases.filter { $0.apply(text) != nil }) { t in
                        Button(t.title) { model.onTransform(c, t) }
                    }
                }
            }
            if c.kind == .image {
                Button(tr("Copy text from image", "Copier le texte de l'image")) { model.onOCR(c) }
            }
            if let path = c.kind == .image ? (c.fileURLs?.first ?? store.imageURL(c)?.path) : c.fileURLs?.first {
                Button(tr("Show in Finder", "Afficher dans le Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    model.onClose()
                }
            }
            if c.kind == .link, let u = URL(string: c.text ?? "") {
                Button(tr("Open link", "Ouvrir le lien")) { NSWorkspace.shared.open(u); model.onClose() }
            }
            Divider()
            Button(tr("Delete", "Supprimer"), role: .destructive) { store.delete(c.id) }
        } else if case .snippet(let s) = row {
            Button(tr("Copy", "Copier")) { model.onActivate(row, false, false) }
            Divider()
            Button(tr("Delete snippet", "Supprimer le snippet"), role: .destructive) { store.snippets.removeAll { $0.id == s.id } }
        }
    }
}

struct LeadingVisual: View {
    let row: Row
    let store: ClipStore

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            main
                .frame(width: 34, height: 34)
            if case .clip(let c) = row, c.kind != .text, let icon = AppIcons.icon(c.sourceBundleID) {
                Image(nsImage: icon).resizable().frame(width: 14, height: 14).offset(x: 3, y: 3)
            }
        }
        .frame(width: 36, height: 36)
    }

    @ViewBuilder private var main: some View {
        switch row {
        case .snippet:
            symbolTile("text.badge.star", .purple)
        case .clip(let c):
            switch c.kind {
            case .image:
                if let u = store.imageURL(c), let t = makeThumbnail(u, maxPixel: 120) {
                    Image(nsImage: t).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
                } else { symbolTile("photo", .blue) }
            case .color:
                let col = Classifier.parseColor(c.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? .gray
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(nsColor: col))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
            case .link: symbolTile("link", .blue)
            case .code: symbolTile("chevron.left.forwardslash.chevron.right", .green)
            case .file:
                if let f = c.fileURLs?.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: f)).resizable().frame(width: 32, height: 32)
                } else { symbolTile("doc", .gray) }
            case .text:
                if let icon = AppIcons.icon(c.sourceBundleID) {
                    Image(nsImage: icon).resizable().frame(width: 28, height: 28)
                } else { symbolTile("text.alignleft", .gray) }
            }
        }
    }

    private func symbolTile(_ symbol: String, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(color.opacity(0.16))
            .overlay(Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(color))
    }
}

// MARK: - Preview

struct PreviewContent: View {
    let row: Row
    let store: ClipStore

    var body: some View {
        switch row {
        case .snippet(let s):
            VStack(alignment: .leading, spacing: 6) {
                Text(s.title).font(.system(size: 13, weight: .semibold))
                ScrollView { Text(s.content).font(.system(size: 13)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            }
        case .clip(let c):
            VStack(alignment: .leading, spacing: 8) {
                switch c.kind {
                case .image:
                    if let u = store.imageURL(c), let img = NSImage(contentsOf: u) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .file:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(c.fileURLs ?? [], id: \.self) { p in
                                HStack {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 28, height: 28)
                                    VStack(alignment: .leading) {
                                        Text((p as NSString).lastPathComponent).font(.system(size: 13, weight: .medium))
                                        Text((p as NSString).deletingLastPathComponent).font(.system(size: 11)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .color:
                    let col = Classifier.parseColor(c.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? .gray
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: col)).frame(height: 120)
                    Text(c.text ?? "").font(.system(size: 15, design: .monospaced)).textSelection(.enabled)
                default:
                    ScrollView {
                        Text(c.text ?? "")
                            .font(c.kind == .code ? .system(size: 12, design: .monospaced) : .system(size: 13))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Text(info(c)).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private func info(_ c: ClipItem) -> String {
        var parts: [String] = []
        if let s = c.sourceName { parts.append(s) }
        parts.append(c.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.locale)))
        if c.isTextual, let t = c.text {
            let words = t.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
            parts.append(tr("\(t.count) characters · \(words) words", "\(t.count) caractères · \(words) mots"))
        }
        if let w = c.imageWidth, let h = c.imageHeight { parts.append("\(Int(w))×\(Int(h)) px") }
        return parts.joined(separator: " · ")
    }
}

struct OverlayCard<Content: View, Actions: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions
    var body: some View {
        VStack(spacing: 10) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 8) { actions }
        }
        .padding(14)
        .background(VisualEffect(material: .popover))
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
}

// MARK: - Small components

struct IconButton: View {
    let symbol: String
    let help: String
    var tint: Color? = nil
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint ?? Color.secondary)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(hover ? 0.08 : 0)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct KeyHint: View {
    let key: String
    let label: String
    var body: some View {
        HStack(spacing: 4) {
            Text(key).font(.system(size: 10, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.08)))
            Text(label).font(.system(size: 10.5))
        }
        .foregroundStyle(.secondary)
    }
}
