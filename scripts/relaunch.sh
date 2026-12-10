#!/bin/bash
# Quits the user's running Ray (a normal macOS quit, whichever copy is running), installs build/Ray.app as
# /Applications/Ray.app (the owner's one copy, the one in the Dock) and opens it in front, on the default data dir.
# A /Applications/Stingray.app (0.15's name) is updated in place instead and renames itself to Ray.app when it opens
# (Host/BundleRename.swift), as friends' copies do: the rename repoints the Dock's item, a new copy beside it would add one.
# The owner asked for this (2026-10-29): two copies sharing one profile made the Dock icon hand off and quit.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
bundle_id=${RAY_BUNDLE_ID:-dev.shanus.ray}
built="$root/build/Ray.app"
installed=${RAY_INSTALL_PATH:-/Applications/Ray.app}
old="$(dirname "$installed")/Stingray.app"
[ -x "$built/Contents/MacOS/Ray" ] || { echo "error: no $built; run scripts/build-app.sh first" >&2; exit 1; }
codesign --verify --deep --strict "$built" || { echo "error: $built's signature is broken" >&2; exit 1; }
ours() { [ -d "$1" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null)" = "$bundle_id" ]; }
# Spatie's Ray debugger is also Ray.app: never replace another app.
[ ! -e "$installed" ] || ours "$installed" || { echo "error: $installed is another app; move it and run this again" >&2; exit 1; }

# Any Ray with this bundle id: the installed copy, or an older build/Ray.app still running from the repo. Matched on
# the executable, not the command line: another session's swiftc ends its arguments with `-o …/Ray.app/Contents/MacOS/Ray`.
# No `grep -q`: it exits at the first match, ps then dies of SIGPIPE and pipefail reports "not running".
running() { ps -axo comm= | grep -E "/(Ray|Stingray).app/Contents/MacOS/Ray$" >/dev/null; }
if running; then
  osascript -e "tell application id \"$bundle_id\" to quit" >/dev/null 2>&1 || true
  for _ in $(seq 1 40); do
    running || break
    sleep 0.25
  done
  if running; then
    echo "error: Ray didn't quit within 10 s; quit it and run this again" >&2
    exit 1
  fi
fi

target=$installed
if ours "$old"; then
  if [ -e "$installed" ]; then
    # Both: the old one is a stale second copy.
    mv "$old" "$HOME/.Trash/Stingray $(date +%Y%m%d-%H%M%S).app"
    echo "moved $old to the Trash (the app is $installed)"
  else
    target=$old
  fi
fi

# Copy next to the installed app, then swap, so a failed copy never leaves a half-written Ray in /Applications.
staging="$target.installing"
rm -rf "$staging"
ditto "$built" "$staging"
rm -rf "$target"
mv "$staging" "$target"
open "$target"
if [ "$target" = "$old" ]; then
  for _ in $(seq 1 60); do
    [ -d "$installed" ] && [ ! -e "$old" ] && break
    sleep 0.25
  done
  [ -d "$installed" ] && [ ! -e "$old" ] || { echo "error: $old didn't rename itself to $installed within 15 s" >&2; exit 1; }
  echo "installed $built over $old, which renamed itself to $installed, and opened it"
else
  echo "installed $built as $installed and opened it"
fi
