extends RefCounted
## Cost of the real root viewport, not a lab-size preview. Includes window
## compositing and the interface. The separate arena viewport excludes any
## compute dispatched before the 3D pass. For per-pass costs use final_bench.
## python3 tools/lab.py 'size=2560x1440 frames=480' @ui/white_ash/bench.gd
var root: RID
var scene: RID
var lab: Node
var frames := 480
var ui: Node

func run(l: Node) -> void:
	lab = l
	ui = Core.mod.ui
	var g: Node = Core.mod.game
	var win := Core.get_window()
	win.gui_disable_input = true
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_size = Core.out_size
	frames = maxi(60, int(lab._opts.get("frames", 480)))
	root = win.get_viewport_rid()
	scene = Core.view.get_viewport_rid()
	Core.quality.auto = false
	RenderingServer.viewport_set_measure_render_time(root, true)
	RenderingServer.viewport_set_measure_render_time(scene, true)
	g.title()
	await lab.step(60)
	lab.check(Vector2i(win.get_texture().get_size()) == Core.out_size, "root rendered at wrong resolution")
	print("Root ", win.get_texture().get_size(), " 3D ", Core.size, " frames per segment ", frames)
	lab.check(not Core.screen.visible and Core.view.render_target_update_mode == SubViewport.UPDATE_DISABLED, "3D world should be parked")
	await _sample(true)
	ui.menus.open_select_from_title()
	await lab.step(30)
	lab.check(ui.menus.screen == "select", "fighter select did not open")
	await _sample(true)
	if not lab._opts.has("menuonly"):
		Core.gpu.timing = true
		g.set_mode("demo")
		g.select(0, "raiken")
		g.select(1, "enma")
		Core.events.emit("match:reset", {})
		g.skip_intro({gap = 3.0, meter = [2.0, 1.0]})
		await lab.step(35)
		lab.check(Core.screen.visible and Core.view.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "world did not resume")
		await _sample(false)
		Core.gpu.timing = false
	RenderingServer.viewport_set_measure_render_time(root, false)
	RenderingServer.viewport_set_measure_render_time(scene, false)

func _sample(menu: bool) -> void:
	var choosing: bool = menu and ui.menus.screen == "select"
	var metrics := {wall = [], root_gpu = [], root_render_cpu = [], ui_update_cpu = []}
	if not menu:
		metrics.arena_gpu = []
		metrics.hud_draw_cpu = []
		metrics.viewport_sum_gpu = []
		metrics.frame_gpu = []
	var prev := Time.get_ticks_usec()
	var fixed_frame := Core.time.frame
	for k in frames:
		if menu and k % 30 == 0:
			if choosing: ui.menus.command("down" if k % 150 == 0 else "right")
			else: ui.menus.command("down" if k % 60 == 0 else "up")
		await lab.step()
		var now := Time.get_ticks_usec()
		metrics.wall.append((now - prev) / 1000.0)
		prev = now
		var root_ms := RenderingServer.viewport_get_measured_render_time_gpu(root)
		metrics.root_gpu.append(root_ms)
		metrics.root_render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(root))
		metrics.ui_update_cpu.append(ui.cpu_ms)
		if not menu:
			var world_ms := RenderingServer.viewport_get_measured_render_time_gpu(scene)
			metrics.arena_gpu.append(world_ms)
			metrics.hud_draw_cpu.append(ui.hud.draw_ms)
			metrics.viewport_sum_gpu.append(world_ms + root_ms)
			var gpu := 0.0
			for name in Core.timings:
				if name != "godot.window": gpu += Core.timings[name]
			metrics.frame_gpu.append(gpu)
	if menu: lab.check(fixed_frame == Core.time.frame, "hidden simulation advanced")
	print("FIGHTER SELECT" if choosing else ("MENU" if menu else "DEMO FIGHT"))
	for key in metrics:
		var a: Array = metrics[key]
		a.sort()
		var average: float = a.reduce(func(sum, item): return sum + item, 0.0) / frames
		if key.ends_with("gpu"): lab.check(average > 0.0, "missing GPU timings for " + key)
		print("  %-20s mean %7.3f  p10 %7.3f  p50 %7.3f  p95 %7.3f  p99 %7.3f  max %7.3f  over 10 ms %d / %d" % [
			key, average, a[frames / 10], a[frames / 2], a[int(frames * 0.95)], a[int(frames * 0.99)], a[-1],
			a.filter(func(ms): return ms > 10.0).size(), frames])
