// Capt — ⌘⇧4-style screenshots: filed, named, copied, draggable, sendable to Claude.
import Cocoa

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
