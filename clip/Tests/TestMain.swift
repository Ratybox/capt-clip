// Unit tests: ./test.sh
import Cocoa

var failures = 0
var passed = 0
func check(_ cond: Bool, _ name: String, line: Int = #line) {
    if cond { passed += 1 } else { failures += 1; print("❌ \(name) (line \(line))") }
}

@main
struct TestRunner {
    static func main() {
        // ---------- Classification
        check(Classifier.classify("https://github.com/anthropics") == .link, "https link")
        check(Classifier.classify("www.example.com") == .link, "www link")
        check(Classifier.classify("mailto:a@b.fr") == .link, "mailto")
        check(Classifier.classify("hello https://x.com") == .text, "sentence with link = text")
        check(Classifier.classify("#ff8800") == .color, "hex 6")
        check(Classifier.classify("#F80") == .color, "hex 3")
        check(Classifier.classify("#ff880080") == .color, "hex 8")
        check(Classifier.classify("rgb(255, 136, 0)") == .color, "rgb()")
        check(Classifier.classify("#hashtag") == .text, "hashtag is not a color")
        check(Classifier.classify("123456") == .text, "number is not a color")
        check(Classifier.classify("{\"a\": 1, \"b\": [1,2]}") == .code, "JSON = code")
        check(Classifier.classify("func hello() {\n    print(\"hi\")\n}") == .code, "swift = code")
        check(Classifier.classify("const x = 1;\nconsole.log(x);") == .code, "js = code")
        check(Classifier.classify("def f(x):\n    return x * 2") == .code, "python = code")
        check(Classifier.classify("Salut, on se voit demain à 14h pour le point projet ?") == .text, "sentence = text")
        check(Classifier.classify("Bonjour,\n\nMerci pour votre retour.\nCordialement") == .text, "email = text")
        let c = Classifier.parseColor("#ff8800")!
        check(abs(c.redComponent - 1) < 0.01 && abs(c.greenComponent - 0.533) < 0.01 && c.blueComponent < 0.01, "color values")

        // ---------- Transforms
        check(Transform.uppercase.apply("abc é") == "ABC É", "uppercase")
        check(Transform.lowercase.apply("ABC") == "abc", "lowercase")
        check(Transform.uppercase.apply("ABC") == nil, "no-op transform = nil")
        check(Transform.cleanSpaces.apply("  a   b  \n\n\n  c  \n\n") == "a b\n\nc", "clean up spaces")
        check(Transform.formatJSON.apply("{\"b\":1,\"a\":[1,2]}") == "{\n  \"a\" : [\n    1,\n    2\n  ],\n  \"b\" : 1\n}", "format JSON")
        check(Transform.minifyJSON.apply("{\n \"a\" : 1\n}") == "{\"a\":1}", "minify JSON")
        check(Transform.formatJSON.apply("not json") == nil, "invalid JSON = nil")
        check(Transform.cleanURL.apply("https://x.com/p?utm_source=fb&id=3&fbclid=abc") == "https://x.com/p?id=3", "clean link")
        check(Transform.cleanURL.apply("see https://x.com/?utm_medium=a and https://y.fr/a?gclid=1 !")
              == "see https://x.com/ and https://y.fr/a !", "clean several links")
        check(Transform.cleanURL.apply("https://x.com/p?id=3") == nil, "clean link unchanged")

        // ---------- Search
        check(Search.score("proj", in: "Étude Projet") > 0, "substring")
        check(Search.score("etude", in: "Étude Projet") > 0, "accent-insensitive")
        check(Search.score("projet etude", in: "Étude Projet") > 0, "several words, any order")
        check(Search.score("gthb", in: "github.com") > 0, "subsequence")
        check(Search.score("xyz", in: "github.com") == 0, "no match")
        check(Search.score("git", in: "github") > Search.score("hub", in: "github"), "word start ranked higher")

        // ---------- Storage
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("clip-tests-\(UUID().uuidString)")
        let store = ClipStore(dir: tmp)
        store.autosave = false
        func textItem(_ s: String, _ date: Date = Date()) -> ClipItem {
            var it = ClipItem(kind: Classifier.classify(s), date: date, hash: ClipStore.hash(text: s)); it.text = s; return it
        }
        let a = store.add(textItem("alpha"))
        store.add(textItem("beta"))
        check(store.items.map { $0.text } == ["beta", "alpha"], "most recent first")
        let again = store.add(textItem("alpha"))
        check(store.items.count == 2 && store.items.first?.text == "alpha" && again.id == a.id, "duplicate moved up, not duplicated")
        store.togglePin(a.id)
        check(store.item(a.id)?.pinned == true, "pin")
        store.clearAll()
        check(store.items.count == 1 && store.items[0].id == a.id, "clear keeps pinned items")
        // image + rich text
        let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            .representation(using: .png, properties: [:])!
        let img = store.add(ClipItem(kind: .image, hash: ClipStore.hash(png)), image: png)
        check(store.imageURL(img).map { FileManager.default.fileExists(atPath: $0.path) } == true, "image written to disk")
        let rich = store.add(textItem("bold"), rtf: Data("{\\rtf1 bold}".utf8), html: Data("<b>bold</b>".utf8))
        check(store.rtf(rich) != nil && store.html(rich) != nil, "RTF/HTML kept")
        store.delete(img.id)
        check(store.imageURL(img).map { FileManager.default.fileExists(atPath: $0.path) } == false, "delete removes the image file")
        // limits
        for i in 0..<10 { store.add(textItem("n\(i)")) }
        store.prune(maxItems: 5, retentionDays: 30)
        check(store.items.filter { !$0.pinned }.count == 5 && store.item(a.id) != nil, "count limit, pinned item kept")
        store.add(textItem("old", Date().addingTimeInterval(-40 * 86400)))
        store.prune(maxItems: 300, retentionDays: 30)
        check(!store.items.contains { $0.text == "old" }, "age limit")
        // persistence
        store.snippets = [Snippet(title: "Signature", content: "Alex")]
        store.saveNow()
        let reloaded = ClipStore(dir: tmp)
        check(reloaded.items.map(\.id) == store.items.map(\.id), "history reloaded identically")
        check(reloaded.item(a.id)?.pinned == true, "pinned reloaded")
        check(reloaded.snippets.first?.content == "Alex", "snippets reloaded")
        try? FileManager.default.removeItem(at: tmp)

        // ---------- Pasteboard read / write (private pasteboard, yours is not touched)
        let pb = NSPasteboard(name: NSPasteboard.Name("clip-tests-\(UUID().uuidString)"))
        pb.clearContents(); pb.setString("hello", forType: .string)
        check(PasteboardReader.read(pb, sourceBundleID: "x", sourceName: "X")?.item.kind == .text, "read text")
        pb.clearContents(); pb.setString("secret", forType: .string)
        pb.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        check(PasteboardReader.read(pb, sourceBundleID: nil, sourceName: nil) == nil, "password ignored")
        pb.clearContents(); pb.setString("from mac", forType: .string)
        pb.setString("", forType: NSPasteboard.PasteboardType("com.apple.is-remote-clipboard"))
        let remote = PasteboardReader.read(pb, sourceBundleID: nil, sourceName: "Ghostty")?.item
        check(remote?.isRemote == true && remote?.sourceName == "iPhone / iPad", "Universal Clipboard detected")
        pb.clearContents(); pb.setData(png, forType: .png)
        let r = PasteboardReader.read(pb, sourceBundleID: nil, sourceName: nil)
        check(r?.item.kind == .image && r?.image != nil && r?.item.imageWidth == 4, "read image")
        pb.clearContents(); pb.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL])
        check(PasteboardReader.read(pb, sourceBundleID: nil, sourceName: nil)?.item.fileURLs == ["/etc/hosts"], "read file")
        // Capt screenshot: PNG + file in the Captures folder => image
        let capPath = PasteboardReader.captDir + "/2026-01-01_00-00-00_test.png"
        pb.clearContents()
        let capItem = NSPasteboardItem(); capItem.setData(png, forType: .png); capItem.setString(URL(fileURLWithPath: capPath).absoluteString, forType: .fileURL)
        pb.writeObjects([capItem])
        let cap = PasteboardReader.read(pb, sourceBundleID: nil, sourceName: "Comet")?.item
        check(cap?.kind == .image && cap?.isCapture == true && cap?.sourceName == "Capt", "Capt screenshot recognized")
        // a screenshot identical to an already-copied image becomes a "capture"
        let store5 = ClipStore(dir: FileManager.default.temporaryDirectory.appendingPathComponent("clip-tests5-\(UUID().uuidString)"))
        store5.autosave = false
        store5.add(ClipItem(kind: .image, hash: ClipStore.hash(png)), image: png)
        if let cap { let merged = store5.add(cap, image: png); check(merged.isCapture && store5.items.count == 1, "merge keeps capture status") }
        try? FileManager.default.removeItem(at: store5.dir)
        // plain vs rich text writing
        let store2 = ClipStore(dir: FileManager.default.temporaryDirectory.appendingPathComponent("clip-tests2-\(UUID().uuidString)"))
        store2.autosave = false
        let richItem = store2.add(textItem("rich"), rtf: Data("{\\rtf1 rich}".utf8))
        PasteboardWriter.write(richItem, store: store2, plain: false, to: pb)
        check(pb.data(forType: .rtf) != nil && pb.string(forType: .string) == "rich", "rich write")
        PasteboardWriter.write(richItem, store: store2, plain: true, to: pb)
        check(pb.data(forType: .rtf) == nil && pb.string(forType: .string) == "rich", "plain text write")
        let fileItem = store2.add(ClipItem(kind: .file, fileURLs: ["/etc/hosts"], hash: ClipStore.hash(files: ["/etc/hosts"])))
        PasteboardWriter.write(fileItem, store: store2, to: pb)
        check((pb.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.path == "/etc/hosts", "file write")
        try? FileManager.default.removeItem(at: store2.dir)

        // ---------- Monitoring: ignores its own writes
        let store3 = ClipStore(dir: FileManager.default.temporaryDirectory.appendingPathComponent("clip-tests3-\(UUID().uuidString)"))
        store3.autosave = false
        let w = ClipboardWatcher(store: store3, pasteboard: pb)
        pb.clearContents(); pb.setString("external copy", forType: .string)
        w.tick()
        check(store3.items.first?.text == "external copy", "copy detected")
        w.markOwn(PasteboardWriter.writeText("written by Clip", to: pb))
        w.tick()
        check(store3.items.count == 1, "Clip's own write not recorded again")
        try? FileManager.default.removeItem(at: store3.dir)

        // ---------- Panel: filters, search, ordering
        let store4 = ClipStore(dir: FileManager.default.temporaryDirectory.appendingPathComponent("clip-tests4-\(UUID().uuidString)"))
        store4.autosave = false
        store4.add(textItem("https://example.com"))
        let pinned = store4.add(textItem("pinned address"))
        store4.add(textItem("#00ff00"))
        store4.togglePin(pinned.id)
        store4.snippets = [Snippet(title: "Signature mail", content: "Alex Martin")]
        let model = PanelModel(store: store4)
        if case .clip(let first) = model.rows.first { check(first.pinned, "pinned first") } else { check(false, "pinned first") }
        model.filter = .links
        check(model.rows.count == 1, "links filter")
        model.filter = .snippets
        check(model.rows.count == 1, "snippets filter")
        model.filter = .all
        model.query = "signature"
        check(model.rows.count == 1, "search finds the snippet")
        model.query = ""
        model.move(5)
        check(model.selection == model.rows.count - 1, "selection clamped at bottom")
        model.move(-10)
        check(model.selection == 0, "selection clamped at top")
        model.cycleFilter(-1)
        check(model.filter == .snippets, "Shift-Tab wraps around")
        try? FileManager.default.removeItem(at: store4.dir)

        // ---------- Localization
        check(SettingsTab(rawValue: "privacy") == .privacy && SettingsTab.general.rawValue == "general", "stable settings tab ids")
        check(ClipFilter.allCases.allSatisfy { !$0.title.isEmpty } && Transform.allCases.allSatisfy { !$0.title.isEmpty }, "titles not empty")
        check(tr("en", "fr") == (Lang.isFrench ? "fr" : "en"), "tr follows Lang.isFrench")

        print(failures == 0 ? "✅ \(passed) tests passed" : "❌ \(failures) failure(s), \(passed) passed")
        exit(failures == 0 ? 0 : 1)
    }
}
