# Clip

Clipboard history for macOS, like Windows+V. A menu-bar app with no dependencies.

The UI is in English, or in French when French is your system's first language (override: `defaults write local.clip language -string en|fr`).

## Usage

| Action | How |
|---|---|
| Open the history | **⌃⌘V** (opens below the text cursor) or click the menu-bar icon |
| Paste an item | click, **↩**, or **⌘1** to **⌘9** |
| Paste without formatting | **⌥↩** or ⌥ + click |
| Copy only | **⌘↩** |
| Navigate / filter | **↑↓**, **Tab** (All, Pinned, Text, Images, Links, Files, Snippets) |
| Search | just type (accent-insensitive, typo-tolerant, includes text in images) |
| Preview | **Space** or **⌘Y** |
| Pin / delete | **⌘P** / **⌘⌫** |
| Save as snippet | **⌘S** |
| More actions | right-click: transform (UPPERCASE, JSON, links without utm…), read the text in an image, Finder… |
| Close | **Esc** |

Ignored automatically: passwords marked as confidential, and apps in the "Ignored Apps" list.
Data: `~/Library/Application Support/Clip/`.

## Install / update

From the repo root: `./install.sh clip` (or `./install.sh` for both Capt and Clip). See the [main README](../README.md).

```sh
./build.sh   # rebuilds, installs into ~/Applications and relaunches
./test.sh    # unit tests
```

Permission requested by macOS: **Accessibility** (to paste into the active app).

## Structure

| File | Role |
|---|---|
| `Sources/AppDelegate.swift` | Menu bar, panel, keyboard, wiring |
| `Sources/Model.swift` | Items, settings, classification, transforms, search, storage |
| `Sources/Clipboard.swift` | Monitoring, reading/writing, pasting, OCR |
| `Sources/PanelModel.swift` / `PanelView.swift` | Panel state and UI |
| `Sources/SettingsView.swift` | Settings (General, Snippets, Privacy) |
| `Sources/Shared.swift` | Language helper, global hotkeys, launch at login, Accessibility, HUD |
