# Capt + Clip

Two tiny native macOS menu-bar apps. No dependencies, no account, no telemetry, everything stays on your Mac.

<p align="center">
  <img src="docs/hero.png" alt="Capt's screenshot history and Clip's clipboard history, side by side" width="860">
</p>

| | **Capt** — screenshots | **Clip** — clipboard history |
|---|---|---|
| Shortcut | **⇧⌘6** area · **⇧⌘8** full screen · **⇧⌘7** capture → Claude Code | **⌃⌘V** |
| What it does | Saves a PNG with a readable name (`2026-12-08_14-32-05_safari.png`) in `~/Desktop/Captures`, copies it, shows a draggable thumbnail. ⇧⌘7 pastes it straight into your terminal (Claude Code, Codex…) or the Claude app. | Windows+V for Mac: your last 300 copies (text, images, links, files), searchable, pinnable, paste with ↩ or ⌘1–9. OCR on images, snippets, plain-text paste. Skips password managers. |
| Size | < 1 MB | ~1.5 MB |

Requirements: macOS 13 Ventura or later, Apple Silicon or Intel.
Language: English, or French if your Mac's first language is French (force it with `defaults write local.capt language -string en`, same for `local.clip`).

## Capt: screenshots that land where you need them

<p align="center">
  <img src="docs/capt.png" alt="Capt: menu-bar history, floating thumbnail with a send-to-Claude-Code button, and the Sent to Ghostty confirmation" width="760">
</p>

- **⇧⌘6** select an area (same as ⌘⇧4: Space for a window, Esc to cancel). **⇧⌘8** full screen.
- The PNG is saved as `2026-12-20_14-32-05_safari.png` in `~/Desktop/Captures` and copied to the clipboard.
- A thumbnail slides in: drag it anywhere, click it to open, or hit the terminal button to send it to Claude Code.
- **⇧⌘7** captures and pastes the file path straight into your terminal (Claude Code, Codex, Ghostty, Terminal, iTerm, VS Code, Cursor), or the image into the Claude app.
- Click the menu-bar icon for your last 12 screenshots.

## Clip: your clipboard history, Windows+V for Mac

<p align="center">
  <img src="docs/clip.png" alt="Clip: searching the clipboard history for github, and previewing a copied screenshot" width="760">
</p>

- **⌃⌘V** opens your last 300 copies right under the text cursor: text, links, images, files, colors, code.
- Type to search (accent- and typo-tolerant, includes text inside images). **↩** or **⌘1–⌘9** pastes, **⌥↩** pastes as plain text.
- Pin what you reuse (**⌘P**), save snippets (**⌘S**), preview with **Space**, copy the text out of any screenshot (on-device OCR).
- Password managers and confidential items are never recorded.

## Install in one prompt (Claude Code / Codex)

Paste this into Claude Code or Codex:

```text
Install Capt and Clip on my Mac from https://github.com/Ratybox/capt-clip :
1. Clone the repo into ~/Developer/capt-clip (create the folder if needed; if it already exists, git pull).
2. Read install.sh, setup-signing.sh and both build.sh files before running anything, and tell me in one line what they do.
3. Run ./install.sh. If it says the Xcode Command Line Tools are missing, tell me to finish that install, wait for me, then run it again.
4. When it succeeds, tell me exactly which permissions to grant in System Settings › Privacy & Security, and the shortcuts to try: ⇧⌘6, ⇧⌘7, ⌃⌘V.
```

## Install by hand

```sh
git clone https://github.com/Ratybox/capt-clip.git ~/Developer/capt-clip
cd ~/Developer/capt-clip
./install.sh          # both apps   (or: ./install.sh capt  /  ./install.sh clip)
```

`install.sh` checks macOS and the Xcode Command Line Tools (it opens their installer if they're missing), creates a local code-signing certificate, runs the unit tests, compiles each app with `swiftc`, installs it in `~/Applications` and launches it. Run it again any time to update.

**Permissions** (macOS asks the first time you use each feature):
- Capt: *Screen Recording* (full-screen capture) and *Accessibility* (paste into the terminal)
- Clip: *Accessibility* (paste into the active app)

### Why a local certificate?

macOS ties permissions to the app's signature. With ad-hoc signing every rebuild looks like a new app and the permissions are lost. `setup-signing.sh` creates a self-signed certificate in a dedicated keychain (`~/Library/Keychains/capt-signing.keychain-db`, random password in `~/.config/capt/`) and adds that keychain to your search list. It never touches your login keychain and it is not used for anything else.

## Uninstall

```sh
./uninstall.sh        # removes the apps, their settings and permissions (your screenshots stay)
./uninstall.sh --all  # also deletes Clip's history and the local certificate
```

## Privacy

- Clip stores its history in `~/Library/Application Support/Clip/` (plain files, on your Mac only). It ignores items marked concealed or transient (password managers) and the apps listed in *Settings › Privacy*.
- OCR uses Apple's on-device Vision framework.
- Neither app makes any network request.

## Development

```
capt/   Sources/*.swift, Tests/, build.sh, test.sh
clip/   Sources/*.swift, Tests/, build.sh, test.sh
install.sh · uninstall.sh · setup-signing.sh
```

`./capt/test.sh` and `./clip/test.sh` run the unit tests; `./capt/build.sh` rebuilds and relaunches a single app. Details for each app are in [capt/README.md](capt/README.md) and [clip/README.md](clip/README.md).

---

## License

[MIT](LICENSE)
