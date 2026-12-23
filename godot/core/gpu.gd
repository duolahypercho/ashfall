class_name Gpu extends RefCounted
## A thin layer over RenderingDevice, shaped like WebGPU, so the WGSL passes of the web version run here unchanged.
##
##   var p := gpu.compute("res://x/y.wgsl", "main")                 compiled once, cached in res://spv
##   var s := gpu.bind(p, 1, [buffer, texture, sampler])            array index = @binding; null = this shader does not use it
##   gpu.mark("x.y"); gpu.dispatch(p, [s], 16, 16)                  sets[0] is group 1. Group 0 (frame globals) is bound for you
##
## WGSL sources may use  #include <chunk>  #include <chunk 2>  #include "file.wgsl"  and  ${NAME}  (from `defines`).
## Everything here runs on the main thread, which is also the render thread (thread model "Safe").

const FORMATS := {
	"r8unorm": RenderingDevice.DATA_FORMAT_R8_UNORM, "rg8unorm": RenderingDevice.DATA_FORMAT_R8G8_UNORM, "rgba8unorm": RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM,
	"r16float": RenderingDevice.DATA_FORMAT_R16_SFLOAT, "rg16float": RenderingDevice.DATA_FORMAT_R16G16_SFLOAT, "rgba16float": RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
	"r32float": RenderingDevice.DATA_FORMAT_R32_SFLOAT, "rg32float": RenderingDevice.DATA_FORMAT_R32G32_SFLOAT, "rgba32float": RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT,
	"r32uint": RenderingDevice.DATA_FORMAT_R32_UINT, "r32sint": RenderingDevice.DATA_FORMAT_R32_SINT, "rg32uint": RenderingDevice.DATA_FORMAT_R32G32_UINT, "rgba32uint": RenderingDevice.DATA_FORMAT_R32G32B32A32_UINT,
	"rgba16uint": RenderingDevice.DATA_FORMAT_R16G16B16A16_UINT, "rgb10a2unorm": RenderingDevice.DATA_FORMAT_A2B10G10R10_UNORM_PACK32, "rg11b10ufloat": RenderingDevice.DATA_FORMAT_B10G11R11_UFLOAT_PACK32,
	"depth32float": RenderingDevice.DATA_FORMAT_D32_SFLOAT, "depth16unorm": RenderingDevice.DATA_FORMAT_D16_UNORM,
	# vertex attributes
	"float32": RenderingDevice.DATA_FORMAT_R32_SFLOAT, "float32x2": RenderingDevice.DATA_FORMAT_R32G32_SFLOAT, "float32x3": RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT, "float32x4": RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT,
	"uint16x4": RenderingDevice.DATA_FORMAT_R16G16B16A16_UINT, "unorm16x4": RenderingDevice.DATA_FORMAT_R16G16B16A16_UNORM, "uint32": RenderingDevice.DATA_FORMAT_R32_UINT, "uint32x4": RenderingDevice.DATA_FORMAT_R32G32B32A32_UINT
}
const KINDS := {
	"uniform": RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, "storage": RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, "sampler": RenderingDevice.UNIFORM_TYPE_SAMPLER,
	"texture": RenderingDevice.UNIFORM_TYPE_TEXTURE, "image": RenderingDevice.UNIFORM_TYPE_IMAGE
}
const CACHE := "res://spv/"
const TOOL := "res://tools/wgslc/bin/wgslc"

class Program extends RefCounted:
	var name := ""
	var shader := RID()
	var pipeline := RID()          # compute programs. Render programs build one per framebuffer format, see pipeline_for()
	var layout := {}               # group -> Array of { binding, name, kind, detail }
	var set0 := RID()              # group 0 for this shader
	var opts := {}
	var pipelines := {}
	var ok: bool:
		get: return shader.is_valid()
	func uses(group: int) -> bool: return layout.has(group)

var rd: RenderingDevice
# Own only roots created here. RenderingDevice retires dependent pipelines,
# bindings, framebuffer views and index arrays with their parents.
var _owned := {}

func _own(r: RID) -> RID:
	if r.is_valid(): _owned[r] = true
	return r

func release() -> void:
	for r: RID in _owned: rd.free_rid(r)
	_owned.clear()

var track_bindings := false
var uniform_builds := 0
var pipeline_builds := 0  # Godot's performance counters omit our direct RenderingDevice pipelines.
var samplers := {}
var chunks := {}                   # name -> String, or Callable(group: int) -> String
var frame_res: Array = []          # what group 0 binds, set by the core
var errors: Array[String] = []     # shader and binding failures. The test runner fails a run when this is not empty
var timing := false
var _marks := 0                     # this frame. The engine keeps 256; a hidden window would pile them up

func _init() -> void:
	rd = RenderingServer.get_rendering_device()
	RenderingServer.frame_post_draw.connect(func(): _marks = 0)
	samplers = { linear = sampler({ filter = "linear" }), repeat = sampler({ filter = "linear", mip = "linear", wrap = "repeat" }), point = sampler({}), trilinear = sampler({ filter = "linear", mip = "linear" }) }

func fail(msg: String) -> void:
	errors.append(msg)
	push_error(msg)

# ---- resources --------------------------------------------------------------------------------------

func sampler(o: Dictionary) -> RID:
	var s := RDSamplerState.new()
	var f := RenderingDevice.SAMPLER_FILTER_LINEAR if o.get("filter", "") == "linear" else RenderingDevice.SAMPLER_FILTER_NEAREST
	s.mag_filter = f; s.min_filter = f
	s.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR if o.get("mip", "") == "linear" else RenderingDevice.SAMPLER_FILTER_NEAREST
	var w: RenderingDevice.SamplerRepeatMode = { "repeat": RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT, "mirror": RenderingDevice.SAMPLER_REPEAT_MODE_MIRRORED_REPEAT, "border": RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_BORDER }.get(o.get("wrap", "clamp"), RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	s.repeat_u = w; s.repeat_v = w; s.repeat_w = w
	if o.has("aniso"): s.use_anisotropy = true; s.anisotropy_max = o.aniso
	if o.get("compare", "") != "":
		s.enable_compare = true
		s.compare_op = { "less": RenderingDevice.COMPARE_OP_LESS, "less-equal": RenderingDevice.COMPARE_OP_LESS_OR_EQUAL, "greater": RenderingDevice.COMPARE_OP_GREATER, "greater-equal": RenderingDevice.COMPARE_OP_GREATER_OR_EQUAL }[o.compare]
	return _own(rd.sampler_create(s))

## o: size [w, h] or [w, h, d], format, usage "sampled+storage+render", mips, layers, dim 2|3, data (level 0 bytes)
func texture(name: String, o: Dictionary) -> RID:
	var f := RDTextureFormat.new()
	var size: Array = [o.size.x, o.size.y] if o.size is Vector2i else o.size
	f.width = size[0]; f.height = size[1]
	f.format = FORMATS[o.get("format", "rgba16float")]
	f.mipmaps = o.get("mips", 1)
	if o.get("dim", 2) == 3: f.texture_type = RenderingDevice.TEXTURE_TYPE_3D; f.depth = size[2]
	elif o.get("layers", 1) > 1: f.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY; f.array_layers = o.layers
	var u: String = o.get("usage", "sampled+storage")
	var bits := RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	if "sampled" in u: bits |= RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	if "storage" in u: bits |= RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	if "render" in u: bits |= RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT if o.get("format", "").begins_with("depth") else RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT
	if o.get("format", "").begins_with("depth"): bits &= ~RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	f.usage_bits = bits
	var data: Array[PackedByteArray] = []
	if o.has("data"): data.append(o.data)
	var t := rd.texture_create(f, RDTextureView.new(), data)
	if not t.is_valid(): fail("texture %s failed" % name)
	else: rd.set_resource_name(t, name)
	return _own(t)

## One mip level (and layer) of a texture, for storage writes and as a render target.
func mip(tex: RID, level: int, layer := 0, dim := 2) -> RID:
	return rd.texture_create_shared_from_slice(RDTextureView.new(), tex, layer, level, 1, RenderingDevice.TEXTURE_SLICE_3D if dim == 3 else RenderingDevice.TEXTURE_SLICE_2D)

## data: byte count, or packed array. usage: storage (default) | indirect | uniform | vertex | index
func buffer(name: String, data: Variant, usage := "storage") -> RID:
	var bytes := PackedByteArray() if data is int else to_bytes(data)
	var size: int = data if data is int else bytes.size()
	size = (size + 15) & ~15
	if not bytes.is_empty(): bytes.resize(size)
	var b: RID
	match usage:
		"uniform": b = rd.uniform_buffer_create(size, bytes)
		"indirect": b = rd.storage_buffer_create(size, bytes, RenderingDevice.STORAGE_BUFFER_USAGE_DISPATCH_INDIRECT)
		"vertex": b = rd.vertex_buffer_create(size, bytes, RenderingDevice.BUFFER_CREATION_AS_STORAGE_BIT)
		"index": b = rd.index_buffer_create(size / 4, RenderingDevice.INDEX_BUFFER_FORMAT_UINT32, bytes, false, RenderingDevice.BUFFER_CREATION_AS_STORAGE_BIT)
		_: b = rd.storage_buffer_create(size, bytes)
	if not b.is_valid(): fail("buffer %s failed" % name)
	else:
		rd.set_resource_name(b, name)
		if data is int and usage != "vertex" and usage != "index": rd.buffer_clear(b, 0, size)
	return _own(b)

static func to_bytes(data: Variant) -> PackedByteArray:
	return data if data is PackedByteArray else data.to_byte_array()

func write(buf: RID, data: Variant, offset := 0) -> void:
	var b := to_bytes(data)
	if not b.is_empty(): rd.buffer_update(buf, offset, b.size(), b)

func free_rid(r: RID) -> void:
	if r.is_valid():
		_owned.erase(r)
		rd.free_rid(r)

func framebuffer(textures: Array) -> RID:
	var t: Array[RID] = []
	t.assign(textures)
	return rd.framebuffer_create(t)

# ---- programs ---------------------------------------------------------------------------------------

func chunk(name: String, source: Variant) -> void: chunks[name] = source

## Expands includes and ${defines}. `src` is a path, or WGSL text when it contains a newline.
func expand(src: String, defines := {}) -> String:
	var seen := {}
	var text := _expand(src if "\n" in src else _read(src), "" if "\n" in src else src.get_base_dir(), seen)
	for k in defines: text = text.replace("${%s}" % k, str(defines[k]))
	return text

func _read(path: String) -> String:
	if not FileAccess.file_exists(path): fail("missing shader " + path); return ""
	return FileAccess.get_file_as_string(path)

func _expand(text: String, dir: String, seen: Dictionary) -> String:
	if not "#include" in text: return text
	var out := PackedStringArray()
	for line in text.split("\n"):
		var l := line.strip_edges()
		if not l.begins_with("#include"): out.append(line); continue
		if "<" in l:
			var part := l.get_slice("<", 1).get_slice(">", 0).split(" ", false)
			if seen.has(part[0]): continue
			seen[part[0]] = true
			if not chunks.has(part[0]): fail("unknown shader chunk <%s>" % part[0]); continue
			var c: Variant = chunks[part[0]]
			out.append(_expand(c.call(int(part[1])) if c is Callable else c, dir, seen))
		else:
			var path := dir.path_join(l.get_slice("\"", 1)).simplify_path()
			if seen.has(path): continue
			seen[path] = true
			out.append(_expand(_read(path), path.get_base_dir(), seen))
	return "\n".join(out)

## WGSL to SPIR-V. Returns { entries by name } with `code` (PackedByteArray) added, or {} after an error.
func _compile(src: String, constants: Dictionary, defines: Dictionary) -> Dictionary:
	var text := expand(src, defines)
	var base := "inline" if "\n" in src else src.get_file().get_basename()
	var consts := PackedStringArray()
	for k in constants: consts.append("%s=%s" % [k, constants[k]])
	var key := "%s-%s" % [base, (text + "|" + ",".join(consts)).md5_text().left(14)]
	var prefix := CACHE + key
	if not FileAccess.file_exists(prefix + ".json"):
		DirAccess.make_dir_recursive_absolute(CACHE); DirAccess.make_dir_recursive_absolute("user://wgsl")
		var tmp := "user://wgsl/%s.wgsl" % key
		var f := FileAccess.open(tmp, FileAccess.WRITE); f.store_string(text); f.close()
		var out := []
		var args := PackedStringArray([ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(prefix)]); args.append_array(consts)
		if OS.execute(ProjectSettings.globalize_path(TOOL), args, out, true) != 0:
			fail("WGSL error in %s\n%s" % [src if not "\n" in src else base, "\n".join(out)]); return {}
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(prefix + ".json"))
	var entries := {}
	for e in info.entries:
		e.code = FileAccess.get_file_as_bytes("%s.%s.spv" % [prefix, e.name])
		entries[e.name] = e
	return entries

func shader(spirv: RDShaderSPIRV, label: String) -> RID:
	return _own(rd.shader_create_from_spirv(spirv, label))

func _program(label: String, stages: Array) -> Program:
	var p := Program.new(); p.name = label
	var sp := RDShaderSPIRV.new()
	for e in stages:
		match e.stage:
			"compute": sp.bytecode_compute = e.code
			"vertex": sp.bytecode_vertex = e.code
			"fragment": sp.bytecode_fragment = e.code
		for b in e.bindings:
			var g: Array = p.layout.get_or_add(int(b.set), [])
			if not g.any(func(x): return x.binding == int(b.binding)): g.append({ binding = int(b.binding), name = b.name, kind = b.kind, detail = b.detail })
	p.shader = shader(sp, label)
	if not p.shader.is_valid(): fail("shader %s was refused by the driver" % label); return p
	if p.uses(0) and not frame_res.is_empty(): p.set0 = bind(p, 0, frame_res)
	return p

func compute(src: String, entry := "main", constants := {}, defines := {}) -> Program:
	var e := _compile(src, constants, defines)
	if not e.has(entry):
		if not e.is_empty(): fail("%s has no entry point %s" % [src.get_file(), entry])
		return Program.new()
	var p := _program((src.get_file().get_basename() if not "\n" in src else "inline") + "." + entry, [e[entry]])
	if p.ok:
		p.pipeline = rd.compute_pipeline_create(p.shader)
		pipeline_builds += 1
	return p

## opts: blend "none"|"add"|"alpha"|"premul"|"max" (or an Array, one per target)
##       depth "none"|"test" (scene depth, read only)|"write" (scene depth)|"less" (own 0..1 depth, test and write)|"always" (write)
##       cull "none"|"front"|"back", front "ccw"|"cw", topology "triangles"|"strip"|"lines"|"points", bias [constant, slope, clamp], clamp
##       vertex: [{ location, format, stride, offset, binding, instance }]
func render(src: String, vs := "vs", fs := "fs", opts := {}, constants := {}, defines := {}) -> Program:
	var e := _compile(src, constants, defines)
	if e.is_empty(): return Program.new()
	for n in [vs, fs]:
		if n != "" and not e.has(n): fail("%s has no entry point %s" % [src.get_file(), n]); return Program.new()
	var p := _program((src.get_file().get_basename() if not "\n" in src else "inline") + "." + (fs if fs else vs), [e[vs], e[fs]] if fs else [e[vs]])
	p.opts = opts
	return p

func _blend(kind: Variant) -> RDPipelineColorBlendStateAttachment:
	if kind is RDPipelineColorBlendStateAttachment: return kind
	var b := RDPipelineColorBlendStateAttachment.new()
	if kind == "none": return b
	b.enable_blend = true
	var ONE := RenderingDevice.BLEND_FACTOR_ONE; var INV := RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
	b.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_ALPHA if kind == "alpha" else ONE
	b.dst_color_blend_factor = ONE if kind in ["add", "max"] else INV
	b.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ZERO if kind == "add" else ONE
	b.dst_alpha_blend_factor = ONE if kind in ["add", "max"] else INV
	if kind == "max": b.color_blend_op = RenderingDevice.BLEND_OP_MAXIMUM; b.alpha_blend_op = RenderingDevice.BLEND_OP_MAXIMUM
	return b

## The pipeline of a render program for this framebuffer (created on first use: draw everything once behind the loading screen).
func pipeline_for(p: Program, fb: RID) -> RID:
	var fmt := rd.framebuffer_get_format(fb)
	if p.pipelines.has(fmt): return p.pipelines[fmt]
	var o := p.opts
	var rs := RDPipelineRasterizationState.new()
	rs.cull_mode = { "front": RenderingDevice.POLYGON_CULL_FRONT, "back": RenderingDevice.POLYGON_CULL_BACK }.get(o.get("cull", "none"), RenderingDevice.POLYGON_CULL_DISABLED)
	rs.front_face = RenderingDevice.POLYGON_FRONT_FACE_CLOCKWISE if o.get("front", "ccw") == "cw" else RenderingDevice.POLYGON_FRONT_FACE_COUNTER_CLOCKWISE
	rs.enable_depth_clamp = o.get("clamp", false)
	if o.has("bias"): rs.depth_bias_enabled = true; rs.depth_bias_constant_factor = o.bias[0]; rs.depth_bias_slope_factor = o.bias[1]; rs.depth_bias_clamp = o.bias[2] if o.bias.size() > 2 else 0.0
	var ds := RDPipelineDepthStencilState.new()
	var d: String = o.get("depth", "none")
	ds.enable_depth_test = d != "none"
	ds.enable_depth_write = d in ["write", "less", "always"]
	ds.depth_compare_operator = { "less": RenderingDevice.COMPARE_OP_LESS_OR_EQUAL, "always": RenderingDevice.COMPARE_OP_ALWAYS }.get(d, RenderingDevice.COMPARE_OP_GREATER_OR_EQUAL)
	var bs := RDPipelineColorBlendState.new(); var at: Array[RDPipelineColorBlendStateAttachment] = []
	var kinds: Variant = o.get("blend", "none")
	for i in int(o.get("targets", 1 if p.name != "" and not o.get("depth_only", false) else 0)): at.append(_blend(kinds[i] if kinds is Array else kinds))
	bs.attachments = at
	var vf := -1
	if o.has("vertex"): vf = vertex_format(o.vertex)
	var prim: RenderingDevice.RenderPrimitive = { "strip": RenderingDevice.RENDER_PRIMITIVE_TRIANGLE_STRIPS, "lines": RenderingDevice.RENDER_PRIMITIVE_LINES, "points": RenderingDevice.RENDER_PRIMITIVE_POINTS }.get(o.get("topology", ""), RenderingDevice.RENDER_PRIMITIVE_TRIANGLES)
	var pipe := rd.render_pipeline_create(p.shader, fmt, vf, prim, rs, RDPipelineMultisampleState.new(), ds, bs)
	if not pipe.is_valid(): fail("render pipeline %s failed" % p.name)
	p.pipelines[fmt] = pipe
	pipeline_builds += 1
	return pipe

var _vertex_formats := {}
func vertex_format(attrs: Array) -> int:
	var key := str(attrs)
	if _vertex_formats.has(key): return _vertex_formats[key]
	var list: Array[RDVertexAttribute] = []
	for a in attrs:
		var v := RDVertexAttribute.new()
		v.location = a.location; v.format = FORMATS[a.format]; v.stride = a.stride; v.offset = a.get("offset", 0); v.binding = a.get("binding", list.size())
		if a.get("instance", false): v.frequency = RenderingDevice.VERTEX_FREQUENCY_INSTANCE
		list.append(v)
	_vertex_formats[key] = rd.vertex_format_create(list)
	return _vertex_formats[key]

# ---- binding and running ------------------------------------------------------------------------------

## A bind group. res[i] is the RID for @binding(i). Entries the shader does not use may be null. Keep the result: creating one per frame is slow.
## A group dies with the textures or buffers in it: rebuild groups that use screen textures in Core.on_resize().
func bind(p: Program, group: int, res: Array) -> RID:
	if not p.ok or not p.uses(group): return RID()
	var list: Array[RDUniform] = []
	for b in p.layout[group]:
		var r: Variant = res[b.binding] if b.binding < res.size() else null
		if r == null or not (r as RID).is_valid(): fail("%s: group %d binding %d (%s) has no resource" % [p.name, group, b.binding, b.name]); return RID()
		var u := RDUniform.new(); u.uniform_type = KINDS[b.kind]; u.binding = b.binding; u.add_id(r)
		list.append(u)
	var s := rd.uniform_set_create(list, p.shader, group)
	uniform_builds += 1
	if track_bindings: print("UNIFORM ", p.name, " ", group)
	if not s.is_valid(): fail("%s: bind group %d failed" % [p.name, group])
	return s

## Names the GPU time from here to the next mark.
func mark(label: String) -> void:
	if timing and _marks < 200: _marks += 1; rd.capture_timestamp(label)

func dispatch(p: Program, sets: Array = [], x := 1, y := 1, z := 1, push := PackedByteArray()) -> void:
	if not p.pipeline.is_valid(): return
	var l := rd.compute_list_begin()
	_bind_compute(l, p, sets, push)
	rd.compute_list_dispatch(l, x, y, z)
	rd.compute_list_end()

## One thread per pixel of a w x h image with 8 x 8 groups.
func dispatch_size(p: Program, sets: Array, w: int, h: int, group := 8, push := PackedByteArray()) -> void:
	dispatch(p, sets, ceili(w / float(group)), ceili(h / float(group)), 1, push)

func dispatch_indirect(p: Program, sets: Array, args: RID, offset := 0, push := PackedByteArray()) -> void:
	if not p.pipeline.is_valid(): return
	var l := rd.compute_list_begin()
	_bind_compute(l, p, sets, push)
	rd.compute_list_dispatch_indirect(l, args, offset)
	rd.compute_list_end()

func _bind_compute(l: int, p: Program, sets: Array, push: PackedByteArray) -> void:
	rd.compute_list_bind_compute_pipeline(l, p.pipeline)
	if p.set0.is_valid(): rd.compute_list_bind_uniform_set(l, p.set0, 0)
	for i in sets.size():
		if sets[i] != null and (sets[i] as RID).is_valid(): rd.compute_list_bind_uniform_set(l, sets[i], i + 1)
	if not push.is_empty(): rd.compute_list_set_push_constant(l, push, push.size())

## Opens a render pass. clear: null keeps the color; otherwise one Color or an Array of them. depth: null keeps it, otherwise the clear value.
func begin(fb: RID, clear: Variant = null, depth: Variant = null, region := Rect2()) -> int:
	var flags := 0; var colors := PackedColorArray()
	if clear != null: flags |= RenderingDevice.DRAW_CLEAR_COLOR_ALL; colors = PackedColorArray(clear if clear is Array else [clear])
	if depth != null: flags |= RenderingDevice.DRAW_CLEAR_DEPTH
	return rd.draw_list_begin(fb, flags, colors, depth if depth != null else 1.0, 0, region)

func use(l: int, p: Program, fb: RID, sets: Array = [], push := PackedByteArray()) -> bool:
	if not p.ok: return false
	var pipe := pipeline_for(p, fb)
	if not pipe.is_valid(): return false
	rd.draw_list_bind_render_pipeline(l, pipe)
	if p.set0.is_valid(): rd.draw_list_bind_uniform_set(l, p.set0, 0)
	for i in sets.size():
		if sets[i] != null and (sets[i] as RID).is_valid(): rd.draw_list_bind_uniform_set(l, sets[i], i + 1)
	if not push.is_empty(): rd.draw_list_set_push_constant(l, push, push.size())
	return true

func draw(l: int, p: Program, fb: RID, sets: Array, vertices := 3, instances := 1, push := PackedByteArray()) -> void:
	if use(l, p, fb, sets, push): rd.draw_list_draw(l, false, instances, vertices)

func draw_indirect(l: int, p: Program, fb: RID, sets: Array, args: RID, offset := 0, push := PackedByteArray()) -> void:
	if use(l, p, fb, sets, push): rd.draw_list_draw_indirect(l, false, args, offset)

func end() -> void: rd.draw_list_end()

## Fullscreen pass into a framebuffer. The vertex shader is fsTriangle(vertex_index).
func blit(p: Program, fb: RID, sets: Array, clear: Variant = null, push := PackedByteArray()) -> void:
	var l := begin(fb, clear)
	draw(l, p, fb, sets, 3, 1, push)
	end()
