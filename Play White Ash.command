#!/bin/sh
# Start the Godot build from Finder or the command line.
set -eu
cd "$(dirname "$0")"
godot=""
for g in "${GODOT:-}" ./godot-engine/Godot.app/Contents/MacOS/Godot /Applications/Godot.app/Contents/MacOS/Godot "$HOME/Applications/Godot.app/Contents/MacOS/Godot" "$(command -v godot || true)"; do
	if [ -n "$g" ] && [ -x "$g" ]; then godot="$g"; break; fi
done
if [ -z "$godot" ]; then
	echo "Godot 4.8 was not found. Download the standard version from https://godotengine.org/download"
	echo "and put Godot.app in Applications or in a folder named godot-engine next to this file."
	exit 1
fi
# The first start turns the models and pictures into files the game can load.
if [ ! -f godot/.godot/ready-to-play ]; then
	echo "First start: preparing the models. This is only needed once."
	"$godot" --headless --path ./godot --import
	touch godot/.godot/ready-to-play
fi
exec "$godot" --path ./godot "$@"
