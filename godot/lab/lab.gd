extends Node
## Test bench. tools/lab.py starts the project with a script; the script gets this object as `lab`.
##
##   await lab.step(90)                      90 frames of 1/60 s
##   var e = await lab.until("hit", 4)       runs until the event fires (or 30 s passed), then 4 frames more. Returns its payload
##   await lab.skip(5.0)                     5 s of game time without drawing
##   lab.cam("close")                        side close low top wide ground face, [position, target, fov], or null for the game's camera
##   lab.view(5)                             debug picture, numbers in core/shaders/chunks.gd
##   await lab.snap("dirt-a")                writes .snaps/dirt-a.png
##   await lab.sheet("jab", 12, 2, { cols = 4, crop = [0.2, 0.2, 0.6, 0.6], width = 480 })    contact sheet: 12 frames, 2 apart. The way to judge motion
##   await lab.clip("super", 180)            writes .snaps/super.mp4, 180 frames at 60 fps
##   await lab.bench(200)                    GPU ms per pass: low = 10th percentile (closest to a quiet GPU), mid = median
##   lab.fire("hit", {...})                  emits an event by hand
##   lab.check(condition, "text")            records a failure when the condition is false

const DIR := "res://.snaps/"
var fails: Array[String] = []
var _opts := {}

func begin(o: Dictionary) -> void:
	_opts = o
	DirAccess.make_dir_recursive_absolute(DIR)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Core.fixed_dt = 1.0 / 60.0
	Core.quality.auto = false
	if o.has("view"): Core.debug_view = int(o.view)
	if o.has("cam"): cam(o.cam)
	var s := GDScript.new()
	if o.has("script"): s = load(o.script)
	else: s.source_code = "extends RefCounted\nfunc run(lab):\n\tvar G = Core.gpu\n\tvar M = Core.mod\n\t" + (o.run as String).replace("\n", "\n\t") + "\n"; if s.reload() != OK: print("RUN FAILED: the script does not compile"); _quit(1); return
	await step(2)
	var r: Variant = await s.new().run(self)
	if r != null: print(r if r is String else JSON.stringify(r, "  "))
	for e in Core.gpu.errors: print("GPU ERROR: ", e)
	for f in fails: print("CHECK FAILED: ", f)
	_quit(1 if fails or Core.gpu.errors else 0)

func _quit(code: int) -> void:
	print("LAB DONE %d" % code)
	Core.quit_game(code)

## Match the real output dimensions even when the lab window itself is tiny.
## Measuring both viewports includes the engine's prepass and the HUD.
func fight_timing(on: bool, passes := true) -> void:
	var win := Core.get_window()
	if on:
		win.gui_disable_input = true
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		win.content_scale_size = Core.out_size
	Core.gpu.timing = on and passes
	for vp in [win, Core.view]:
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), on)

func pipeline_count() -> int:
	var n: int = Core.gpu.pipeline_builds
	for m in [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH,
			Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_DRAW,
			Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]:
		n += int(Performance.get_monitor(m))
	return n

func step(n := 1) -> void:
	for i in n: await RenderingServer.frame_post_draw

func until(type: String, extra := 0, limit := 30.0) -> Variant:
	var got := []
	var fn := func(p): if got.is_empty(): got.append(p)
	Core.events.on(type, fn)
	var t := Core.time.real
	while got.is_empty() and Core.time.real - t < limit: await step()
	Core.events.off(type, fn)
	check(not got.is_empty(), "event %s did not fire within %d s" % [type, limit])
	await step(extra)
	return got[0] if got else null

func skip(seconds: float) -> void:
	Core.view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	await step(roundi(seconds * 60.0))
	Core.view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	Core.reset_history = true
	await step(8)

func cam(p: Variant) -> void: Core.mod.game.cam_preset = p
func view(n: int) -> void: Core.debug_view = n
func fire(type: String, p := {}) -> void: Core.events.emit(type, p)
func check(ok: bool, text: String) -> void: if not ok: fails.append(text)

func image() -> Image:
	await step()
	var d := Core.gpu.rd.texture_get_data(Core.tex.out, 0)
	var i := Image.create_from_data(Core.out_size.x, Core.out_size.y, false, Image.FORMAT_RGBAH, d)
	i.linear_to_srgb(); i.convert(Image.FORMAT_RGB8)
	return i

func snap(name: String, scale := 1.0) -> String:
	var i: Image = await image()
	if scale != 1.0: i.resize(int(i.get_width() * scale), int(i.get_height() * scale), Image.INTERPOLATE_LANCZOS)
	i.save_png(DIR + name + ".png")
	print("wrote .snaps/%s.png" % name)
	return name

func sheet(name: String, count: int, every := 2, o := {}) -> void:
	var cols: int = o.get("cols", 4); var c: Array = o.get("crop", [0.0, 0.0, 1.0, 1.0]); var w: int = o.get("width", 480); var out: Image; var h := 0
	for k in count:
		if k: await step(every - 1)
		var i: Image = await image()
		i = i.get_region(Rect2i(int(c[0] * i.get_width()), int(c[1] * i.get_height()), int(c[2] * i.get_width()), int(c[3] * i.get_height())))
		h = int(i.get_height() * w / float(i.get_width())); i.resize(w, h, Image.INTERPOLATE_LANCZOS)
		if out == null: out = Image.create(cols * w, ceili(count / float(cols)) * h, false, Image.FORMAT_RGB8)
		out.blit_rect(i, Rect2i(0, 0, w, h), Vector2i(k % cols * w, k / cols * h))
	out.save_png(DIR + name + ".png")
	print("wrote .snaps/%s.png" % name)

func clip(name: String, frames: int, scale := 0.5) -> void:
	var tmp := OS.get_user_data_dir() + "/clip-%d" % OS.get_process_id(); DirAccess.make_dir_recursive_absolute(tmp)
	for k in frames:
		var i: Image = await image()
		i.resize(int(i.get_width() * scale), int(i.get_height() * scale), Image.INTERPOLATE_BILINEAR); i.save_jpg("%s/%04d.jpg" % [tmp, k], 0.92)
	var out := []
	var code := OS.execute("/bin/sh", ["-c", "PATH=$HOME/.local/bin:/opt/homebrew/bin:$PATH ffmpeg -y -loglevel error -framerate 60 -i '%s/%%04d.jpg' -c:v libx264 -crf 18 -pix_fmt yuv420p '%s'; rm -r '%s'" % [tmp, ProjectSettings.globalize_path(DIR + name + ".mp4"), tmp]], out, true)
	print("wrote .snaps/%s.mp4" % name if code == 0 else "ffmpeg failed: " + str(out))

func bench(frames := 200) -> Dictionary:
	Core.gpu.timing = true
	await step(8)
	var all := {}; var total: Array[float] = []; var cpu: Array[float] = []; var wall: Array[float] = []; var last := Time.get_ticks_usec()
	for k in frames:
		await step()
		var sum := 0.0
		for n in Core.timings:
			(all.get_or_add(n, []) as Array).append(Core.timings[n])
			if n != "godot.window": sum += Core.timings[n]
		total.append(sum); cpu.append(Core.perf.cpu)
		var now := Time.get_ticks_usec(); wall.append((now - last) / 1000.0); last = now
	Core.gpu.timing = false
	var r := {}
	var line := func(a: Array) -> String: a.sort(); return "low %.3f  mid %.3f  p95 %.3f" % [a[a.size() / 10], a[a.size() / 2], a[a.size() * 95 / 100]]
	for n in all: r[n] = line.call(all[n])
	r["= gpu frame"] = line.call(total); r["= cpu update"] = line.call(cpu); r["= wall"] = line.call(wall); r["= size"] = str(Core.size)
	return r
