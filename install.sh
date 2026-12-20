#!/bin/zsh
# Builds and installs Capt and/or Clip from source.
#   ./install.sh          → both apps
#   ./install.sh capt     → Capt only (screenshots)
#   ./install.sh clip     → Clip only (clipboard history)
set -e
cd "$(dirname "$0")"
APPS=(${@:-capt clip})
APPS=(${=APPS})

ok()   { print -P "%F{green}✓%f $1"; }
fail() { print -P "%F{red}✗%f $1"; exit 1; }

# 1. Requirements
[[ "$(uname)" == "Darwin" ]] || fail "macOS only."
major=$(sw_vers -productVersion | cut -d. -f1)
(( major >= 13 )) || fail "macOS 13 Ventura or later required (found $(sw_vers -productVersion))."
ok "macOS $(sw_vers -productVersion) ($(uname -m))"
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null 2>&1; then
  xcode-select --install 2>/dev/null || true
  fail "Xcode Command Line Tools are missing: finish the installer that just opened, then run ./install.sh again."
fi
ok "Swift compiler $(swiftc --version 2>&1 | grep -o 'Swift version [0-9.]*' | head -1 | cut -d' ' -f3)"

# 2. Local signing certificate, so macOS keeps the permissions across updates
./setup-signing.sh
ok "Local code signing ready"

# 3. Test, build, install
for a in $APPS; do
  [[ -d "$a" ]] || fail "Unknown app: $a (choose capt or clip)"
  print "\n→ $a"
  ./$a/test.sh
  ./$a/build.sh
  ok "$a installed in ~/Applications and running (look for its icon in the menu bar)"
done

# 4. One-time manual step
print "\nLast step: System Settings › Privacy & Security"
(( ${APPS[(Ie)capt]} )) && print "  • Capt: Screen Recording + Accessibility   (⇧⌘6 area · ⇧⌘8 full screen · ⇧⌘7 send to Claude Code)"
(( ${APPS[(Ie)clip]} )) && print "  • Clip: Accessibility                      (⌃⌘V clipboard history)"
print "macOS asks the first time each feature is used. Both apps start automatically at login."
