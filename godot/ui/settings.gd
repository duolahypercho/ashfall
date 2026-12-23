extends RefCounted
## Player settings in user://, and how they reach the engine. Only what the player changed is applied, so command line
## switches keep working.

var path := "user://ui_settings.cfg"
var testing := false
var listeners: Array[Callable] = []
var _cfg := ConfigFile.new()

func load_file(test_run: bool) -> void:
	testing = test_run
	if testing:
		# a test must neither read nor overwrite the player's choices
		# one file per process: other test runs of this project may be going on at the same time
		path = "user://ui_settings_test_%d.cfg" % OS.get_process_id()
		DirAccess.remove_absolute(path)
	_cfg.load(path)

## A test run leaves no file behind.
func cleanup() -> void:
	if testing: DirAccess.remove_absolute(path)

func save() -> void: _cfg.save(path)
func get_value(key: String, fallback: Variant) -> Variant: return _cfg.get_value("ui", key, fallback)
func has(key: String) -> bool: return _cfg.has_section_key("ui", key)

func set_value(key: String, value: Variant) -> void:
	_cfg.set_value("ui", key, value)
	save()
	apply(key)
	for fn in listeners: fn.call(key)

func set_toggle(key: String, on: bool) -> void:
	_cfg.set_value("toggles", key, on)
	save()
	Core.toggles[key] = on
	Core.reset_history = true

func hdr_on() -> bool:
	if has("hdr"): return get_value("hdr", true)
	return Core.mod.has("post") and Core.mod.post.get("hdr") == true

func apply(key: String) -> void:
	match key:
		"fx", "reduced":
			var fx: float = get_value("fx", 1.0)
			if get_value("reduced", false): fx = minf(fx, 0.4)
			Core.events.emit("setting", { key = "fx_intensity", value = fx })
		"short_impacts":
			if Core.mod.game.get("sim") != null: Core.mod.game.sim.short_impacts = get_value("short_impacts", true)
		"scale": Core.quality.render_scale = get_value("scale", 1.0)
		"auto":
			Core.quality.auto = get_value("auto", true)
			if not Core.quality.auto: Core.quality.auto_scale = 1.0
		"volume", "music", "sfx", "announcer": Core.events.emit("setting", { key = key, value = float(get_value(key, 1.0)) })
		"difficulty":
			if Core.mod.game.has_method("set_difficulty"): Core.mod.game.set_difficulty(int(get_value(key, 1)))
		"hdr":
			if Core.mod.has("post") and Core.mod.post.has_method("set_hdr"): Core.mod.post.set_hdr(bool(get_value(key, true)))
		"fullscreen":
			if not testing: Core.get_window().mode = Window.MODE_FULLSCREEN if get_value(key, false) else Window.MODE_WINDOWED

func apply_all() -> void:
	if _cfg.has_section("toggles"):
		for k in _cfg.get_section_keys("toggles"):
			if Core.toggles.has(k): Core.toggles[k] = _cfg.get_value("toggles", k)
	for k in ["fx", "reduced", "short_impacts", "scale", "auto", "volume", "music", "sfx", "announcer", "difficulty", "hdr", "fullscreen"]:
		if has(k): apply(k)
