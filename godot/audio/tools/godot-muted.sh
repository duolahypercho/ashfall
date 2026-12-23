#!/bin/sh
# Godot with the dummy audio driver: the whole mix runs and can be captured, nothing reaches the speakers.
#   GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "only=audio,game" @audio/test.gd
exec "$(dirname "$0")/../../../godot-engine/Godot.app/Contents/MacOS/Godot" --audio-driver Dummy "$@"
