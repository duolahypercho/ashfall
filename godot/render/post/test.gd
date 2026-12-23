extends RefCounted
## python3 tools/lab.py "only=post" @render/post/test.gd
## Checks (read back from tex.out and the motion buffer) and the matched pictures .snaps/post-*.png.

const GLOW := "shader_type spatial;\nrender_mode unshaded;\nuniform vec3 c;\nvoid fragment() { ALBEDO = c; }\n"

var lab: Node
var post: Node
var _balls: Array[MeshInstance3D] = []

func freeze(on: bool) -> void:
	Core.fixed_dt = 1e-6 if on else 1.0 / 60.0

# emitters at known intensities: what energy effects put into the picture
func glow(on: bool) -> void:
	for b in _balls: b.queue_free()
	_balls.clear()
	if not on: return
	var sh := Shader.new(); sh.code = GLOW
	var row := 0
	for id in ["raiken", "enma", "seiran", "wukong"]:
		var k := 0
		for i in [1.0, 3.0, 8.0, 20.0, 40.0]:
			var m := MeshInstance3D.new(); var s := SphereMesh.new(); s.radius = 0.11; s.height = 0.22; m.mesh = s
			var mat := ShaderMaterial.new(); mat.shader = sh; mat.set_shader_parameter("c", Palette.ENERGY[id].main * i); m.material_override = mat
			m.position = Vector3(-1.3 + k * 0.65, 3.0 - row * 0.4, 0.0)
			Core.world.add_child(m); _balls.append(m); k += 1
		row += 1

## rgb of tex.out every `stride` pixels, display linear
func pixels(stride := 3) -> PackedFloat32Array:
	await lab.step()
	var d := Core.gpu.rd.texture_get_data(Core.tex.out, 0)
	var w := Core.out_size.x; var out := PackedFloat32Array()
	for y in range(0, Core.out_size.y, stride):
		for x in range(0, w, stride):
			var o := (y * w + x) * 8
			out.append(d.decode_half(o)); out.append(d.decode_half(o + 2)); out.append(d.decode_half(o + 4))
	return out

func peak_of(p: PackedFloat32Array) -> float:
	var m := 0.0
	for v in p: m = maxf(m, v)
	return m

# mean and 99.9th percentile of the difference in 8-bit steps
func diff(a: PackedFloat32Array, b: PackedFloat32Array) -> Vector2:
	var list: Array[float] = []; var sum := 0.0
	for i in a.size():
		var d := absf(Color(a[i], 0, 0).linear_to_srgb().r - Color(b[i], 0, 0).linear_to_srgb().r) * 255.0
		sum += d; list.append(d)
	list.sort()
	return Vector2(sum / a.size(), list[int(list.size() * 0.999)])

func motion_max() -> float:
	var d := Core.gpu.rd.texture_get_data(Core.tex.motion, 0)
	var m := 0.0
	for o in range(0, d.size(), 8 * 7): m = maxf(m, Vector2(d.decode_half(o) * Core.size.x, d.decode_half(o + 2) * Core.size.y).length())
	return m

func crop(name: String, r: Rect2, zoom: int) -> Image:
	var i: Image = await lab.image()
	i = i.get_region(Rect2i(r.position * Vector2(i.get_size()), r.size * Vector2(i.get_size())))
	i.resize(i.get_width() * zoom, i.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	if name != "": i.save_png("res://.snaps/%s.png" % name)
	return i

## side by side with a white bar between: the same frozen frame, feature off on the left, on on the right
func pair(name: String, a: Image, b: Image) -> void:
	var out := Image.create(a.get_width() * 2 + 6, a.get_height(), false, Image.FORMAT_RGB8)
	out.fill(Color.WHITE)
	out.blit_rect(a, Rect2i(Vector2i.ZERO, a.get_size()), Vector2i.ZERO)
	out.blit_rect(b, Rect2i(Vector2i.ZERO, b.get_size()), Vector2i(a.get_width() + 6, 0))
	out.save_png("res://.snaps/%s.png" % name)
	print("wrote .snaps/%s.png (off | on)" % name)

func matched(name: String, toggle: String, r: Rect2, zoom: int, settle := 40) -> void:
	Core.toggles[toggle] = false; await lab.step(settle)
	var a := await crop("", r, zoom)
	Core.toggles[toggle] = true; await lab.step(settle)
	pair(name, a, await crop("", r, zoom))

## the camera pans at a constant speed over the frozen scene: the same motion every time it is run
func pan(frames: int) -> void:
	# the camera is left one step ahead: the picture read next is still moving
	for i in frames + 1:
		var x := -1.6 + i * 0.2
		lab.cam([Vector3(x, 1.7, 7.6), Vector3(x, 1.15, 0), 34.0])
		if i < frames: await lab.step()

func run(l: Node) -> Variant:
	lab = l; post = Core.mod.post
	var G: Node = Core.mod.game
	var report := {}

	# ---- stills: a frozen, static frame
	lab.cam("side"); await lab.step(50); freeze(true); await lab.step(60)
	var m := motion_max(); report.motion_static_px = m
	lab.check(m < 0.05, "a static scene has motion vectors (%.3f px): TAA would smear it" % m)
	await lab.snap("post-still")
	post.grain = 0.0; await lab.step(40)
	var a := await pixels(); await lab.step(7); var b := await pixels()
	var d := diff(a, b); report.still_flicker_8bit = [d.x, d.y]
	lab.check(d.x < 0.25 and d.y < 6.0, "the still picture flickers (mean %.2f, p99.9 %.1f)" % [d.x, d.y])
	await matched("post-taa-edges", "taa", Rect2(0.62, 0.3, 0.2, 0.24), 4)
	await matched("post-taa-far", "taa", Rect2(0.08, 0.26, 0.2, 0.24), 4)
	post.grain = 1.0; await lab.step(3)
	var g1 := await pixels(); await lab.step(); var g2 := await pixels()
	report.grain_8bit = diff(g1, g2).x

	# ---- blacks: a surface that emits nothing comes out near black, with the faint violet lift of the grade
	var hole := MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(1.2, 0.8); hole.mesh = q
	var hm := ShaderMaterial.new(); hm.shader = Shader.new(); hm.shader.code = GLOW; hm.set_shader_parameter("c", Vector3.ZERO); hole.material_override = hm
	hole.position = Vector3(0, 2.6, 0); Core.world.add_child(hole); await lab.step(20)
	var im: Image = await lab.image()
	var bl := im.get_pixelv(Vector2i(Core.camera.unproject_position(hole.position) / Vector2(Core.view.size) * Vector2(Core.out_size)))
	report.black_8bit = [bl.r8, bl.g8, bl.b8]
	lab.check(maxi(bl.r8, maxi(bl.g8, bl.b8)) <= 10, "black comes out grey: %s" % str(report.black_8bit))
	hole.queue_free()

	# ---- the sky stretched 8x in contrast: banding would show as steps
	var sky: Image = await crop("", Rect2(0.05, 0.0, 0.5, 0.16), 1)
	for y in sky.get_height():
		for x in sky.get_width():
			var c := sky.get_pixel(x, y)
			sky.set_pixel(x, y, Color((c.r - 0.83) * 8.0 + 0.5, (c.g - 0.66) * 8.0 + 0.5, (c.b - 0.64) * 8.0 + 0.5))
	sky.save_png("res://.snaps/post-sky-contrast.png")

	# ---- bloom and the path to white
	glow(true); await lab.step(40)
	await matched("post-bloom", "bloom", Rect2(0.2, 0.0, 0.6, 0.48), 1)
	await lab.snap("post-energy")

	# ---- HDR: highlights above 1.0 only when it is on
	var sdr := peak_of(await pixels(2))
	post.force_peak = 4.0; post.set_hdr(true); await lab.step(20)
	var hi := peak_of(await pixels(2))
	report.peak_sdr = sdr; report.peak_hdr4 = hi
	lab.check(post.hdr and hi > 1.5 and hi <= 4.01, "HDR: peak %.3f, expected above 1.5 and at most 4" % hi)
	post.set_hdr(false); await lab.step(10)
	var off := peak_of(await pixels(2))
	report.peak_after_off = off
	lab.check(not post.hdr and sdr <= 1.001 and off <= 1.001, "SDR: values above 1.0 (%.4f, %.4f)" % [sdr, off])
	post.force_peak = 0.0; post.set_hdr(true)
	glow(false)

	# ---- motion blur, the same pan twice
	for on in [false, true]:
		Core.toggles.motion_blur = on; lab.cam([Vector3(-1.6, 1.7, 7.6), Vector3(-1.6, 1.15, 0), 34.0]); await lab.step(30)
		await pan(12)
		var i := await crop("", Rect2(0.05, 0.3, 0.4, 0.4), 2)
		if not on: a = PackedFloat32Array(); i.save_png("res://.snaps/_off.png")
		else: pair("post-motionblur", Image.load_from_file("res://.snaps/_off.png"), i)
	DirAccess.remove_absolute("res://.snaps/_off.png")
	lab.cam("side")

	# ---- a fast dash, from the start of the script
	freeze(false)
	G.t = 0.0; G._i = 0; lab.cam("side"); await lab.step(2)
	while G.t < 0.99: await lab.step()
	await lab.sheet("post-dash", 12, 2, { cols = 3, crop = [0.0, 0.25, 0.75, 0.55], width = 600 })

	# ---- screen language: a heavy hit, drawing by drawing
	G.t = 0.0; G._i = 0; await lab.step(2)
	while G.t < 2.64: await lab.step()
	await lab.sheet("post-hit", 9, 1, { cols = 3, width = 520 })

	# ---- never more than three full-screen flashes in a second, never more than three frames of drawing
	await lab.skip(1.2)
	var most := 0; var run_len := 0; var longest := 0
	for i in 240:
		post.fx.impact_frame({ pos = Vector3(0, 1.2, 0), power = 1.0 })
		if i % 7 == 0: post.fx.flash(Vector3.ONE, 0.6, 0.1); post.fx.exposure_kick(0.5, 0.2)
		await lab.step()
		most = maxi(most, post.fx.flashes.size())
		run_len = run_len + 1 if post.fx.impact_drawing() >= 0 else 0
		longest = maxi(longest, run_len)
	report.flashes_per_second = most; report.impact_frames_longest = longest
	lab.check(most <= 3 and longest <= 3 and longest >= 1, "flash limit: %d per second, drawing %d frames" % [most, longest])
	post.fx.reset()

	# ---- below full resolution: the history is output sized and survives the change
	await lab.skip(1.0); freeze(true); await lab.step(40)
	var full := await crop("", Rect2(0.62, 0.3, 0.2, 0.24), 4)
	var resets: int = post.history_resets
	var output: RID = Core.tex.out
	var glare: RID = post._output_sets.glare
	Core.quality.auto_scale = 0.7; await lab.step(50)
	report.upsample_size = str(Core.size) + " -> " + str(Core.out_size)
	lab.check(Core.tex.out == output and post._output_sets.glare == glare, "render scaling replaced output-only resources")
	lab.check(post.history_resets == resets, "a change of the render size threw the history away")
	pair("post-upsample", full, await crop("", Rect2(0.62, 0.3, 0.2, 0.24), 4))       # left native, right 0.7
	await lab.snap("post-upsample-full")
	post.grain = 0.0; await lab.step(30)
	a = await pixels(); await lab.step(7); b = await pixels()
	d = diff(a, b); report.upsample_flicker_8bit = [d.x, d.y]
	lab.check(d.x < 0.4, "upsampled stills flicker (mean %.2f)" % d.x)
	Core.quality.auto_scale = 1.0; post.grain = 1.0; freeze(false)

	# ---- the governor, with made-up GPU times
	var gov: RefCounted = post.governor
	for i in 6: gov.judge(14.0 * pow(gov.STEPS[gov.step], 2.0))
	report.governor_slow_scale = Core.quality.auto_scale
	lab.check(gov.step > 0 and 14.0 * pow(gov.STEPS[gov.step], 2.0) <= 9.0, "governor did not get under budget (%.2f)" % Core.quality.auto_scale)
	for i in 80: gov.judge(3.0)
	lab.check(gov.step == 0, "governor did not come back to full size")
	for i in 6: gov.judge(12.0)          # a cost that fewer pixels do not change: the cut is taken back
	lab.check(gov.step == 0, "a useless cut was kept (step %d)" % gov.step)
	gov._set_step(0); gov._hold = 0; gov._trial = {}
	# Intermittent scheduling stalls should be ignored. With sustained pressure,
	# a few fast frames shouldn't prevent a cut. Do not cut on the impact itself.
	for i in gov.WINDOW * 3: gov._sample(80.0 if i % 5 == 0 else 7.0, 16.67, false)
	lab.check(gov.step == 0, "isolated stalls reduced resolution")
	for i in gov.WINDOW * 2: gov._sample(8.0 if i % 4 == 0 else 14.0, 16.67, i == gov.WINDOW * 2 - 1)
	lab.check(gov.step == 0, "resized on an impact frame")
	gov._sample(13.0, 16.67, false)
	lab.check(gov.step > 0, "sustained slow frames masked by a few fast ones")
	gov._set_step(0); gov._trial = {}; gov._clear()
	for i in gov.WINDOW: gov._sample(16.0, 16.67, false)
	for i in gov.WINDOW * 3:
		gov.protect({})
		gov._sample(16.0, 16.67, false)
	lab.check(gov.step == 0 and gov._samples.size() <= gov.WINDOW * 2, "resized during a burst")
	for i in 6: gov._sample(16.0, 16.67, false)
	lab.check(gov.step > 0, "did not respond after the burst")
	gov._set_step(0); gov._trial = {}; gov._clear()
	# A long beam must allow neither a quality raise nor a rollback of
	# a failed trial until the first break in the action.
	gov._set_step(2); gov._patience = 3
	for i in gov.WINDOW * 2: gov._sample(5.5, 16.67, false)
	for i in gov.WINDOW * 4: gov._sample(5.5, 16.67, true)
	lab.check(gov.step == 2, "raised resolution during a skill")
	gov._sample(5.5, 16.67, false)
	lab.check(gov.step == 1, "did not recover in neutral")
	gov._set_step(0)
	for i in gov.WINDOW * 3: gov._sample(14.0, 16.67, false)
	for i in gov.WINDOW * 3: gov._sample(14.0, 16.67, true)
	lab.check(gov.step > 0, "raised a failed trial during an attack")
	gov._sample(14.0, 16.67, false)
	lab.check(gov.step == 0, "never reversed a failed trial")
	gov._hold = 0; gov._patience = gov.PATIENCE
	# and with real ones
	Core.quality.auto = true; await lab.step(30)
	report.measured_view_gpu_ms = RenderingServer.viewport_get_measured_render_time_gpu(Core.view.get_viewport_rid())
	lab.check(report.measured_view_gpu_ms > 0.0, "Godot reports no GPU time for the view")
	Core.quality.auto = false; await lab.step(2)
	lab.check(Core.quality.auto_scale == 1.0, "auto off must restore full size")

	# ---- everything off still gives a picture
	for t in ["taa", "bloom", "motion_blur", "screen_fx"]: Core.toggles[t] = false
	await lab.step(10); await lab.snap("post-all-off")
	lab.check(peak_of(await pixels(8)) > 0.2, "no picture with the toggles off")
	for t in ["taa", "bloom", "motion_blur", "screen_fx"]: Core.toggles[t] = true
	return report
