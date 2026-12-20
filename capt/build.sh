#!/bin/zsh
# Builds Capt.app, installs it in ~/Applications and (re)launches it.
set -e
cd "$(dirname "$0")"
APP=build/Capt.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13" Sources/*.swift \
  -framework Cocoa -framework Carbon -framework SwiftUI -framework ServiceManagement -o "$APP/Contents/MacOS/Capt"
# Stable signature (permissions survive rebuilds) if ../setup-signing.sh was run, ad-hoc otherwise
KC="$HOME/Library/Keychains/capt-signing.keychain-db"
if [[ -f "$KC" && -f "$HOME/.config/capt/keychain-pass" ]]; then
  security unlock-keychain -p "$(cat "$HOME/.config/capt/keychain-pass")" "$KC"
  codesign --force --keychain "$KC" --sign "Capt Local Signing" --identifier local.capt "$APP"
else
  echo "⚠️  Ad-hoc signature: run ../setup-signing.sh to keep permissions across rebuilds"
  codesign --force --sign - "$APP"
fi
pkill -x Capt 2>/dev/null || true
for i in {1..30}; do pgrep -x Capt >/dev/null || break; sleep 0.1; done   # wait for the old instance to quit
rm -rf ~/Applications/Capt.app
mkdir -p ~/Applications && cp -R "$APP" ~/Applications/
if [[ "$1" != "--no-open" ]]; then
  open ~/Applications/Capt.app 2>/dev/null || { sleep 1; open ~/Applications/Capt.app; }
fi
echo "Capt installed and launched."
