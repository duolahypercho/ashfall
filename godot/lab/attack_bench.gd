extends RefCounted
## Press real player inputs against a stationary opponent. Print frame distributions
## and optionally save the asynchronous GPU passes for offline analysis.
## python3 tools/lab.py 'size=2560x1440 ids=raiken,enma runs=2' @lab/attack_bench.gd
## adaptive=1 enables automatic resolution. live=1 follows the process delta
## instead of the lab's fixed 60 Hz. Use classic=1 to compare long hit pauses.
## sync=1 restores the game's display synchronization after the lab disables it.
## plain=1 avoids per-pass instrumentation (GPU value is then the 3D viewport only).
## memory=1 records the resource counts after each cycle. bindings=1
## lists each newly created shader resource set (adds logging overhead).
## Timings are median/p95/max in ms. "fx" includes shared scene draw passes.
const MOVES := {"idle": 60, "light": 45, "heavy": 65, "projectile": 85, "super": 180}
var lab: Node
var game: Node
var events := PackedStringArray()
var trace := []
var contacts := 0
var attack_cpu := []
var attack_gpu := []
var plain := false
var attack_wall := []
var attack_builds := 0
var active_frames := 0
var active_resizes := 0
var launch_resizes := 0

func run(l: Node) -> void:
	lab = l
	game = Core.mod.game
	if lab._opts.has("classic"): game.sim.short_impacts = false
	Core.quality.auto = lab._opts.has("adaptive")
	if lab._opts.has("live"): Core.fixed_dt = 0.0
	plain = lab._opts.has("plain")
	lab.fight_timing(true, not plain)
	if lab._opts.has("sync"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		var hz := DisplayServer.screen_get_refresh_rate(Core.get_window().current_screen)
		print("DISPLAY refresh=", hz, " VSync mode=", DisplayServer.window_get_vsync_mode())
	for t in ["move:start", "hit", "hitstop", "projectile:spawn", "super:start", "super:beat", "world:break"]:
		Core.events.on(t, func(e):
			events.append(t + str(e.get("ms", e.get("beat", ""))))
			if t == "hit": contacts += 1)
	await lab.step(10)
	print("ATTACK out=", Core.out_size, " auto=", Core.quality.auto, " GPU=", "viewport" if plain else "all passes")
	for id in str(lab._opts.get("ids", "raiken,enma")).split(","):
		game.set_mode("versus")
		game.select(0, id)
		game.select(1, "raiken" if id != "raiken" else "enma")
		Core.events.emit("match:reset", {})
		game.skip_intro({ gap = 3.0 })
		await lab.step(75)
		for cycle in int(lab._opts.get("runs", 2)):
			for move in MOVES:
				await _exercise(id, cycle, move)
			if lab._opts.has("memory"):
				print("RESOURCES %s cycle=%d nodes=%d objects=%d resources=%d video=%.2f MiB" % [id, cycle,
					Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
					Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	print("TOTAL attack frames=%d gpu=%s wall=%s over10=%d builds=%d" % [
		attack_gpu.size(), _stats(attack_gpu), _stats(attack_wall), attack_gpu.filter(func(x): return x > 10.0).size(), attack_builds])
	print("UPDATE cpu=%s wall>16.67ms=%d/%d" % [_stats(attack_cpu), attack_wall.filter(func(v): return v > 1000.0 / 60).size(), attack_wall.size()])
	print("RESIZE active=%d changed_size=%d on_launch_or_impact=%d" % [active_frames, active_resizes, launch_resizes])
	lab.check(active_resizes == 0, "resolution changed during a skill")
	lab.check(launch_resizes == 0, "render size changed as an effect appeared")
	lab.check(attack_builds == 0, "pipelines built during attacks")
	lab.fight_timing(false)
	if lab._opts.has("trace"):
		var file := FileAccess.open(lab._opts.trace, FileAccess.WRITE)
		for row in trace: file.store_line(JSON.stringify(row))
		file.close()

func _exercise(id: String, cycle: int, move: String) -> void:
	game.skip_intro({ gap = 1.08 if move in ["light", "heavy"] else 3.0, meter = 3.0 if move == "super" else 0.0 })
	await lab.step(25)
	events.clear()
	contacts = 0
	var pipes: int = lab.pipeline_count()
	var bindings := Core.gpu.uniform_builds
	Core.gpu.track_bindings = lab._opts.has("bindings")
	var wall := []
	var cpu := []
	var gpu := []
	var fx := []
	var frozen := 0
	var scales := {}
	Core.mod.energy.worst_ms = 0.0
	var width := Core.size.x
	var last := Time.get_ticks_usec()
	if move != "idle": game.input.press(0, move)
	var elapsed := 0.0
	while elapsed + 0.00001 < MOVES[move] / 60.0:
		var i := wall.size()
		await lab.step()
		elapsed += Core.time.real_dt
		var now := Time.get_ticks_usec()
		wall.append((now - last) / 1000.0)
		last = now
		var active: bool = game.state.players[0].state in ["attack", "super"] or not game.beams.is_empty() or not game.projectiles.is_empty()
		if active:
			active_frames += 1
			if Core.size.x != width: active_resizes += 1
		if Core.size.x != width:
			for event in events:
				if event in ["move:start", "projectile:spawn", "super:start", "hit"] or event.begins_with("super:beat"):
					launch_resizes += 1
					break
			width = Core.size.x
		var total := 0.0
		var effect := 0.0
		for k in Core.timings:
			if k == "godot.window": continue
			total += Core.timings[k]
			if k in ["backdrop", "transparent", "distortion", "motion", "opaque"] or k.begins_with("particles."):
				effect += Core.timings[k]
		if plain: total = RenderingServer.viewport_get_measured_render_time_gpu(Core.view.get_viewport_rid())
		cpu.append(Core.perf.last_cpu)
		if game.sim.hitstop > 0.0: frozen += 1
		gpu.append(total)
		fx.append(effect)
		scales[Core.size.x] = true
		if lab._opts.has("trace"):
			trace.append([id, cycle, move, i, Core.size.x, wall[-1], total, effect, Core.timings, Core.mod.energy.stats.duplicate(), " ".join(events),
				Core.mod.vsm.stats.duplicate(), Core.mod.dirt.sim.pieces.count(), Core.perf.last_cpu, Core.mod.dirt.sim.grit_groups, Core.gpu.uniform_builds])
		events.clear()
	var built: int = lab.pipeline_count() - pipes
	Core.gpu.track_bindings = false
	if move != "idle":
		attack_cpu.append_array(cpu)
		attack_gpu.append_array(gpu)
		attack_wall.append_array(wall)
		attack_builds += built
	print("ATTACK %-9s %d %-11s hits=%d stopped=%d builds=%d wall=%s gpu=%s fx=%s CPUenergy=%.2f widths=%s cpu=%s bindings=%d" % [
		id, cycle, move, contacts, frozen, built, _stats(wall), _stats(gpu), _stats(fx), Core.mod.energy.worst_ms, scales.keys(), _stats(cpu), Core.gpu.uniform_builds - bindings])
	lab.check(gpu.max() > 0, "missing GPU timestamps")
	if move in ["light", "heavy"]: lab.check(contacts > 0, id + " missed " + move)

func _stats(a: Array) -> String:
	a.sort()
	return "%.2f/%.2f/%.2f" % [a[a.size() / 2], a[int(a.size() * 0.95)], a[-1]]
