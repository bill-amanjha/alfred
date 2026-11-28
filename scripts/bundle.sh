#!/bin/bash
# Builds the Swift package and wraps the binary in build/Alfred.app.
# Usage: scripts/bundle.sh [debug|release]   (default: release)
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
swift build -c "$CONFIG" --product Alfred
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Alfred"

APP="build/Alfred.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Alfred"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/avatar.png Resources/skull.svg Resources/menubar.svg Resources/add-button.svg \
   Resources/expanded-background.jpg Resources/AppIcon.icns "$APP/Contents/Resources/"

# Your own quotes, if you've made Resources/quotes.json (git-ignored; see README).
if [ -f Resources/quotes.json ]; then
  cp Resources/quotes.json "$APP/Contents/Resources/"
else
  echo "No Resources/quotes.json, so the quote card will be hidden (see README → Add your own quotes)."
fi

# Ad-hoc signature so macOS will launch it locally. Not for distribution.
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
