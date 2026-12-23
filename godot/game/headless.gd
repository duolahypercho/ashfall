extends SceneTree
## Runs test.gd or soak.gd without a window. The lab's `headless` option cannot: Core.boot needs a RenderingDevice.
##   ../godot-engine/Godot.app/Contents/MacOS/Godot --headless --path . -s game/headless.gd -- test      (or: soak)

class Lab extends RefCounted:
	var fails: Array[String] = []
	func check(ok: bool, text: String) -> void:
		if not ok: fails.append(text)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var script: GDScript = load("res://game/%s.gd" % (args[0] if args.size() > 0 else "test"))
	if script == null or not script.can_instantiate():
		print("RUN FAILED: the script does not load"); quit(1); return
	var lab := Lab.new()
	var r: Variant = script.new().run(lab)
	if r != null: print(r if r is String else JSON.stringify(r, "  "))
	for f in lab.fails: print("CHECK FAILED: ", f)
	print("RESULT %s (%d failed checks)" % ["FAIL" if lab.fails else "PASS", lab.fails.size()])
	quit(1 if lab.fails else 0)
