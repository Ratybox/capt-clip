// Settings (General, Snippets, Privacy tabs).
import SwiftUI
import Cocoa
import Carbon.HIToolbox

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, snippets, privacy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: return tr("General", "Général")
        case .snippets: return tr("Snippets", "Snippets")
        case .privacy: return tr("Privacy", "Confidentialité")
        }
    }
}

struct SettingsView: View {
    let store: ClipStore
    @State private var tab: SettingsTab = .general
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(SettingsTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 330)
            .padding(.top, 12)
            .padding(.bottom, 4)
            Group {
                switch tab {
                case .general: GeneralSettings(store: store)
                case .snippets: SnippetsSettings(store: store)
                case .privacy: PrivacySettings()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 520, height: 540)
        .onReceive(NotificationCenter.default.publisher(for: .init("clip.settingsTab"))) { n in
            if let t = n.object as? SettingsTab { tab = t }
        }
    }
}

final class SystemStatus: ObservableObject {
    @Published var trusted = Accessibility.isTrusted
    @Published var login = LoginItem.isEnabled
    @Published var loginNeedsApproval = LoginItem.needsApproval
    private var timer: Timer?
    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }
    func stop() { timer?.invalidate() }
    func refresh() {
        trusted = Accessibility.isTrusted
        login = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.needsApproval
    }
}

struct GeneralSettings: View {
    let store: ClipStore
    @ObservedObject var s = ClipSettings.shared
    @StateObject private var sys = SystemStatus()
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { sys.login }, set: { LoginItem.set($0); sys.refresh() })) {
                    Text(tr("Launch Clip at login", "Lancer Clip au démarrage"))
                    if sys.loginNeedsApproval { Text(tr("Allow it in System Settings › General › Login Items", "À autoriser dans Réglages Système › Général › Ouverture")) }
                }
                Picker(tr("Clicking an item", "Clic sur un élément"), selection: $s.pasteOnClick) {
                    Text(tr("Pastes it directly", "Le coller directement")).tag(true)
                    Text(tr("Only copies it", "Le copier seulement")).tag(false)
                }
            } header: { Text(tr("General", "Général")) }

            Section {
                LabeledContent(tr("Open Clip", "Ouvrir Clip")) {
                    HotKeyRecorder(spec: $s.panelHotKey, failed: s.hotKeyErrors.contains("panel"))
                }
            } header: { Text(tr("Shortcuts", "Raccourcis")) }

            Section {
                Picker(tr("Keep", "Garder"), selection: $s.maxItems) {
                    ForEach([100, 300, 500, 1000], id: \.self) { Text(tr("\($0) items", "\($0) éléments")).tag($0) }
                }
                Picker(tr("For", "Pendant"), selection: $s.retentionDays) {
                    Text(tr("7 days", "7 jours")).tag(7); Text(tr("30 days", "30 jours")).tag(30); Text(tr("90 days", "90 jours")).tag(90); Text(tr("1 year", "1 an")).tag(365)
                }
                Toggle(isOn: $s.ocrEnabled) {
                    Text(tr("Read text in images", "Lire le texte des images"))
                    Text(tr("Find an image by searching for a word it contains (100% local)", "Pour retrouver une image en cherchant un mot qu'elle contient (100 % local)"))
                }
                LabeledContent(tr("History", "Historique")) {
                    Button(tr("Clear…", "Effacer…")) { confirmClear = true }
                }
            } header: { Text(tr("History", "Historique")) } footer: {
                Text(tr("Pinned items and snippets are never deleted automatically.", "Les éléments épinglés et les snippets ne sont jamais supprimés automatiquement."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { sys.start() }
        .onDisappear { sys.stop() }
        .confirmationDialog(tr("Clear all history?", "Effacer tout l'historique ?"), isPresented: $confirmClear) {
            Button(tr("Clear", "Effacer"), role: .destructive) { store.clearAll() }
        } message: { Text(tr("Pinned items and snippets are kept.", "Les éléments épinglés et les snippets sont conservés.")) }
    }
}

struct SnippetsSettings: View {
    @ObservedObject var store: ClipStore
    @State private var selection: UUID?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(store.snippets) { s in
                        Text(s.title.isEmpty ? tr("Untitled", "Sans titre") : s.title).lineLimit(1).tag(s.id)
                    }
                }
                .listStyle(.sidebar)
                .onAppear { if selection == nil { selection = store.snippets.first?.id } }
                Divider()
                HStack(spacing: 0) {
                    Button { add() } label: { Image(systemName: "plus").frame(width: 24, height: 22) }
                    Button { remove() } label: { Image(systemName: "minus").frame(width: 24, height: 22) }
                        .disabled(selection == nil)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(4)
            }
            .frame(width: 180)
            Divider()
            if let i = store.snippets.firstIndex(where: { $0.id == selection }) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(tr("Title", "Titre"), text: $store.snippets[i].title)
                        .textFieldStyle(.roundedBorder)
                    TextEditor(text: $store.snippets[i].content)
                        .font(.system(size: 13))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.1)))
                    Text(tr("In Clip: use the “Snippets” filter, or type a word from the title in the search.", "Dans Clip : filtre « Snippets », ou tape un mot du titre dans la recherche."))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .padding(14)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "text.badge.star").font(.system(size: 30, weight: .light)).foregroundStyle(.tertiary)
                    Text(tr("Reusable text: signature, address, prompts, canned replies…", "Textes réutilisables : signature, adresse, prompts, réponses types…"))
                        .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button(tr("New snippet", "Nouveau snippet")) { add() }
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func add() {
        let s = Snippet(title: tr("New snippet", "Nouveau snippet"), content: "")
        store.snippets.insert(s, at: 0)
        selection = s.id
    }

    private func remove() {
        guard let sel = selection else { return }
        store.snippets.removeAll { $0.id == sel }
        selection = store.snippets.first?.id
    }
}

struct PrivacySettings: View {
    @ObservedObject var s = ClipSettings.shared
    @StateObject private var sys = SystemStatus()
    @State private var selectedApp: String?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if sys.trusted {
                        Label(tr("Allowed", "Autorisée"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button(tr("Allow…", "Autoriser…")) { Accessibility.request() }
                    }
                } label: {
                    Text(tr("Accessibility", "Accessibilité"))
                    Text(tr("To paste directly into the app you’re using", "Pour coller directement dans l'app où tu es"))
                }
            } header: { Text(tr("Permissions", "Autorisations")) }

            Section {
                List(selection: $selectedApp) {
                    ForEach(s.excludedApps, id: \.self) { id in
                        HStack(spacing: 8) {
                            if let icon = AppIcons.icon(id) { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                            else { Image(systemName: "app.dashed").frame(width: 18, height: 18) }
                            Text(appName(id))
                            Spacer()
                            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) == nil {
                                Text(tr("not installed", "non installée")).font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                        }
                        .tag(id)
                    }
                }
                .frame(height: 150)
                HStack {
                    Button(tr("Add App…", "Ajouter une app…")) { addApp() }
                    Button(tr("Remove", "Retirer")) { if let a = selectedApp { s.excludedApps.removeAll { $0 == a } } }
                        .disabled(selectedApp == nil)
                }
            } header: { Text(tr("Ignored Apps", "Apps ignorées")) } footer: {
                Text(tr("Nothing you copy in these apps is saved. Passwords marked as confidential (1Password, Bitwarden, Keychain…) are ignored everywhere.", "Rien de ce que tu copies dans ces apps n'est enregistré. Les mots de passe marqués comme confidentiels (1Password, Bitwarden, Trousseau…) sont ignorés partout."))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { sys.start() }
        .onDisappear { sys.stop() }
    }

    static let knownNames: [String: String] = [
        "com.1password.1password": "1Password", "com.agilebits.onepassword7": "1Password 7",
        "com.bitwarden.desktop": "Bitwarden", "com.dashlane.dashlanephonefinal": "Dashlane",
        "com.lastpass.LastPass": "LastPass", "com.apple.keychainaccess": tr("Keychain Access", "Trousseau d'accès"),
        "com.apple.Passwords": tr("Passwords", "Mots de passe"), "org.keepassxc.keepassxc": "KeePassXC",
        "com.nordpass.macos.NordPass": "NordPass",
    ]

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return Self.knownNames[id] ?? id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !s.excludedApps.contains(id) { s.excludedApps.append(id) }
        }
    }
}

/// Shortcut recorder: click, then type the key combination (Escape to cancel).
struct HotKeyRecorder: View {
    @Binding var spec: HotKeySpec
    var failed: Bool
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(action: { recording ? stop() : start() }) {
            HStack(spacing: 6) {
                if recording {
                    Circle().fill(.red).frame(width: 6, height: 6)
                    Text(tr("Type the shortcut…", "Tape le raccourci…"))
                } else {
                    Text(spec.display).font(.system(size: 13, weight: .medium, design: .rounded))
                    if failed {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .help(tr("Shortcut already used by another app", "Raccourci déjà utilisé par une autre app"))
                    }
                }
            }
            .frame(minWidth: 130)
        }
        .buttonStyle(.bordered)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == UInt16(kVK_Escape) { stop(); return nil }
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !mods.intersection([.command, .option, .control]).isEmpty else { NSSound.beep(); return nil }
            let key = (e.charactersIgnoringModifiers ?? "").uppercased()
            spec = HotKeySpec(keyCode: UInt32(e.keyCode), modifiers: HotKeySpec.carbonFlags(mods),
                              key: key.isEmpty ? "#\(e.keyCode)" : key)
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            ClipSettings.shared.onHotKeysChanged?()
        }
    }
}
