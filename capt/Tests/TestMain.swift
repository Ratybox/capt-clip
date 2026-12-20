// Unit tests: ./test.sh
import Cocoa
import Carbon.HIToolbox

var failures = 0
var passed = 0
func check(_ cond: Bool, _ name: String, file: String = #file, line: Int = #line) {
    if cond { passed += 1 } else { failures += 1; print("❌ \(name) (line \(line))") }
}

@main
struct TestRunner {
    static func main() {
        // slug
        check(slug("Google Chrome") == "google-chrome", "slug space")
        check(slug("Aperçu") == "apercu", "slug accents")
        check(slug("") == "screen", "slug empty")
        check(slug("   ***  ") == "screen", "slug symbols")
        check(slug("Visual Studio Code — Insiders") == "visual-studio-code-insiders", "slug em dash")
        check(slug(String(repeating: "a", count: 80)).count == 40, "slug truncated to 40")
        check(!slug("abc def ghi jkl mno pqr stu vwx yz0 123 456").hasSuffix("-"), "slug without trailing dash")

        // naming + collisions
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("capt-tests-\(UUID().uuidString)")
        let date = captureDateFormatter.date(from: "2026-12-08_14-32-05")!
        let u1 = nextCaptureURL(appName: "Safari", in: tmp, date: date)
        check(u1.lastPathComponent == "2026-12-08_14-32-05_safari.png", "base name: \(u1.lastPathComponent)")
        check(FileManager.default.fileExists(atPath: tmp.path), "folder created automatically")
        FileManager.default.createFile(atPath: u1.path, contents: Data())
        let u2 = nextCaptureURL(appName: "Safari", in: tmp, date: date)
        check(u2.lastPathComponent == "2026-12-08_14-32-05_safari-2.png", "collision -2: \(u2.lastPathComponent)")
        FileManager.default.createFile(atPath: u2.path, contents: Data())
        check(nextCaptureURL(appName: "Safari", in: tmp, date: date).lastPathComponent.hasSuffix("safari-3.png"), "collision -3")
        try? FileManager.default.removeItem(at: tmp)

        // app label from the file name
        check(appLabel(for: URL(fileURLWithPath: "/x/2026-12-08_14-32-05_google-chrome.png")) == "Google Chrome", "appLabel")
        check(appLabel(for: URL(fileURLWithPath: "/x/2026-12-08_14-32-05_safari-2.png")) == "Safari", "appLabel collision")
        check(appLabel(for: URL(fileURLWithPath: "/x/photo.png")) == "photo", "appLabel free-form name")

        // hotkeys
        check(HotKeySpec.defaultCapture.display == "⇧⌘6", "display ⇧⌘6: \(HotKeySpec.defaultCapture.display)")
        check(HotKeySpec.defaultClaude.display == "⇧⌘7", "display ⇧⌘7")
        check(HotKeySpec.defaultFullScreen.display == "⇧⌘8", "display ⇧⌘8")
        let defaults = [HotKeySpec.defaultCapture, .defaultClaude, .defaultFullScreen].map { "\($0.keyCode)-\($0.modifiers)" }
        check(Set(defaults).count == 3, "default hotkeys are distinct")
        check(HotKeySpec.carbonFlags([.command, .shift]) == UInt32(cmdKey | shiftKey), "carbon flags")
        let spec = HotKeySpec(keyCode: 12, modifiers: UInt32(controlKey | optionKey), key: "A")
        check(spec.display == "⌃⌥A", "display ⌃⌥A")
        let data = try! JSONEncoder().encode(spec)
        check((try? JSONDecoder().decode(HotKeySpec.self, from: data)) == spec, "codable roundtrip")

        // path pasted into the terminal
        check(ClaudeBridge.terminalText(for: URL(fileURLWithPath: "/Users/a/Desktop/Captures/x.png")) == "/Users/a/Desktop/Captures/x.png ", "terminal text")
        check(ClaudeBridge.terminalText(for: URL(fileURLWithPath: "/Users/a/My Caps/x.png")) == "/Users/a/My\\ Caps/x.png ", "terminal text escaped")
        check(ClaudeBridge.terminalText(for: URL(fileURLWithPath: "/tmp/a$(rm -rf ~);b`x`.png")) == "/tmp/a\\$\\(rm\\ -rf\\ \\~\\)\\;b\\`x\\`.png ", "terminal text: shell injection escaped")
        check(ClaudeBridge.terminalText(for: URL(fileURLWithPath: "/tmp/a\nls.png")) == nil, "terminal text: newline refused")
        check(ClaudeBridge.terminalText(for: URL(fileURLWithPath: "/tmp/Aperçu é.png")) == "/tmp/Aperçu\\ é.png ", "terminal text: accents kept")

        // clipboard: image + file
        let png = FileManager.default.temporaryDirectory.appendingPathComponent("capt-clip-\(UUID().uuidString).png")
        let img = NSImage(size: NSSize(width: 10, height: 10)); img.lockFocus(); NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 10, height: 10).fill(); img.unlockFocus()
        let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
        try! rep.representation(using: .png, properties: [:])!.write(to: png)
        let pb = NSPasteboard.general
        let saved = pb.pasteboardItems?.compactMap { item -> NSPasteboardItem? in
            let n = NSPasteboardItem(); for t in item.types { if let d = item.data(forType: t) { n.setData(d, forType: t) } }; return n } ?? []
        copyImageToClipboard(png)
        check(pb.data(forType: .png) != nil, "clipboard contains the PNG")
        check(pb.string(forType: .fileURL) == png.absoluteString, "clipboard contains the file URL")
        copyTextToClipboard("hello")
        check(pb.string(forType: .string) == "hello", "clipboard text")
        // thumbnail
        check(makeThumbnail(png, maxPixel: 5) != nil, "thumbnail generated")
        pb.clearContents(); if !saved.isEmpty { pb.writeObjects(saved) }   // restore your clipboard
        try? FileManager.default.removeItem(at: png)

        print(failures == 0 ? "✅ all \(passed) tests passed" : "❌ \(failures) failure(s), \(passed) passed")
        exit(failures == 0 ? 0 : 1)
    }
}
