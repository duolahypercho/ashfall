extends Node
## Autoload "Core": the frame. Owns the 3D view, the shared GPU data and the order in which everything runs.
##
##   main thread   game -> fighters -> energy, dirt, particles, arena -> post, ui, audio     module.update(dt, real_dt)
##   sim           compute before the picture: dirt, particles                               Core.add_pass("sim", ...)
##   Godot         depth + normal prepass of the scene in Core.world
##   shadow gi screen   compute: shadow map, probes, screen-space GI                         after the G-buffer textures exist
##   core          light.wgsl: tex.light0, tex.light1 for the spatial shaders
##   Godot         color pass: spatial shaders (core/shading/*.gdshaderinc)
##   opaque        raw draws into color + depth, lit by their own shader (soil grains, rocks)
##   backdrop      raw draws, depth read only: sky (order 0), volumetric light (10), lit smoke (20)
##   Godot         transparent materials: energy meshes
##   motion        raw draws into tex.motion, depth read only: opaque draws that moved by themselves write (uv now - uv before, 1, 0), without jitter
##   transparent   raw draws, depth read only: sparks, beams, sprites
##   distortion    raw draws into tex.distortion (half size, rg = uv offset, b = color split)
##   post          mod.post.encode(): anti-aliasing, motion blur, bloom, grade -> tex.out and tex.prev_color
##
## Phases opaque, backdrop, motion, transparent and distortion call fn(list, framebuffer) inside an open render pass, the others call fn().

const PHASES := ["sim", "shadow", "gi", "screen", "opaque", "backdrop", "motion", "transparent", "distortion"]
const FIELD_SIZE := 48.0          # simulated ground: 48 x 48 m around the origin
const FIELD_RES := 1024           # 1024 x 1024 texels, 4.7 cm each
const NEAR := 0.15
const FAR := 1500.0

class FrameTime extends RefCounted:
	var game := 0.0; var real := 0.0; var dt := 0.0; var real_dt := 0.0; var frame := 0; var scale := 1.0
class Sun extends RefCounted:
	var dir := Vector3(0.42, 0.36, -0.83).normalized(); var color := Vector3(9.5, 6.3, 3.9); var angular := 0.012

var gpu: Gpu
var events := EventBus.new()
var time := FrameTime.new()            # time.scale belongs to the game (slow motion). Visual code uses dt unless it says otherwise
var lights := Registries.Lights.new()
var capsules := Registries.Capsules.new()
var casters := Registries.Registry.new()
var proxies := Registries.Registry.new()
var sun := Sun.new()                   # the arena sets sun, sky_ambient, exposure
var sky_ambient := Vector3(0.35, 0.42, 0.62)
var exposure := 1.0
var fighter_ids: Array[String] = ["raiken", "enma"]                                          # set by the game when a match is set up
var fighter_aura: Array[Vector4] = [Vector4(-1.5, 1, 0, 0), Vector4(1.5, 1, 0, 0)]           # pelvis position, aura level; set by the fighters

var view: SubViewport                  # the 3D picture
var world: Node3D                      # add opaque and transparent 3D nodes here
var camera: Camera3D                   # the game moves it: global_transform and fov
var screen: TextureRect                # shows tex.out
var mod := {}                          # modules by name: Core.mod.game, Core.mod.dirt ... Read them lazily, not in setup()

## Kill switches: a feature that is off costs 0 ms and leaves a correct picture.
var toggles := { taa = true, vsm = true, gi = true, ssgi = true, pom = true, fog = true, bloom = true, motion_blur = true, dirt = true, particles = true, energy = true, contact = true, screen_fx = true }
var quality := { tier = 3, render_scale = 1.0, max_pixels = 2560 * 1440, auto = true, auto_scale = 1.0 }
var debug_view := 0                    # see core/shaders/chunks.gd DEBUG
var reset_history := true              # true for one frame after a camera cut or resize

var size := Vector2i.ZERO              # render size
var out_size := Vector2i.ZERO          # output size
var tex := {}                          # RIDs. Fixed: height sky blue_noise. Screen sized: lin_depth normal motion light0 light1 prev_color distortion out + color depth (Godot's)
var fb := {}                           # framebuffers: color (color + depth), distortion
var perf := { cpu = 0.0, last_cpu = 0.0, gpu = 0.0, passes = {} }

var fixed_dt := 0.0                    # > 0: every frame advances this much, whatever the clock says (tests)
var running := false
var _quitting := false
# While a full-screen menu covers the world, only its real-time clock, input
# and mix need advancing. The normal frame resumes before the match is drawn.
var menu_only := false
var _world_parked := false
var _passes := {}
var _resize_handlers: Array[Callable] = []
var _wrapped := {}                     # Texture2DRD wrappers by name
var _ubo: RID; var _light_buf: RID; var _cap_buf: RID; var _light_tex: RID
var _p := {}                           # core programs
var _s := {}                           # core bind groups
var _prev_vp := Projection(); var _next_vp := Projection(); var _prev_cam := Vector3.ZERO; var _next_cam := Vector3.ZERO
var _jitter := Vector2.ZERO; var _prev_jitter := Vector2.ZERO
var _motion_key := []; var _depth_in: RID; var _nr_in: RID; var _color_in: RID; var _vel_in: RID
var _opts := {}

# ---- start ------------------------------------------------------------------------------------------

## opts: size "2560x1440" for a fixed output size (tests), otherwise the window decides
func boot(host: Control, opts := {}) -> void:
	_opts = opts
	process_priority = 1000            # after all other nodes
	gpu = Gpu.new()
	for p in PHASES: _passes[p] = []
	gpu.chunk("frame", FileAccess.get_file_as_string("res://core/shaders/frame.wgsl"))
	gpu.chunk("common", FileAccess.get_file_as_string("res://core/shaders/common.wgsl"))
	gpu.chunk("terrain", Terrain.WGSL); gpu.chunk("sky", CoreChunks.SKY); gpu.chunk("screenlight", CoreChunks.SCREENLIGHT)
	gpu.chunk("vsm", func(g: int) -> String: return mod.vsm.wgsl(g))
	gpu.chunk("gi", func(g: int) -> String: return mod.gi.wgsl(g))

	_ubo = gpu.buffer("frame", 752, "uniform")
	_light_buf = gpu.buffer("lights", Registries.MAX_LIGHTS * 48)
	_cap_buf = gpu.buffer("capsules", Registries.MAX_CAPS * 80)
	_light_tex = gpu.texture("lights", { size = [3, Registries.MAX_LIGHTS], format = "rgba32float", usage = "sampled" })
	tex.blue_noise = gpu.texture("blue noise", { size = [128, 128], format = "rgba8unorm", usage = "sampled", data = FileAccess.get_file_as_bytes("res://core/data/bluenoise128.bin") })
	tex.height = gpu.texture("heightfield", { size = [FIELD_RES, FIELD_RES], format = "rgba16float", usage = "sampled+storage+render" })   # r height (m), g loose, b damp, a heat. The dirt module publishes it
	tex.sky = gpu.texture("sky", { size = [1024, 512], format = "rgba16float", usage = "sampled+storage+render", mips = 8 })
	gpu.frame_res = [_ubo, _light_buf, _cap_buf, gpu.samplers.linear, gpu.samplers.repeat, gpu.samplers.point, tex.blue_noise, tex.height]

	view = SubViewport.new(); view.name = "View"; view.use_hdr_2d = true; view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.positional_shadow_atlas_size = 0; view.gui_disable_input = true; view.size = Vector2i(1280, 720)
	host.add_child(view)
	world = Node3D.new(); world.name = "World"; view.add_child(world)
	camera = Camera3D.new(); camera.name = "Camera"; camera.near = NEAR; camera.far = FAR; camera.fov = 34.0; camera.current = true
	world.add_child(camera)
	camera.look_at_from_position(Vector3(0, 1.6, 7.5), Vector3(0, 1.1, 0))
	var env := Environment.new(); env.background_mode = Environment.BG_COLOR; env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED; env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED; env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new(); we.environment = env; world.add_child(we)
	var comp := Compositor.new(); var fx: Array[CompositorEffect] = []
	for stage in [CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_OPAQUE, CompositorEffect.EFFECT_CALLBACK_TYPE_POST_OPAQUE, CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT, CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT]:
		var e := StageEffect.new(); e.effect_callback_type = stage; e.run = _stage
		e.needs_normal_roughness = true; e.needs_motion_vectors = stage == CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
		fx.append(e)
	comp.compositor_effects = fx; camera.compositor = comp

	screen = TextureRect.new(); screen.name = "Picture"; screen.set_anchors_preset(Control.PRESET_FULL_RECT); screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.stretch_mode = TextureRect.STRETCH_SCALE; screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(screen); host.move_child(screen, 0)

	_resize()
	upload()
	_p.gbuffer = gpu.compute("res://core/shaders/gbuffer.wgsl"); _p.linear = gpu.compute("res://core/shaders/gbuffer.wgsl", "linear"); _p.motion = gpu.compute("res://core/shaders/motion.wgsl")
	var fill := gpu.compute(Terrain.FILL); gpu.dispatch_size(fill, [gpu.bind(fill, 1, [tex.height])], FIELD_RES, FIELD_RES)
	var ds := gpu.compute(CoreChunks.DEFAULT_SKY)
	for m in 8: gpu.dispatch_size(ds, [gpu.bind(ds, 1, [gpu.mip(tex.sky, m)])], 1024 >> m, 512 >> m)
	for n in ["height", "sky", "blue_noise"]: RenderingServer.global_shader_parameter_set("g_" + n, shared(n))
	_wrapped.lights = Texture2DRD.new(); _wrapped.lights.texture_rd_rid = _light_tex
	RenderingServer.global_shader_parameter_set("g_lights", _wrapped.lights)

## After all modules exist: the light pass needs the shader chunks of the shadow map and the GI.
func start() -> void:
	_p.light = gpu.compute("res://core/shaders/light.wgsl", "main", { CONTACT = true }); _p.light_nc = gpu.compute("res://core/shaders/light.wgsl", "main", { CONTACT = false })
	_p.debug = gpu.compute(CoreChunks.DEBUG)
	_s.clear()
	events.on("camera:cut", func(_e): reset_history = true)
	running = true

func quit_game(code := 0) -> void:
	if _quitting: return
	_quitting = true
	running = false
	if view: view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if mod.has("audio") and mod.audio.has_method("stop_all"):
		var retiring: Array[WeakRef] = mod.audio.stop_all()
		# Drain outstanding playbacks on the mixer before their streams go away.
		if not Engine.get_write_movie_path().is_empty():
			# Movie Maker mixes alongside each rendered frame.
			for i in 3: await RenderingServer.frame_post_draw
		else:
			# The audio driver runs independently. Wait for its references to
			# retire, with a bound if a device is suspended or disconnected.
			var start := Time.get_ticks_msec()
			while Time.get_ticks_msec() - start < 400:
				await get_tree().process_frame
				if retiring.all(func(ref: WeakRef) -> bool: return ref.get_ref() == null): break
			await get_tree().process_frame
			if OS.is_stdout_verbose():
				print("Mixer stopped in ", Time.get_ticks_msec() - start, " ms, pending playbacks ",
					retiring.filter(func(ref: WeakRef) -> bool: return ref.get_ref() != null).size())
	get_tree().quit(code)

func _exit_tree() -> void:
	running = false
	for tex_ref: Texture2DRD in _wrapped.values(): tex_ref.texture_rd_rid = RID()
	if gpu: gpu.release()

class StageEffect extends CompositorEffect:
	var run: Callable
	func _render_callback(type: int, data: RenderData) -> void: run.call(type, data)

# ---- for the modules ----------------------------------------------------------------------------------

## Registers a pass. Returns a Dictionary: set .enabled = false to switch it off.
func add_pass(phase: String, name: String, fn: Callable, order := 0) -> Dictionary:
	var p := { name = name, fn = fn, order = order, enabled = true }
	_passes[phase].append(p)
	_passes[phase].sort_custom(func(a, b): return a.order < b.order)
	return p

## fn(width, height) runs now and after every change of the render size. (Re)create screen-sized textures and every bind group that uses one here.
func on_resize(fn: Callable) -> void:
	_resize_handlers.append(fn)
	fn.call(size.x, size.y)

## A shared texture as a Texture2D for spatial and canvas shaders. Stays valid when the size changes.
func shared(name: String) -> Texture2DRD:
	if not _wrapped.has(name): _wrapped[name] = Texture2DRD.new()
	if tex.has(name) and _wrapped[name].texture_rd_rid != tex[name]: _wrapped[name].texture_rd_rid = tex[name]
	return _wrapped[name]

## Lights, capsules and everything else that says "world metres" uses this: where the ground is right now under x, z.
func ground(x: float, z: float) -> float:
	return mod.dirt.ground_height(x, z) if mod.has("dirt") else Terrain.base_height(x, z)

# ---- frame --------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not running: return
	var t0 := Time.get_ticks_usec()
	time.real_dt = fixed_dt if fixed_dt > 0.0 else minf(delta, 1.0 / 15.0)
	time.real += time.real_dt
	var park: bool = menu_only and mod.game.state.phase == "title"
	if park != _world_parked:
		_world_parked = park
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED if park else SubViewport.UPDATE_ALWAYS
		screen.visible = not park
		timings.clear()
		reset_history = true
	if park:
		time.dt = 0.0
		mod.ui.update(0.0, time.real_dt)
		mod.audio.update(0.0, time.real_dt)
		perf.last_cpu = (Time.get_ticks_usec() - t0) / 1000.0
		perf.cpu = lerpf(perf.cpu, perf.last_cpu, 0.08)
		return
	time.frame += 1
	mod.game.update(0.0, time.real_dt)           # sets time.scale
	# See this frame's move and impact events before deciding to resize.
	mod.post.choose_scale()
	_resize()
	time.dt = time.real_dt * time.scale
	time.game += time.dt
	for n in ["fighters", "energy", "dirt", "particles", "arena", "vsm", "gi", "post", "ui", "audio"]:
		if mod.has(n): mod[n].update(time.dt, time.real_dt)
	lights.update(time.dt, time.game)
	capsules.update(time.dt)
	_read_timings()
	upload()
	_run("sim")
	gpu.mark("~")
	perf.last_cpu = (Time.get_ticks_usec() - t0) / 1000.0
	perf.cpu = lerpf(perf.cpu, perf.last_cpu, 0.08)

func _resize() -> void:
	var o := Vector2i(1280, 720)
	if _opts.has("size"): o = Vector2i(int(_opts.size.get_slice("x", 0)), int(_opts.size.get_slice("x", 1)))
	elif get_window(): o = get_window().size.max(Vector2i(16, 16))
	var k: float = minf(1.0, sqrt(quality.max_pixels / float(o.x * o.y))) * quality.render_scale * quality.auto_scale
	var s := Vector2i(maxi(16, roundi(o.x * k / 2.0) * 2), maxi(16, roundi(o.y * k / 2.0) * 2))
	if s == size and o == out_size: return
	var output_changed := o != out_size
	size = s; out_size = o
	view.size = s
	for n in ["lin_depth", "normal", "motion", "light0", "light1", "prev_color", "distortion"]:
		if tex.has(n): _wrapped.get_or_add(n, Texture2DRD.new()).texture_rd_rid = RID(); gpu.free_rid(tex[n])
	tex.lin_depth = gpu.texture("linear depth", { size = s, format = "r32float" })
	tex.normal = gpu.texture("normal", { size = s, format = "rgba16float" })
	tex.motion = gpu.texture("motion", { size = s, format = "rgba16float", usage = "sampled+storage+render" })
	tex.light0 = gpu.texture("light0", { size = s, format = "rgba16float" })
	tex.light1 = gpu.texture("light1", { size = s, format = "rgba16float" })
	tex.prev_color = gpu.texture("previous color", { size = s, format = "rgba16float", usage = "sampled+storage+render" })
	tex.distortion = gpu.texture("distortion", { size = s / 2, format = "rgba16float", usage = "sampled+render" })
	if output_changed:
		if tex.has("out"):
			_wrapped.out.texture_rd_rid = RID()
			gpu.free_rid(tex.out)
		tex.out = gpu.texture("out", { size = o, format = "rgba16float", usage = "sampled+storage+render" })
		screen.texture = shared("out")
	for n in ["motion", "prev_color", "light0", "light1"]: gpu.rd.texture_clear(tex[n], Color(0, 0, 0, 0), 0, 1, 0, 1)
	fb.distortion = gpu.framebuffer([tex.distortion])
	for n in ["light0", "light1"]: RenderingServer.global_shader_parameter_set("g_" + n, shared(n))
	_s.clear(); reset_history = true
	for fn in _resize_handlers: fn.call(s.x, s.y)

static func halton(i: int, b: int) -> float:
	var f := 1.0; var r := 0.0
	while i > 0: f /= b; r += f * (i % b); i /= b
	return r

func upload() -> void:
	# sub-pixel jitter (Halton 2, 3, 16 samples), given to Godot as a shifted frustum
	var k := (time.frame % 16) + 1 if toggles.taa else 0
	_prev_jitter = _jitter
	_jitter = Vector2((halton(k, 2) - 0.5) * 2.0 / size.x, (halton(k, 3) - 0.5) * 2.0 / size.y) if k else Vector2.ZERO
	var th := tan(deg_to_rad(camera.fov) * 0.5); var aspect := out_size.x / float(out_size.y)
	var fov := camera.fov
	camera.set_frustum(2.0 * NEAR * th, Vector2(-_jitter.x * NEAR * th * aspect, -_jitter.y * NEAR * th), NEAR, FAR)
	camera.fov = fov

	var cam := camera.global_transform.orthonormalized()
	var v := Projection(cam.affine_inverse())
	var nj := Projection(Vector4(1.0 / (th * aspect), 0, 0, 0), Vector4(0, 1.0 / th, 0, 0), Vector4(0, 0, NEAR / (FAR - NEAR), -1), Vector4(0, 0, FAR * NEAR / (FAR - NEAR), 0))
	var pj := nj; pj.z.x -= _jitter.x; pj.z.y -= _jitter.y
	var vp := pj * v; var vp_nj := nj * v
	_prev_vp = _next_vp; _prev_cam = _next_cam
	if reset_history or time.frame < 2: _prev_vp = vp_nj; _prev_cam = cam.origin
	_next_vp = vp_nj; _next_cam = cam.origin

	var f := PackedFloat32Array()
	for m: Projection in [v, pj, vp, vp.inverse(), vp_nj, _prev_vp, Projection(cam), pj.inverse()]:
		for c in [m.x, m.y, m.z, m.w]: f.append(c.x); f.append(c.y); f.append(c.z); f.append(c.w)
	var o := cam.origin; var s := sun; var a := sky_ambient; var A := fighter_aura[0]; var B := fighter_aura[1]
	f.append_array([o.x, o.y, o.z, NEAR, _prev_cam.x, _prev_cam.y, _prev_cam.z, FAR,
		size.x, size.y, 1.0 / size.x, 1.0 / size.y, out_size.x, out_size.y, 1.0 / out_size.x, 1.0 / out_size.y,
		_jitter.x, _jitter.y, _prev_jitter.x, _prev_jitter.y, time.game, time.dt, time.frame, time.real,
		s.dir.x, s.dir.y, s.dir.z, s.angular, s.color.x, s.color.y, s.color.z, exposure, a.x, a.y, a.z, time.scale,
		-FIELD_SIZE / 2.0, -FIELD_SIZE / 2.0, FIELD_SIZE, FIELD_RES, 0, 0, 0, 0,
		A.x, A.y, A.z, A.w, B.x, B.y, B.z, B.w, th, aspect, time.real_dt, quality.tier])
	var bytes := f.to_byte_array()
	bytes.encode_u32(672, lights.count); bytes.encode_u32(676, capsules.count); bytes.encode_u32(680, time.frame); bytes.encode_u32(684, debug_view)
	gpu.write(_ubo, bytes)
	if lights.count: gpu.write(_light_buf, lights.data.slice(0, lights.count * 12))
	if capsules.count: gpu.write(_cap_buf, capsules.data.slice(0, capsules.count * 20))
	gpu.rd.texture_update(_light_tex, 0, lights.data.to_byte_array())
	RenderingServer.global_shader_parameter_set("g_sun_dir", Vector4(s.dir.x, s.dir.y, s.dir.z, s.angular))
	RenderingServer.global_shader_parameter_set("g_sun_color", Vector4(s.color.x, s.color.y, s.color.z, exposure))
	RenderingServer.global_shader_parameter_set("g_sky_ambient", Vector4(a.x, a.y, a.z, 1))
	RenderingServer.global_shader_parameter_set("g_time", Vector4(time.game, time.dt, time.frame, time.real))
	RenderingServer.global_shader_parameter_set("g_light_count", lights.count)

func _run(phase: String) -> void:
	for p in _passes[phase]:
		if p.enabled: gpu.mark(p.name); p.fn.call()

func _run_in(phase: String, framebuffer: RID, clear: Variant = null) -> bool:
	var any: bool = _passes[phase].any(func(p): return p.enabled)
	if not any and clear == null: return false
	gpu.mark(phase)
	var l := gpu.begin(framebuffer, clear)
	for p in _passes[phase]:
		if p.enabled: p.fn.call(l, framebuffer)
	gpu.end()
	return any

func _stage(type: int, data: RenderData) -> void:
	if not running: return
	var rsb: RenderSceneBuffersRD = data.get_render_scene_buffers()
	if rsb == null or rsb.get_internal_size() != size: return
	match type:
		CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_OPAQUE: _pre_opaque(rsb)
		CompositorEffect.EFFECT_CALLBACK_TYPE_POST_OPAQUE:
			gpu.mark("opaque raw")
			if _run_in("opaque", fb.color):
				gpu.mark("core.linear"); gpu.dispatch_size(_p.linear, [_group("linear", _p.linear, [_depth_in, null, tex.lin_depth])], size.x, size.y)
			gpu.mark("~")
		CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT:
			_run_in("backdrop", fb.color)
			gpu.mark("godot.transparent")
		CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT: _post_transparent(rsb)

func _group(key: String, p: Gpu.Program, res: Array) -> RID:
	if not _s.has(key): _s[key] = gpu.bind(p, 1, res)
	return _s[key]

func _pre_opaque(rsb: RenderSceneBuffersRD) -> void:
	var c := rsb.get_color_texture(); var d := rsb.get_depth_texture(); var nr := rsb.get_texture(&"forward_clustered", &"normal_roughness")
	if c != _color_in or d != _depth_in or nr != _nr_in:
		_color_in = c; _depth_in = d; _nr_in = nr
		tex.color = c; tex.depth = d
		fb.color = gpu.framebuffer([c, d])
		for k in ["gbuffer", "linear", "motion"]: _s.erase(k)
	gpu.mark("core.gbuffer")
	gpu.dispatch_size(_p.gbuffer, [_group("gbuffer", _p.gbuffer, [d, nr, tex.lin_depth, tex.normal])], size.x, size.y)
	_run("shadow"); _run("gi"); _run("screen")
	casters.dirty.clear()
	gpu.mark("core.light")
	var p: Gpu.Program = _p.light if toggles.contact else _p.light_nc
	gpu.dispatch_size(p, [_group("light" if toggles.contact else "light_nc", p, [tex.normal, tex.lin_depth, tex.sky, tex.light0, tex.light1]), mod.vsm.bind(p, 2), mod.gi.bind(p, 3)], size.x, size.y)
	gpu.mark("godot.color")

func _post_transparent(rsb: RenderSceneBuffersRD) -> void:
	var v := rsb.get_velocity_texture()
	if v != _vel_in: _vel_in = v; _s.erase("motion")
	if v.is_valid():
		gpu.mark("core.motion")
		gpu.dispatch_size(_p.motion, [_group("motion", _p.motion, [v, tex.lin_depth, tex.motion])], size.x, size.y)
	if _passes.motion.any(func(q): return q.enabled):
		if _motion_key != [tex.motion, tex.depth]: _motion_key = [tex.motion, tex.depth]; fb.motion = gpu.framebuffer([tex.motion, tex.depth])
		_run_in("motion", fb.motion)
	_run_in("transparent", fb.color)
	_run_in("distortion", fb.distortion, Color(0, 0, 0, 0))
	mod.post.encode()
	if debug_view:
		gpu.mark("core.debug")
		gpu.dispatch_size(_p.debug, [_group("debug", _p.debug, [tex.normal, tex.lin_depth, tex.light0, tex.light1, tex.motion, tex.out]), mod.vsm.bind(_p.debug, 2)], out_size.x, out_size.y)
	reset_history = false
	gpu.mark("godot.end")

# ---- timing -------------------------------------------------------------------------------------------

## Milliseconds per pass of a frame that the GPU has finished (a few frames ago). Needs gpu.timing = true.
var timings := {}
func _read_timings() -> void:
	if not gpu.timing: return
	var rd := gpu.rd; var n := rd.get_captured_timestamps_count()
	timings = {}
	if n < 2: return
	var prev := rd.get_captured_timestamp_gpu_time(0)
	for i in n - 1:
		var next := rd.get_captured_timestamp_gpu_time(i + 1); var name := rd.get_captured_timestamp_name(i)
		if name.begins_with("vp_begin"):
			# The root canvas is timed separately when the performance overlay is open.
			name = "canvas" if name == "vp_begin_%d" % get_window().get_viewport_rid().get_id() else "godot.prepass"
		elif name.begins_with("vp_end"): name = "godot.window"
		if name != "~" and next >= prev: timings[name] = timings.get(name, 0.0) + (next - prev) / 1e6
		prev = next
