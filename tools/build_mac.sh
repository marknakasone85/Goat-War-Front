#!/bin/zsh
# Build the double-clickable macOS app (universal: Apple Silicon + Intel, ad-hoc signed)
# and a zip of it for GitHub Releases / AirDrop.
#
#   tools/build_mac.sh
#
# Needs Godot 4.7.2 (brew install --cask godot) and its export templates in
# ~/Library/Application Support/Godot/export_templates/4.7.2.stable/ (at least macos.zip and version.txt).
# Output: builds/Jacobs War Front.app and builds/WarFront-mac.zip
# BUILD_DIR=builds/next tools/build_mac.sh builds somewhere else (an app that is running must not be replaced:
# the game reads its files from the app while it plays).
set -euo pipefail

PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${BUILD_DIR:-$PROJECT/builds}"
[[ "$OUT" = /* ]] || OUT="$PROJECT/$OUT"
APP_NAME="Jacobs War Front"
APP="$OUT/$APP_NAME.app"
ZIP="$OUT/WarFront-mac.zip"

GODOT="$(command -v godot || true)"
if [[ -z "$GODOT" && -x "/Applications/Godot.app/Contents/MacOS/Godot" ]]; then
  GODOT="/Applications/Godot.app/Contents/MacOS/Godot"
fi
if [[ -z "$GODOT" ]]; then
  echo "Godot not found. Install it with: brew install --cask godot" >&2
  exit 1
fi

TEMPLATES="$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable"
if [[ ! -f "$TEMPLATES/macos.zip" ]]; then
  echo "Missing macOS export template: $TEMPLATES/macos.zip" >&2
  echo "Get Godot_v4.7.2-stable_export_templates.tpz from https://github.com/godotengine/godot/releases/tag/4.7.2-stable" >&2
  echo "and unzip templates/macos.zip + templates/version.txt into that folder." >&2
  exit 1
fi

echo "Using $("$GODOT" --version) at $GODOT"

mkdir -p "$PROJECT/builds" "$OUT"
# Keep Godot from scanning previous builds as project files.
touch "$PROJECT/builds/.gdignore" "$OUT/.gdignore"
rm -rf "$APP" "$ZIP"

echo "==> Importing assets"
"$GODOT" --headless --path "$PROJECT" --import

echo "==> Exporting $APP_NAME.app"
"$GODOT" --headless --path "$PROJECT" --export-release "macOS" "$APP"

# the program inside is named after the project ("Jacob's War Front")
BIN="$(ls -1 "$APP/Contents/MacOS/" 2>/dev/null | head -1)"
if [[ -z "$BIN" || ! -x "$APP/Contents/MacOS/$BIN" ]]; then
  echo "Export failed: nothing in $APP/Contents/MacOS" >&2
  exit 1
fi

echo "==> Zipping"
ditto -c -k --keepParent "$APP" "$ZIP"

echo
echo "App: $APP ($(du -sh "$APP" | cut -f1))"
echo "Zip: $ZIP ($(du -h "$ZIP" | cut -f1))"
lipo -info "$APP/Contents/MacOS/$BIN"
codesign -dv "$APP" 2>&1 | grep -E '^(Identifier|Format|Signature)='
