// Settings window (SwiftUI, System Settings style).
import SwiftUI
import Cocoa
import Carbon.HIToolbox

final class LoginItemModel: ObservableObject {
    @Published var enabled = LoginItem.isEnabled
    @Published var needsApproval = LoginItem.needsApproval
    func refresh() { enabled = LoginItem.isEnabled; needsApproval = LoginItem.needsApproval }
    func set(_ on: Bool) { LoginItem.set(on); refresh() }
}

final class AccessModel: ObservableObject {
    @Published var trusted = ClaudeBridge.isTrusted
    private var timer: Timer?
    func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.trusted = ClaudeBridge.isTrusted
        }
    }
    func stopPolling() { timer?.invalidate() }
}

struct SettingsView: View {
    @ObservedObject var s = AppSettings.shared
    @StateObject private var login = LoginItemModel()
    @StateObject private var access = AccessModel()

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { login.enabled }, set: { login.set($0) })) {
                    Text(tr("Launch Capt at login", "Lancer Capt au démarrage"))
                    if login.needsApproval {
                        Text(tr("Needs approval in System Settings › General › Login Items", "À autoriser dans Réglages Système › Général › Ouverture"))
                    }
                }
                Toggle(tr("Camera shutter sound", "Son de l'appareil photo"), isOn: $s.playSound)
            } header: { Text(tr("General", "Général")) }

            Section {
                LabeledContent(tr("Capture Area", "Capturer une zone")) {
                    HotKeyRecorder(spec: $s.captureHotKey, failed: s.hotKeyErrors.contains("capture"))
                }
                LabeledContent(tr("Capture Entire Screen", "Capturer l'écran entier")) {
                    HotKeyRecorder(spec: $s.fullScreenHotKey, failed: s.hotKeyErrors.contains("fullscreen"))
                }
                LabeledContent(tr("Capture and Send to Claude", "Capturer et envoyer à Claude")) {
                    HotKeyRecorder(spec: $s.claudeHotKey, failed: s.hotKeyErrors.contains("claude"))
                }
            } header: { Text(tr("Shortcuts", "Raccourcis")) } footer: {
                if s.hasDuplicateHotKeys {
                    Text(tr("Two shortcuts are identical.", "Deux raccourcis sont identiques.")).foregroundStyle(.red)
                }
            }

            Section {
                LabeledContent(tr("Folder", "Dossier")) {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill").foregroundStyle(.blue)
                        Text((s.folderPath as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button(tr("Choose…", "Choisir…"), action: chooseFolder)
                    }
                }
                if s.folderPath != AppSettings.defaultFolder {
                    Button(tr("Restore Default Folder", "Revenir au dossier par défaut")) { s.folderPath = AppSettings.defaultFolder }
                        .buttonStyle(.link)
                }
            } header: { Text(tr("Saving", "Enregistrement")) }

            Section {
                Toggle(tr("Show thumbnail after capture", "Afficher la vignette après une capture"), isOn: $s.showThumbnail)
                LabeledContent(tr("Display duration", "Durée d'affichage")) {
                    HStack(spacing: 10) {
                        Slider(value: $s.thumbnailDuration, in: 3...30, step: 1).frame(width: 170)
                        Text("\(Int(s.thumbnailDuration)) s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
                .disabled(!s.showThumbnail)
            } header: { Text(tr("Thumbnail", "Vignette")) }

            Section {
                LabeledContent {
                    if access.trusted {
                        Label(tr("Allowed", "Autorisée"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button(tr("Allow…", "Autoriser…")) { ClaudeBridge.requestTrust() }
                    }
                } label: {
                    Text(tr("Accessibility", "Accessibilité"))
                    Text(tr("To paste screenshots into Ghostty, Terminal, iTerm, VS Code, Cursor or Claude", "Pour coller la capture dans Ghostty, Terminal, iTerm, VS Code, Cursor ou Claude"))
                }
            } header: { Text(tr("Send to Claude", "Envoi à Claude")) }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { login.refresh(); access.startPolling() }
        .onDisappear { access.stopPolling() }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = tr("Choose", "Choisir")
        panel.directoryURL = AppSettings.shared.captureDir
        if panel.runModal() == .OK, let url = panel.url {
            s.folderPath = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }
}

/// Shortcut recorder: click, then type the combination (Esc to cancel).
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
                    Text(tr("Type shortcut…", "Tape le raccourci…"))
                } else {
                    Text(spec.display).font(.system(size: 13, weight: .medium, design: .rounded))
                    if failed {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .help(tr("Shortcut already in use by another app", "Raccourci déjà utilisé par une autre app"))
                    }
                }
            }
            .frame(minWidth: 130)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.unregisterAll()   // otherwise the current combination would trigger a capture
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
            AppSettings.shared.onHotKeysChanged?()   // re-register the hotkeys
        }
    }
}
