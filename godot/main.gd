extends Control
## Starts the core and the modules, then either hands over to the game or, with command line arguments after "--", to the test runner.

const MODULES := {
	arena = "res://world/arena/arena.gd", dirt = "res://world/dirt/dirt.gd", vsm = "res://render/vsm/vsm.gd", gi = "res://render/gi/gi.gd", post = "res://render/post/post.gd",
	energy = "res://vfx/energy/energy.gd", particles = "res://vfx/particles/particles.gd", fighters = "res://fighters/fighters.gd", game = "res://game/game.gd", ui = "res://ui/ui.gd", audio = "res://audio/audio.gd"
}
const STUBS := { arena = "arena", dirt = "dirt", vsm = "vsm", gi = "gi", post = "post", energy = "energy", particles = "particles", fighters = "fighters", game = "game", ui = "empty", audio = "empty" }

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var o := {}
	for a in OS.get_cmdline_user_args(): o[a.get_slice("=", 0)] = a.substr(a.find("=") + 1) if "=" in a else "1"
	var testing := o.has("run") or o.has("script")
	if o.has("limit"): get_tree().create_timer(float(o.limit), true, false, true).timeout.connect(func(): print("TIMEOUT: closed by itself"); get_tree().quit(1))
	if not testing:                                              # the project default keeps test windows from stealing the keyboard
		get_window().unfocusable = false
		get_window().grab_focus()
	Core.boot(self, o)
	var only: PackedStringArray = o.only.split(",") if o.has("only") else PackedStringArray()
	for n in MODULES:
		var real := (not o.has("only") or only.has(n)) and ResourceLoader.exists(MODULES[n]) and not (o.get("stub", "").split(",") as Array).has(n)
		var m: GameModule = load(MODULES[n] if real else "res://stubs/%s.gd" % STUBS[n]).new()
		m.name = n.capitalize(); Core.mod[n] = m; Core.add_child(m)
		await m.setup()
	for n in MODULES: await Core.mod[n].ready_late()
	for t in o.get("off", "").split(",", false): Core.toggles[t] = false
	Core.start()
	if not testing: get_tree().auto_accept_quit = false
	if testing:
		var lab: Node = load("res://lab/lab.gd").new(); lab.name = "Lab"; add_child(lab)
		lab.begin(o)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree() and not get_tree().auto_accept_quit:
		Core.quit_game()
