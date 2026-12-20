# Capt

Screenshots for macOS, like ⌘⇧4, only better. A menu bar app, under 1 MB, no dependencies. English by default, French when the system language is French.

## What it does

- **⇧⌘6**: same selection as ⌘⇧4 (Space = window, Esc = cancel).
- PNG saved to `~/Desktop/Captures/` with a readable name: `2026-12-08_14-32-05_safari.png`.
- Copied to the clipboard (image + file).
- Thumbnail at the bottom right: drag and drop, click = Preview, terminal button = send to Claude.
- **⇧⌘8**: capture the entire screen (the one under the mouse).
- **⇧⌘7**: capture, then paste the path straight into the active terminal (Claude Code) or the image into the Claude app.
- **Click the icon**: history of the last 12 screenshots (drag, copy, send to Claude, Finder, Trash). Right-click: menu.
- **Settings**: launch at login, customizable shortcuts, folder, sound, thumbnail duration.

## Install / update

From the repo root: `./install.sh capt` (or `./install.sh` for both Capt and Clip). See the [main README](../README.md).

```sh
./build.sh   # rebuild, install to ~/Applications and relaunch
./test.sh    # unit tests
```

Permissions requested by macOS: **Screen Recording** (capture) and **Accessibility** (paste into the terminal).

## Structure

| File | Role |
|---|---|
| `Sources/main.swift` | Entry point |
| `Sources/AppDelegate.swift` | Menu bar, capture, thumbnails, settings |
| `Sources/Core.swift` | Settings, naming, clipboard, global hotkeys, launch at login, language |
| `Sources/Thumbnail.swift` | Floating thumbnail |
| `Sources/HistoryView.swift` | History popover (SwiftUI) |
| `Sources/SettingsView.swift` | Settings window (SwiftUI) |
| `Sources/ClaudeBridge.swift` | Sending to Claude Code / Claude + confirmation bubble |
