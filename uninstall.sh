#!/bin/zsh
# Uninstalls Capt and Clip. Your screenshots (~/Desktop/Captures) are never deleted.
#   ./uninstall.sh          → removes the apps, their settings and their permissions
#   ./uninstall.sh --all    → also deletes Clip's history and the local signing certificate
for app in Capt Clip; do
  id="local.${app:l}"
  pkill -x "$app" 2>/dev/null
  rm -rf "$HOME/Applications/$app.app"
  defaults delete "$id" 2>/dev/null
  tccutil reset All "$id" >/dev/null 2>&1
  echo "✓ $app removed"
done
if [[ "$1" == "--all" ]]; then
  rm -rf "$HOME/Library/Application Support/Clip" "$HOME/Library/Caches/local.capt" "$HOME/Library/Caches/local.clip"
  security delete-keychain "$HOME/Library/Keychains/capt-signing.keychain-db" 2>/dev/null
  rm -rf "$HOME/.config/capt"
  echo "✓ Clip history and local certificate deleted"
fi
echo "If an app still shows up in System Settings › General › Login Items, remove it there."
