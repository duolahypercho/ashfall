#!/bin/bash
# ./check.sh [names...]  Import the GLBs in a throwaway Godot project and print/render them (pictures: tmp/<name>_views.png).
set -e
here="$(cd "$(dirname "$0")" && pwd)"
godot="${GODOT:-$here/../../../../godot-engine/Godot.app/Contents/MacOS/Godot}"
gd="$here/tmp/gd"
mkdir -p "$gd"
printf 'config_version=5\n\n[application]\nconfig/name="weapon_check"\nconfig/features=PackedStringArray("4.8")\n\n[display]\nwindow/size/viewport_width=320\nwindow/size/viewport_height=180\nwindow/size/no_focus=true\n\n[rendering]\nrendering_device/driver.macos="metal"\n' > "$gd/project.godot"
names=("$@")
if [ ${#names[@]} -eq 0 ]; then for f in "$here"/../*.glb; do names+=("$(basename "$f" .glb)"); done; fi
for n in "${names[@]}"; do cp "$here/../$n.glb" "$gd/"; done
cp "$here/godot_check.gd" "$gd/"
"$godot" --headless --path "$gd" --import 2>&1 | grep -E 'ERROR|WARNING' || true
"$godot" --path "$gd" --position 20,900 --resolution 320x180 --script godot_check.gd -- "${names[@]}" 2>&1 | grep -v -E '^(Godot Engine|Metal )'
