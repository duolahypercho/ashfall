extends GameModule
## Sound and music. bank/ and cues/ are baked offline. The mix handles buses, a limited pool of
## voices, loops, ducking, slow-motion pitch and the layered battle music. What plays when is in reactions.gd.
##
##   PanL3..PanR3 -> World (low-pass in slow motion, muted by pause) -> SFX -> Mix -> Master
##   Amb -> SFX      UI and Announcer -> Mix      Music (focus low-pass, duck) -> Mix
##
## Test runs (run= / script= on the command line) mute Master unless sound=1 is given: the mix stays measurable on Mix.

const Reactions := preload("reactions.gd")
const Score := preload("score.gd")
const CUES := "res://audio/cues/"
const SIGNALS := ["count3", "count2", "count1", "chain1", "chain2", "chain3", "chain4", "danger",
	"vo_three", "vo_two", "vo_one", "vo_fight", "vo_ko", "vo_perfect", "taiko", "bronze"]

const DIR := "res://audio/bank/"
const VOICES := 32
const LOOP_VOICES := 24             # Includes ambience and tails from the last attack.
const MUSIC_GAIN := 0.62
const CEILING_DB := -1.1
const PANS := 7
## Anchor gains from calm to last stand. score.gd crossfades between columns.
const LAYERS := {
	drumA = [0.6, 0.0, 0.0, 0.0], drumB = [0.0, 0.95, 0.0, 0.0], drumC = [0.0, 0.0, 1.0, 0.0], drumD = [0.0, 0.0, 0.0, 1.1],
	perc = [0.0, 0.6, 0.9, 1.1], accent = [0.0, 0.0, 0.9, 1.1], osti = [0.0, 0.0, 0.0, 1.1],
	bassA = [0.45, 0.95, 0.0, 0.0], bassB = [0.0, 0.0, 1.0, 0.0], bassC = [0.0, 0.0, 0.0, 1.1],
	lead = [0.6, 0.85, 1.0, 1.05], double = [0.0, 0.0, 1.0, 1.05], pad = [1.0, 0.55, 0.7, 1.0],
	rush = [0.0, 0.0, 0.08, 0.96]
}

var volume := { volume = 0.9, music = 1.0, sfx = 1.0, announcer = 1.0 }
var muted := false
var score := Score.new()
var level := 0                        # nearest music arrangement, 0..3
var stats := { started = 0, stolen = 0, rejected = 0, peak = 0, loop_peak = 0, loop_rejected = 0, missing = [] }
var cpu_ms := 0.0

var prepared_effects := 0
var sounds := {}                      # name -> { streams: Array[AudioStream], loop: bool }
var music: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _stems: Array[String] = []
var _gains: Array[float] = []
var _voices: Array[Dictionary] = []
var _spare_loops: Array[Dictionary] = []
var _loops := {}                      # key -> voice
var _pending: Array[Dictionary] = []
var _last := {}                       # name -> [time, variation]
var _clock := 0.0
var _rate := 1.0
var _duck := { depth = 1.0, until = 0.0, rel = 0.18, v = 1.0 }
var _hush_until := 0.0
var _focus := { hz = 20000.0, gain = 1.0 }
var _world := 1.0
var _reactions: RefCounted
var _rng := RandomNumberGenerator.new()
var _mood := { music = 1.0, amb = 1.0 }
var _mood_v := { music = 1.0, amb = 1.0 }
var stage := 0
var trace: Variant = null             # tests: an Array that receives [clock, name] of everything started

## Loops that belong to the place, not to the fight: a reset leaves them.
const AMBIENT: Array[String] = ["wind", "rumble", "amb_hollow", "amb_magma"]

func setup() -> void:
	_rng.seed = 7
	var testing := false; var sound := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("run=") or a.begins_with("script="): testing = true
		if a == "sound=1": sound = true
	_build_buses()
	AudioServer.set_bus_mute(0, testing and not sound)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "manifest.json"))
	# Opening a Vorbis decoder during a hit or charge costs up to a
	# millisecond. Keep short effects as PCM and stream only the long score.
	var samples := {}
	var cache := CUES + "impacts.res"
	if ResourceLoader.exists(cache):
		var bank: Resource = load(cache)
		if bank: samples = bank.get_meta("samples", {})
	for name: String in manifest.sounds:
		var s: Dictionary = manifest.sounds[name]
		var streams: Array[AudioStream] = []
		for file: String in s.files:
			# An artist can replace a source and audition it without rebaking.
			var path := DIR + file
			if not s.loop and samples.has(file) and (not FileAccess.file_exists(path) or FileAccess.get_sha256(path) == samples[file][0]):
				streams.append(samples[file][1])
				prepared_effects += 1
			else:
				streams.append(_load(path, s.loop))
		sounds[name] = { streams = streams, loop = s.loop }
	for name: String in SIGNALS:
		sounds[name] = { streams = [_load(CUES + name + ".wav", false)], loop = false }
	_sync = AudioStreamSynchronized.new()
	_stems.assign(manifest.stems.keys())
	_stems.append("rush")
	_sync.stream_count = _stems.size()
	for i in _stems.size():
		var path: String = CUES + "rush.ogg" if _stems[i] == "rush" else DIR + manifest.stems[_stems[i]]
		_sync.set_sync_stream(i, _load(path, true))
		_gains.append(LAYERS[_stems[i]][level])
		_sync.set_sync_stream_volume(i, _db(_gains[i]))
	music = AudioStreamPlayer.new(); music.stream = _sync; music.bus = &"Music"; add_child(music)
	for i in VOICES:
		var p := AudioStreamPlayer.new(); add_child(p)
		_voices.append(_free_voice(p))
	for i in LOOP_VOICES:
		var p := AudioStreamPlayer.new(); add_child(p)
		_spare_loops.append(_free_voice(p))

func ready_late() -> void:
	_reactions = Reactions.new()
	_reactions.install(self)
	music.play()
	_ambience(2.5)

func _ambience(fade: float) -> void:
	if stage == 0:
		loop("wind", "wind", { bus = &"Amb", gain = 0.2, fade = fade })
		loop("rumble", "rumble", { bus = &"Amb", gain = 0.34, fade = fade * 1.6 })
	else:
		loop("amb_hollow", "amb_hollow", { bus = &"Amb", gain = 0.5, fade = fade })
		loop("amb_magma", "amb_magma", { bus = &"Amb", gain = 0.45, fade = fade })

## 0 the caldera (wind, far eruptions), 1 THE HOLLOW (a deep wide drone over magma).
func set_stage_sound(to: int) -> void:
	if to == stage: return
	stage = to
	for key in AMBIENT: stop_loop(key, 0.4)
	_ambience(1.8)

## How far music and ambience stand back while a scene has the stage (1 = not at all).
func set_mood(music_gain: float, amb_gain: float) -> void:
	_mood.music = music_gain; _mood.amb = amb_gain

## Voices now sounding whose name starts with `prefix`.
func count(prefix: String) -> int: return _voices.filter(func(v): return v.busy and v.name.begins_with(prefix)).size()

func _load(path: String, looped: bool) -> AudioStream:
	var s: AudioStream
	# read the file itself (no import needed); an exported build only has the imported resource
	if not FileAccess.file_exists(path): s = load(path)
	elif path.ends_with(".ogg"): s = AudioStreamOggVorbis.load_from_file(path)
	else: s = AudioStreamWAV.load_from_file(path, { "compress/mode": 0 })
	if looped:
		if s is AudioStreamOggVorbis: s.loop = true
		elif s is AudioStreamWAV:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD; s.loop_begin = 0; s.loop_end = roundi(s.get_length() * s.mix_rate)
	return s

# ---- buses --------------------------------------------------------------------------------------------

func _bus(name: StringName, send: StringName, effect: AudioEffect = null) -> int:
	var i := AudioServer.get_bus_index(name)
	if i >= 0: return i
	i = AudioServer.bus_count
	AudioServer.add_bus(i); AudioServer.set_bus_name(i, name); AudioServer.set_bus_send(i, send)
	if effect: AudioServer.add_bus_effect(i, effect)
	return i

func _lowpass() -> AudioEffectLowPassFilter:
	var f := AudioEffectLowPassFilter.new(); f.cutoff_hz = 20500.0; f.resonance = 0.5
	return f

func _build_buses() -> void:
	var limiter := AudioEffectHardLimiter.new(); limiter.ceiling_db = CEILING_DB; limiter.release = 0.18
	_bus(&"Mix", &"Master", limiter)
	_bus(&"SFX", &"Mix")
	_bus(&"World", &"SFX", _lowpass())
	for i in PANS:
		var pan := AudioEffectPanner.new(); pan.pan = (i - PANS / 2) / float(PANS / 2) * 0.85
		_bus(StringName("Pan%d" % i), &"World", pan)
	_bus(&"Amb", &"SFX")
	_bus(&"UI", &"Mix")
	_bus(&"Announcer", &"Mix")
	_bus(&"Music", &"Mix", _lowpass())

func _set_bus(name: StringName, gain: float) -> void: AudioServer.set_bus_volume_db(AudioServer.get_bus_index(name), _db(gain))
func _cutoff(name: StringName) -> AudioEffectLowPassFilter: return AudioServer.get_bus_effect(AudioServer.get_bus_index(name), 0)
static func _db(gain: float) -> float: return linear_to_db(maxf(gain, 0.0001))

# ---- voices -------------------------------------------------------------------------------------------

func _free_voice(p: AudioStreamPlayer) -> Dictionary: return { player = p, name = "", prio = 0.0, start = 0.0, base = 1.0, gain = 1.0, world = false, ui = false, busy = false, fade = 0.0, fade_rate = 0.0 }

## Where a point of the world sits in the stereo field, plus a gentle loss with distance. Returns [bus, gain].
func place(pos: Variant) -> Array:
	var cam := Core.camera
	if pos == null or cam == null: return [StringName("Pan%d" % (PANS / 2)), 1.0]
	var t := cam.global_transform
	var d: Vector3 = (pos as Vector3) - t.origin
	var aspect := Core.out_size.x / maxf(1.0, Core.out_size.y)
	var half := maxf(1.5, absf(d.dot(-t.basis.z))) * tan(deg_to_rad(cam.fov) * 0.5) * aspect
	var pan := clampf(d.dot(t.basis.x) / half * 0.75, -0.85, 0.85)
	return [StringName("Pan%d" % (roundi(pan / 0.85 * (PANS / 2)) + PANS / 2)), 1.0 / (1.0 + maxf(0.0, d.length() - 8.0) * 0.035)]

## One-shot. o: pos, gain, rate, bus ("UI" plays outside the world), prio, jitter, delay. Returns false if unknown, limited or outranked.
func play(name: String, o := {}) -> bool:
	if o.get("delay", 0.0) > 0.0:
		var q := o.duplicate(); q.erase("delay")
		_pending.append({ at = _clock + o.delay, name = name, o = q })
		return true
	var s: Variant = sounds.get(name)
	if s == null:
		if not stats.missing.has(name): stats.missing.append(name); push_warning("audio: no sound called " + name)
		return false
	var last: Array = _last.get(name, [-1.0, -1])
	if _clock - last[0] < 0.02: stats.rejected += 1; return false
	var prio: float = o.get("prio", 1.0)
	var v := _take(prio)
	if v.is_empty(): stats.rejected += 1; return false
	var n: int = s.streams.size()
	var i := _rng.randi_range(0, n - 1)
	if n > 1 and i == last[1]: i = (i + 1) % n
	_last[name] = [_clock, i]
	var jitter: float = o.get("jitter", 0.04)
	var ui: bool = o.get("bus", &"") == &"UI"
	var bus: StringName = o.get("bus", &"")
	var direct := bus == &"SFX" or bus == &"Announcer"
	var place_of := place(o.get("pos"))
	var p: AudioStreamPlayer = v.player
	v.name = name; v.prio = prio; v.start = _clock; v.busy = true; v.fade = 0.0; v.fade_rate = 0.0
	v.ui = ui; v.world = not ui and not direct
	v.base = float(o.get("rate", 1.0)) * (1.0 + _rng.randf_range(-jitter, jitter))
	v.gain = float(o.get("gain", 1.0)) * (1.0 + _rng.randf_range(-jitter, jitter) * 2.0) * float(place_of[1])
	p.stream = s.streams[i]
	p.stream_paused = false
	p.bus = place_of[0] if v.world else bus
	p.volume_db = _db(v.gain)
	p.pitch_scale = maxf(0.05, v.base * (_rate if v.world else 1.0))
	p.play()
	if trace != null: trace.append([_clock, name])
	stats.started += 1
	stats.peak = maxi(stats.peak, voices_busy())
	return true

func _take(prio: float) -> Dictionary:
	var worst := {}
	for v in _voices:
		if not v.busy: return v
		if worst.is_empty() or v.prio < worst.prio or (v.prio == worst.prio and v.start < worst.start): worst = v
	if worst.prio > prio: return {}
	stats.stolen += 1
	worst.player.stop()
	return worst

func voices_busy() -> int:
	var n := 0
	for v in _voices:
		if v.busy: n += 1
	return n

func _return_loop(v: Dictionary) -> void:
	v.player.stop()
	v.busy = false
	_spare_loops.append(v)

## Reuse a fading tail first if the next skill overlaps a full pool.
func _take_loop() -> Dictionary:
	if _spare_loops.is_empty():
		if _dying.is_empty():
			stats.loop_rejected += 1
			return {}
		var quiet := 0
		for i in range(1, _dying.size()):
			if _dying[i].gain * _dying[i].fade < _dying[quiet].gain * _dying[quiet].fade: quiet = i
		_return_loop(_dying.pop_at(quiet))
	var v: Dictionary = _spare_loops.pop_back()
	stats.loop_peak = maxi(stats.loop_peak, LOOP_VOICES - _spare_loops.size())
	return v

## Looping sound under `key`. A key that is already running stays as it is. o: pos, gain, rate, bus, fade.
func loop(key: String, name: String, o := {}) -> void:
	if o.get("delay", 0.0) > 0.0:
		var q := o.duplicate(); q.erase("delay")
		_pending.append({ at = _clock + o.delay, name = name, o = q, key = key })
		return
	if _loops.has(key) or not sounds.has(name): return
	var v := _take_loop()
	if v.is_empty(): return
	var p: AudioStreamPlayer = v.player
	var bus: StringName = o.get("bus", &"")
	var place_of := place(o.get("pos"))
	v.name = name; v.busy = true; v.gain = o.get("gain", 1.0); v.base = o.get("rate", 1.0); v.world = bus == &""
	p.stream = sounds[name].streams[0]
	p.bus = place_of[0] if v.world else bus
	v.fade = 0.0; v.fade_rate = 1.0 / maxf(0.01, o.get("fade", 0.05))
	p.volume_db = -80.0
	p.pitch_scale = maxf(0.05, v.base * (_rate if v.world else 1.0))
	# loops of one kind must not start in phase
	p.play(0.0 if bus == &"Amb" else _rng.randf() * p.stream.get_length())
	_loops[key] = v
	if trace != null: trace.append([_clock, name])

## Follows a running loop: where it is, how loud, what pitch.
func move(key: String, pos: Variant, gain: float, rate := -1.0) -> void:
	var v: Variant = _loops.get(key)
	if v == null: return
	var place_of := place(pos)
	if v.player.bus != place_of[0]: v.player.bus = place_of[0]
	v.gain = gain * float(place_of[1])
	if rate > 0.0: v.base = rate; v.player.pitch_scale = maxf(0.05, rate * _rate)

func stop_loop(key: String, fade := 0.12) -> void:
	_pending = _pending.filter(func(p): return p.get("key", "") != key)
	var v: Variant = _loops.get(key)
	if v == null: return
	_loops.erase(key)
	v.fade_rate = -1.0 / maxf(0.01, fade); v.key = key
	_dying.append(v)

var _dying: Array[Dictionary] = []

func has_loop(key: String) -> bool: return _loops.has(key)
func loop_keys() -> Array: return _loops.keys()

## Ends every world sound and loop. The interface, the ambience and the music go on.
func stop_world() -> void:
	_pending = _pending.filter(func(p): return p.o.get("bus", &"") == &"UI")
	for v in _voices:
		if v.busy and not v.ui: v.player.stop(); v.busy = false
	for key: String in _loops.keys():
		if not AMBIENT.has(key): _return_loop(_loops[key]); _loops.erase(key)
	for v in _dying: _return_loop(v)
	_dying.clear()
	_duck.depth = 1.0; _duck.until = 0.0; _duck.rel = 0.1
	_hush_until = 0.0

# ---- mix ----------------------------------------------------------------------------------------------

## Pulls music and ambience down to `depth` for `length` seconds, then lets them back with time constant `rel`.
## A deeper duck in progress is never made shallower by a later, weaker one.
func duck(depth: float, length: float, rel := 0.18) -> void:
	if _clock < _duck.until and depth > _duck.depth: return
	_duck.depth = depth; _duck.until = _clock + length; _duck.rel = rel

## The moment of silence before a blast.
func hush(length: float) -> void: _hush_until = _clock + length

func set_volume(key: String, value: float) -> void:
	if volume.has(key): volume[key] = clampf(value, 0.0, 1.0)

func mute(on := true) -> void: muted = on

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_M and not (event.ctrl_pressed or event.meta_pressed or event.alt_pressed): mute(not muted)

func _score(state: Dictionary, dt: float) -> void:
	var before := score.intensity
	if score.advance(state, dt):
		play("danger", { gain = 0.48, jitter = 0.0, prio = 4.0 })
	if before == score.intensity: return
	level = roundi(score.intensity)
	for i in _stems.size():
		var want := score.gain(LAYERS[_stems[i]])
		if absf(want - _gains[i]) < 0.0005 and want > 0.0: continue
		if want == _gains[i]: continue
		_gains[i] = want
		_sync.set_sync_stream_volume(i, _db(want))

func update(_dt: float, real_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_clock += real_dt
	var state: Dictionary = Core.mod.game.state if Core.mod.has("game") else {}
	var paused: bool = state.get("paused", false)
	var title: bool = state.get("phase", "") == "title"

	for i in range(_pending.size() - 1, -1, -1):
		if paused and _pending[i].o.get("bus", &"") != &"UI":
			_pending[i].at += real_dt
			continue
		if _pending[i].at <= _clock:
			var q: Dictionary = _pending[i]; _pending.remove_at(i)
			if q.has("key"): loop(q.key, q.name, q.o)
			else: play(q.name, q.o)

	# slow motion pitches every world sound down with the game clock
	var scale := 1.0 if paused else Core.time.scale
	var rate := 0.55 + 0.45 * clampf(scale, 0.0, 1.0)
	if absf(rate - _rate) > 0.01:
		_rate = rate
		for v in _voices:
			if v.busy and v.world: v.player.pitch_scale = v.base * rate
		for v: Dictionary in _loops.values():
			if v.world: v.player.pitch_scale = v.base * rate
	for v in _voices:
		if not v.busy: continue
		if not v.world and not v.ui:
			if v.player.stream_paused != paused: v.player.stream_paused = paused
			if paused: continue
		if not v.player.playing: v.busy = false
	for v: Dictionary in _loops.values():
		v.fade = minf(1.0, v.fade + v.fade_rate * real_dt)
		v.player.volume_db = _db(v.gain * v.fade)
	for i in range(_dying.size() - 1, -1, -1):
		var v: Dictionary = _dying[i]
		v.fade += v.fade_rate * real_dt
		if v.fade <= 0.0: _return_loop(v); _dying.remove_at(i)
		else: v.player.volume_db = _db(v.gain * v.fade)

	_reactions.update(real_dt)

	var held: bool = _clock < _duck.until
	_duck.v = lerpf(_duck.v, _duck.depth if held else 1.0, 1.0 - exp(-real_dt / (0.012 if held else _duck.rel)))
	var frozen: bool = _reactions.hitstop_until > _clock
	var in_super: bool = _reactions.focus_until > _clock
	var hz := 500.0 if paused else (650.0 if frozen else (1100.0 if in_super else 20500.0))
	var gain := 0.5 if paused else (0.7 if frozen else (0.6 if in_super else 1.0))
	var k := 1.0 - exp(-real_dt / (0.008 if hz < _focus.hz else 0.09))
	_focus.hz = lerpf(_focus.hz, hz, k); _focus.gain = lerpf(_focus.gain, gain, 1.0 - exp(-real_dt / 0.03))
	_world = lerpf(_world, 0.0 if paused else (0.55 if title else 1.0), 1.0 - exp(-real_dt / 0.03))
	_cutoff(&"Music").cutoff_hz = _focus.hz
	_cutoff(&"World").cutoff_hz = 20500.0 if scale >= 0.99 else 800.0 * pow(25.0, clampf(scale, 0.0, 1.0))
	var hush_gain := 0.001 if _clock < _hush_until else 1.0
	_set_bus(&"Mix", 0.0 if muted else volume.volume * hush_gain)
	_set_bus(&"SFX", volume.sfx)
	_set_bus(&"Announcer", volume.announcer)
	_set_bus(&"World", _world)
	for m: String in _mood: _mood_v[m] = lerpf(_mood_v[m], _mood[m], 1.0 - exp(-real_dt / 0.08))
	_set_bus(&"Amb", _duck.v * _mood_v.amb * (0.35 if paused else 1.0))
	_set_bus(&"Music", MUSIC_GAIN * volume.music * _duck.v * _focus.gain * _mood_v.music)

	_score(state, real_dt)
	cpu_ms = lerpf(cpu_ms, (Time.get_ticks_usec() - t0) / 1000.0, 0.08)

func now() -> float: return _clock

## Return weak references so shutdown can check that the mixer released
## the playbacks without holding them alive on the game thread.
func stop_all() -> Array[WeakRef]:
	var pending: Array[WeakRef] = []
	_pending.clear()
	for player in get_children():
		if player is AudioStreamPlayer:
			if player.has_stream_playback(): pending.append(weakref(player.get_stream_playback()))
			player.stop()
			player.stream = null
	return pending

func _exit_tree() -> void:
	stop_all()
