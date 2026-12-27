#!/bin/zsh
# Build every download for a GitHub Release, all from this Mac:
#   builds/GoatWarFront-mac.zip      the Mac app (Apple chip + Intel)            via tools/build_mac.sh
#   builds/GoatWarFront-windows.zip  a folder with GoatWarFront.exe (64-bit Windows 10/11 PCs)
#   builds/GoatWarFront-linux.zip    a folder with GoatWarFront.x86_64 (64-bit Linux)
# The Windows and Linux programs have the game packed inside them: one file to double-click.
#
#   tools/build_all.sh
#   BUILD_DIR=builds/next tools/build_all.sh     (somewhere else: never replace the app while the game is running)
#
# Needs Godot 4.8 and its export templates in
# ~/Library/Application Support/Godot/export_templates/4.8.stable/:
#   macos.zip, windows_release_x86_64.exe, linux_release.x86_64 and version.txt
# (from Godot_v4.8-stable_export_templates.tpz on https://github.com/godotengine/godot/releases/tag/4.8-stable;
# check it against that page's SHA512-SUMS.txt).
set -euo pipefail

PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${BUILD_DIR:-$PROJECT/builds}"
[[ "$OUT" = /* ]] || OUT="$PROJECT/$OUT"
export BUILD_DIR="$OUT"
TEMPLATES="$HOME/Library/Application Support/Godot/export_templates/4.8.stable"
for t in macos.zip windows_release_x86_64.exe linux_release.x86_64 version.txt; do
  if [[ ! -f "$TEMPLATES/$t" ]]; then
    echo "Missing export template: $TEMPLATES/$t" >&2
    exit 1
  fi
done

GODOT="$(command -v godot || true)"
if [[ -z "$GODOT" && -x "/Applications/Godot.app/Contents/MacOS/Godot" ]]; then
  GODOT="/Applications/Godot.app/Contents/MacOS/Godot"
fi

# 1. Mac (imports the project too)
"$PROJECT/tools/build_mac.sh"

# 2. Windows and Linux: export into builds/<os>/Goat War Front/, then zip that folder
export_pc() {
  local preset="$1" os="$2" file="$3"
  local dir="$OUT/$os/Goat War Front"
  local zip="$OUT/GoatWarFront-$os.zip"
  rm -rf "$OUT/$os" "$zip"
  mkdir -p "$dir"
  touch "$OUT/$os/.gdignore"
  echo "==> Exporting $preset"
  "$GODOT" --headless --path "$PROJECT" --export-release "$preset" "$dir/$file"
  if [[ ! -s "$dir/$file" ]]; then
    echo "Export failed: no $dir/$file" >&2
    exit 1
  fi
  chmod +x "$dir/$file"
  cp "$PROJECT/LICENSE" "$dir/LICENSE.txt"
  # Godot's licence asks for its text to go with the game (it's on the menu's CREDITS AND LICENCES page too, also on a Mac)
  "$GODOT" --headless --path "$PROJECT" -s res://scripts/dev/write_licences.gd -- "$dir" > /dev/null 2>&1
  [[ -s "$dir/GODOT_COPYRIGHT.txt" ]] || { echo "No GODOT_COPYRIGHT.txt in $dir" >&2; exit 1; }
  # plain zip (keeps Linux's run permission, no Mac extras)
  (cd "$OUT/$os" && COPYFILE_DISABLE=1 zip -qrX "$zip" "Goat War Front")
  echo "$os: $zip ($(du -h "$zip" | cut -f1))"
}
export_pc "Windows" windows "GoatWarFront.exe"
export_pc "Linux" linux "GoatWarFront.x86_64"

echo
ls -lh "$OUT"/GoatWarFront-*.zip
