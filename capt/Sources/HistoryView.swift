// Menu bar popover: screenshot history, drag and drop, hover actions.
import SwiftUI
import Cocoa

struct CaptureItem: Identifiable, Equatable {
    let url: URL
    let date: Date
    var id: URL { url }
}

final class HistoryModel: ObservableObject {
    @Published var items: [CaptureItem] = []
    @Published var thumbs: [URL: NSImage] = [:]
    @Published var totalCount = 0
    @Published var toast: String?
    let limit = 12

    var onCapture: () -> Void = {}
    var onCaptureFull: () -> Void = {}
    var onSettings: () -> Void = {}
    var onClose: () -> Void = {}

    private var toastWork: DispatchWorkItem?

    func refresh() {
        let dir = AppSettings.shared.captureDir
        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let images = urls.filter { ["png", "jpg", "jpeg", "heic"].contains($0.pathExtension.lowercased()) }
        let dated = images.map { u -> CaptureItem in
            let v = try? u.resourceValues(forKeys: Set(keys))
            return CaptureItem(url: u, date: v?.creationDate ?? v?.contentModificationDate ?? .distantPast)
        }.sorted { $0.date > $1.date }

        totalCount = dated.count
        items = Array(dated.prefix(limit))
        let live = Set(items.map(\.url))
        thumbs = thumbs.filter { live.contains($0.key) }
        for it in items where thumbs[it.url] == nil {
            let url = it.url
            DispatchQueue.global(qos: .userInitiated).async {
                let t = makeThumbnail(url, maxPixel: 480)
                DispatchQueue.main.async { if let t { self.thumbs[url] = t } }
            }
        }
    }

    func showToast(_ s: String) {
        toastWork?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { toast = s }
        let w = DispatchWorkItem { [weak self] in withAnimation(.easeOut(duration: 0.2)) { self?.toast = nil } }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: w)
    }

    // Actions
    func copy(_ item: CaptureItem) { copyImageToClipboard(item.url); showToast(tr("Copied to clipboard", "Copiée dans le presse-papiers")) }
    func open(_ item: CaptureItem) { NSWorkspace.shared.open(item.url); onClose() }
    func reveal(_ item: CaptureItem) { NSWorkspace.shared.activateFileViewerSelecting([item.url]); onClose() }
    func sendToClaude(_ item: CaptureItem) { onClose(); ClaudeBridge.send(item.url) }
    func trash(_ item: CaptureItem) {
        NSWorkspace.shared.recycle([item.url]) { _, _ in
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { self.refresh() }
                self.showToast(tr("Moved to Trash", "Mise à la corbeille"))
            }
        }
    }
    func openFolder() {
        try? FileManager.default.createDirectory(at: AppSettings.shared.captureDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppSettings.shared.captureDir)
        onClose()
    }
}

struct HistoryView: View {
    @ObservedObject var model: HistoryModel
    @ObservedObject var settings = AppSettings.shared
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.6)
            if model.items.isEmpty { emptyState } else { grid }
            Divider().opacity(0.6)
            footer
        }
        .frame(width: 348)
        .overlay(alignment: .bottom) {
            if let t = model.toast {
                Label(t, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                    .padding(.bottom, 52)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(tr("Screenshots", "Captures")).font(.system(size: 13, weight: .semibold))
            Spacer()
            Button(action: model.onCapture) {
                HStack(spacing: 5) {
                    Image(systemName: "camera.viewfinder")
                    Text(tr("Capture", "Capturer"))
                    Text(settings.captureHotKey.display).foregroundStyle(.secondary)
                }
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .fixedSize()
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .help(tr("Capture Area", "Capturer une zone"))
            Button(action: model.onCaptureFull) { Image(systemName: "display").font(.system(size: 13)) }
                .buttonStyle(PillButtonStyle(prominent: false))
                .help(tr("Capture Entire Screen (\(settings.fullScreenHotKey.display))", "Capturer l'écran entier (\(settings.fullScreenHotKey.display))"))
            Button(action: model.onSettings) { Image(systemName: "gearshape").font(.system(size: 13)) }
                .buttonStyle(PillButtonStyle(prominent: false))
                .help(tr("Settings", "Réglages"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.tertiary)
            Text(tr("No Screenshots", "Aucune capture")).font(.system(size: 13, weight: .semibold))
            Text(tr("Press \(settings.captureHotKey.display) to get started", "Appuie sur \(settings.captureHotKey.display) pour commencer"))
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(model.items) { item in
                    CaptureCell(item: item, thumb: model.thumbs[item.url], model: model)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .padding(12)
        }
        .frame(height: model.items.count > 4 ? 372 : CGFloat((model.items.count + 1) / 2) * 128 + 24)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button(action: model.openFolder) {
                Label(tr("Open Folder", "Ouvrir le dossier"), systemImage: "folder").font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            Spacer()
            Text(model.totalCount == 1 ? tr("1 screenshot", "1 capture") : tr("\(model.totalCount) screenshots", "\(model.totalCount) captures"))
                .font(.system(size: 11)).foregroundStyle(.tertiary)
            Button(tr("Quit", "Quitter")) { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

struct CaptureCell: View {
    let item: CaptureItem
    let thumb: NSImage?
    @ObservedObject var model: HistoryModel
    @State private var hover = false

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Lang.locale
        f.unitsStyle = .short
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .topTrailing) {
                // Color.clear fixes the cell size; the image fills it without ever overflowing
                Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 96)
                .overlay {
                    if let thumb {
                        Image(nsImage: thumb).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle().fill(.quaternary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.primary.opacity(hover ? 0.25 : 0.1), lineWidth: 0.5))
                .shadow(color: .black.opacity(hover ? 0.18 : 0.06), radius: hover ? 6 : 2, y: hover ? 3 : 1)

                if hover {
                    HStack(spacing: 4) {
                        CellAction(symbol: "terminal.fill", help: tr("Send to Claude Code", "Envoyer à Claude Code")) { model.sendToClaude(item) }
                        CellAction(symbol: "doc.on.doc", help: tr("Copy", "Copier")) { model.copy(item) }
                        CellAction(symbol: "folder", help: tr("Show in Finder", "Afficher dans le Finder")) { model.reveal(item) }
                        CellAction(symbol: "trash", help: tr("Move to Trash", "Mettre à la corbeille")) { model.trash(item) }
                    }
                    .padding(6)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .topTrailing)))
                }
            }
            HStack(spacing: 4) {
                Text(appLabel(for: item.url)).font(.system(size: 11, weight: .medium)).lineLimit(1)
                Spacer(minLength: 2)
                Text(Self.relative.localizedString(for: item.date, relativeTo: Date()))
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .scaleEffect(hover ? 1.02 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hover)
        .contentShape(Rectangle())
        .onHover { h in hover = h }
        .onTapGesture { model.open(item) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .help(tr("Click: open · Drag: drop anywhere", "Clic : ouvrir · Glisser : déposer où tu veux"))
        .contextMenu {
            Button(tr("Send to Claude Code", "Envoyer à Claude Code")) { model.sendToClaude(item) }
            Button(tr("Copy", "Copier")) { model.copy(item) }
            Button(tr("Open in Preview", "Ouvrir dans Aperçu")) { model.open(item) }
            Button(tr("Show in Finder", "Afficher dans le Finder")) { model.reveal(item) }
            Divider()
            Button(tr("Move to Trash", "Mettre à la corbeille"), role: .destructive) { model.trash(item) }
        }
    }
}

struct CellAction: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.black.opacity(hover ? 0.7 : 0.45)))
                .background(Circle().fill(.ultraThinMaterial))
                .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct PillButtonStyle: ButtonStyle {
    let prominent: Bool
    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, prominent: prominent)
    }

    struct PillBody: View {
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        @State private var hover = false
        var body: some View {
            configuration.label
                .padding(.horizontal, prominent ? 10 : 7)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(prominent ? Color.accentColor.opacity(configuration.isPressed ? 0.28 : (hover ? 0.22 : 0.15))
                                        : Color.primary.opacity(configuration.isPressed ? 0.14 : (hover ? 0.09 : 0.0)))
                )
                .foregroundStyle(prominent ? Color.accentColor : Color.primary)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.12), value: hover)
        }
    }
}
