#!/bin/zsh
# Build every download for a GitHub Release, all from this Mac:
#   builds/WarFront-mac.zip      the Mac app (Apple chip + Intel)            via tools/build_mac.sh
#   builds/WarFront-windows.zip  a folder with JacobsWarFront.exe (64-bit Windows 10/11 PCs)
#   builds/WarFront-linux.zip    a folder with JacobsWarFront.x86_64 (64-bit Linux)
# The Windows and Linux programs have the game packed inside them: one file to double-click.
#
#   tools/build_all.sh
#   BUILD_DIR=builds/next tools/build_all.sh     (somewhere else: never replace the app while the game is running)
#
# Needs Godot 4.7.2 and its export templates in
# ~/Library/Application Support/Godot/export_templates/4.7.2.stable/:
#   macos.zip, windows_release_x86_64.exe, linux_release.x86_64 and version.txt
# (from Godot_v4.7.2-stable_export_templates.tpz on https://github.com/godotengine/godot/releases/tag/4.7.2-stable;
# check it against that page's SHA512-SUMS.txt).
set -euo pipefail

PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${BUILD_DIR:-$PROJECT/builds}"
[[ "$OUT" = /* ]] || OUT="$PROJECT/$OUT"
export BUILD_DIR="$OUT"
TEMPLATES="$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable"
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

# 2. Windows and Linux: export into builds/<os>/Jacobs War Front/, then zip that folder
export_pc() {
  local preset="$1" os="$2" file="$3"
  local dir="$OUT/$os/Jacobs War Front"
  local zip="$OUT/WarFront-$os.zip"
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
  # plain zip (keeps Linux's run permission, no Mac extras)
  (cd "$OUT/$os" && COPYFILE_DISABLE=1 zip -qrX "$zip" "Jacobs War Front")
  echo "$os: $zip ($(du -h "$zip" | cut -f1))"
}
export_pc "Windows" windows "JacobsWarFront.exe"
export_pc "Linux" linux "JacobsWarFront.x86_64"

echo
ls -lh "$OUT"/WarFront-*.zip
