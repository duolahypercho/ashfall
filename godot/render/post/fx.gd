extends RefCounted
## The anime screen language: a small state machine that the composite pass reads once per frame.
## Everything runs on real time, so it behaves the same at any frame rate and during hitstop or slow motion.

const IMPACT_POWER := 0.55          # jabs and crosses never get a drawn frame
const IMPACT_GAP := 1.2             # seconds between drawn frames, except the one an ultimate earns
const FLASH_LIMIT := 3              # full-screen flashes (drawn frames, flashes, exposure jumps) in any one second
const SAME_FLASH := 0.1             # events this close together are one flash to the eye

class Pulse extends RefCounted:
	var amount := 0.0
	var age := 0.0
	var dur := 1.0
	var fresh := false
	var center: Variant = null
	var color := Vector3.ZERO
	func env() -> float:
		var t := age / dur
		return 0.0 if t >= 1.0 else amount * (1.0 - t) * (1.0 - t)
	# a new pulse replaces the running one only if it is at least as strong as what is left of it
	func start(a: float, seconds: float, c: Variant = null) -> bool:
		if absf(a) < absf(env()): return false
		amount = a; dur = maxf(1e-3, seconds); age = 0.0; fresh = true; center = c
		return true
	func step(dt: float) -> void:
		if fresh: fresh = false
		else: age += dt

var _chroma := Pulse.new(); var _radial := Pulse.new(); var _flash := Pulse.new(); var _lines := Pulse.new(); var _desat := Pulse.new(); var _expo := Pulse.new(); var _vig := Pulse.new()
var _hush := 0.0                     # seconds left in which nothing white and no exposure jump may start (change of place)
var quiet := 0.0                     # 0..1, eased: post lowers its bloom while the arena's light owns the picture
var _impact_age := 0.0; var _impact_fresh := false; var _impact_frames := 0; var _impact_pos := Vector3.ZERO
var _impact_color := Vector3.ONE; var _impact_colored := false; var _impact_seed := 0; var _impact_since := 10.0
var _letter_target := 0.0; var _letter := 0.0; var _focus_target := 0.0; var _focus_amt := 0.0; var _focus_pos := Vector3.ZERO
var _clock := 0.0                    # real seconds, for the flash limit
var flashes: Array[float] = []       # when the last full-screen flashes started (read by the tests)
var intensity := 1.0                 # photosensitivity: scales flashes, drawn frames and lens pulses

func _may_flash() -> bool:
	while not flashes.is_empty() and _clock - flashes[0] >= 1.0: flashes.pop_front()
	if not flashes.is_empty() and _clock - flashes[-1] < SAME_FLASH: return true
	if flashes.size() >= FLASH_LIMIT: return false
	flashes.append(_clock)
	return true

func clock() -> float: return _clock

## No drawn frame, flash, exposure jump or radial zoom for this long, and what is running ends now.
func hush(seconds: float) -> void:
	_hush = seconds
	_impact_frames = 0
	for p: Pulse in [_flash, _expo, _radial]: p.amount = 0.0; p.age = 0.0

## o: { pos: Vector3, power: 0..1, style: "mono" | Vector3 colour | player index, full: three drawings and no minimum gap (ultimates) }
func impact_frame(o: Dictionary) -> bool:
	var power: float = o.get("power", 1.0)
	var full: bool = o.get("full", false)
	if _hush > 0.0 or power < IMPACT_POWER or (not full and _impact_since < IMPACT_GAP) or intensity <= 0.0 or not _may_flash(): return false
	_impact_frames = 3 if full else 2
	_impact_age = 0.0; _impact_fresh = true; _impact_since = 0.0
	_impact_pos = o.get("pos", Vector3(0, 1.2, 0))
	_impact_seed = (_impact_seed + 7) % 97
	var style: Variant = o.get("style", "mono")
	_impact_colored = style is Vector3 or style is int or style is float
	if style is Vector3: _impact_color = style
	elif _impact_colored: _impact_color = Palette.of(int(style)).main
	return true

func speed_lines(amount: float, seconds: float, center: Variant = null) -> void: _lines.start(amount, seconds, center)
func radial_blur(amount: float, seconds: float, center: Variant = null) -> void:
	if _hush <= 0.0: _radial.start(amount, seconds, center)
func vignette(amount: float, seconds: float) -> void: _vig.start(amount, seconds)
func chroma(amount: float, seconds: float) -> void: _chroma.start(amount, seconds)
func flash(rgb: Vector3, amount: float, seconds: float) -> void:
	if _hush > 0.0 or amount < _flash.env() or (amount > 0.15 and not _may_flash()): return
	if _flash.start(amount, seconds): _flash.color = rgb
func letterbox(on: bool) -> void: _letter_target = 1.0 if on else 0.0
func desaturate(amount: float, seconds: float) -> void: _desat.start(amount, seconds)
func exposure_kick(ev: float, seconds: float) -> void:
	if _hush > 0.0 or (ev > 0.2 and not _may_flash()): return
	_expo.start(ev, seconds)
func focus(pos: Variant, amount: float) -> void:
	_focus_target = 0.0 if pos == null else amount
	if pos != null: _focus_pos = pos

func reset() -> void:
	for p: Pulse in [_chroma, _radial, _flash, _lines, _desat, _expo, _vig]: p.amount = 0.0; p.age = 0.0
	_impact_frames = 0; _letter_target = 0.0; _focus_target = 0.0; _letter = 0.0; _focus_amt = 0.0; _hush = 0.0

func update(real_dt: float) -> void:
	_clock += real_dt
	for p: Pulse in [_chroma, _radial, _flash, _lines, _desat, _expo, _vig]: p.step(real_dt)
	_hush = maxf(0.0, _hush - real_dt)
	quiet = move_toward(quiet, 1.0 if _hush > 0.0 else 0.0, real_dt * 6.0)
	if _impact_fresh: _impact_fresh = false
	else: _impact_age += real_dt
	_impact_since += real_dt
	_letter += (_letter_target - _letter) * (1.0 - exp(-real_dt * 9.0))
	_focus_amt += (_focus_target - _focus_amt) * (1.0 - exp(-real_dt * 6.0))
	if absf(_letter - _letter_target) < 0.002: _letter = _letter_target

## Which drawing of the running impact frame is on screen: -1 none, 0 ink on paper, 1 inverted, 2 two colour.
func impact_drawing() -> int:
	var n := int(floor(_impact_age * 60.0 + 0.05))
	if n >= _impact_frames or intensity <= 0.0: return -1
	# one change of polarity at most per drawing sequence: alternating them would be a strobe of its own
	var kind := 0
	if _impact_colored: kind = 1 if n == 0 else 2
	else: kind = 1 if n == 0 else 0
	return 0 if kind == 1 and intensity < 0.75 else kind       # no inverted picture when effects are turned down

func _uv(pos: Variant) -> Vector2:
	var cam := Core.camera
	if pos == null or cam.is_position_behind(pos): return Vector2(0.5, 0.5)
	var uv := cam.unproject_position(pos) / Vector2(Core.view.size)
	return uv.clamp(Vector2(-0.3, -0.3), Vector2(1.3, 1.3))        # far off screen: keep it near the frame

## Writes chroma..focus into the composite uniform (vec4 2..7) and returns the exposure multiplier.
func write(f: PackedFloat32Array) -> float:
	var on: bool = Core.toggles.screen_fx
	var k := maxf(0.0, intensity) if on else 0.0
	var uv := _uv(_radial.center)
	f[8] = _chroma.env() * k; f[9] = _radial.env() * k; f[10] = uv.x; f[11] = uv.y
	# a flash is one bright frame and a fast tail
	var fl := _flash.env() * maxf(0.0, 1.0 - _flash.age / _flash.dur) * k
	f[12] = _flash.color.x * fl; f[13] = _flash.color.y * fl; f[14] = _flash.color.z * fl
	f[15] = minf(1.0, _desat.env()) * minf(1.0, k)
	# speed lines hold, then thin out; a new drawing every 1/12 s (on twos)
	var lt := _lines.age / _lines.dur
	uv = _uv(_lines.center)
	f[16] = 0.0 if lt >= 1.0 else _lines.amount * (1.0 - maxf(0.0, lt - 0.55) / 0.45) * minf(1.0, k)
	f[17] = int(floor(_clock * 12.0 + 1e-3)) % 1024; f[18] = uv.x; f[19] = uv.y
	var kind := impact_drawing() if on else -1
	uv = _uv(_impact_pos)
	f[20] = minf(1.0, k) if kind >= 0 else 0.0; f[21] = maxi(0, kind); f[22] = uv.x; f[23] = uv.y
	f[24] = _impact_color.x; f[25] = _impact_color.y; f[26] = _impact_color.z; f[27] = _impact_seed + int(floor(_impact_age * 60.0 + 0.05)) * 3
	var cam := Core.camera.global_transform
	f[28] = _focus_amt * minf(1.0, k); f[29] = (_focus_pos - cam.origin).dot(-cam.basis.z)
	f[30] = _letter if on else 0.0
	var vt := _vig.age / _vig.dur      # eases in and out, so it reads as light falling away, not a switch
	f[31] = 0.0 if vt >= 1.0 else _vig.amount * smoothstep(0.0, 0.15, vt) * (1.0 - smoothstep(0.55, 1.0, vt)) * minf(1.0, k)
	return pow(2.0, _expo.env() * minf(1.0, k))
