#!/bin/zsh
# Double-click to play Jacob's War Front (needs Godot: brew install --cask godot)
cd "$(dirname "$0")"
GODOT="$(command -v godot || echo /opt/homebrew/bin/godot)"
if [ ! -x "$GODOT" ] && [ -x "/Applications/Godot.app/Contents/MacOS/Godot" ]; then
  GODOT="/Applications/Godot.app/Contents/MacOS/Godot"
fi
exec "$GODOT" --path .
