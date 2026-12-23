extends RefCounted
## The ten ultimates, the double ultimate, the second arena and the map that breaks. Cues are written in game ticks of a
## part (game/ultdata.gd) and follow the scene's own clock, so hitstop and slow motion cannot pull sound and picture apart.

const ULT_OF := { raiken = "tenrai", enma = "jigoku", gozan = "daisango", kuroha = "yamiyo", seiran = "tenpu", hisame = "zettai", wukong = "seiten", lingyu = "houou", hitman = "shuen", jackpot = "allin" }

## ult -> part -> [[tick, sound, options]]
const CUES := {
	tenrai = { charge = [[0, "u_tenrai_charge"]], ult2 = [[2, "u_tenrai_rise"]], ult3 = [[0, "u_tenrai_sky"]], ultEnd = [[2, "u_tenrai_roll"]] },
	jigoku = { charge = [[0, "u_jigoku_charge"]], ultIn = [[12, "u_jigoku_grip"]], ult1 = [[46, "u_jigoku_growl"]], ult3 = [[18, "u_jigoku_swing"]], ult4 = [[2, "u_jigoku_leap"]] },
	daisango = { charge = [[0, "u_dai_charge"]], ult2 = [[32, "u_dai_swing"]] },
	yamiyo = { charge = [[0, "u_yami_charge"]], ult3 = [[2, "u_yami_dive"]] },
	tenpu = { charge = [[4, "u_tenpu_snap"]], ultEnd = [[6, "u_tenpu_snap", { gain = 0.7 }]] },
	zettai = { charge = [[0, "u_zet_charge"]], ult1 = [[30, "u_zet_breath"], [68, "u_zet_breath", { rate = 0.85 }]], ult2 = [[2, "u_zet_breath"]], ult3 = [[8, "u_zet_wipe"]], ultEnd = [[10, "u_zet_plant"]] },
	seiten = { charge = [[0, "u_sei_charge"]], ultIn = [[6, "u_sei_tail"]], ult1 = [[4, "u_sei_tail"]], ult3 = [[26, "u_sei_swing"]], ultEnd = [[20, "u_sei_bite"]] },
	houou = { charge = [[0, "u_hou_charge"]] },
	shuen = { charge = [[0, "u_shu_cock"]], ultIn = [[4, "u_shu_draw"]], ult1 = [[44, "u_shu_draw", { rate = 0.85 }]], ult2 = [[15, "u_shu_cock"]], ult3 = [[4, "u_shu_cock"], [52, "u_shu_casings"]],
		ult4 = [[10, "u_shu_cock", { rate = 0.7 }]], ultEnd = [[4, "u_jigoku_fire", { gain = 0.5 }], [12, "u_shu_tie"]] },
	allin = { charge = [[0, "u_all_charge"]], ult1 = [[0, "u_all_wheels"], [30, "u_all_wheels", { rate = 1.2 }]], ult4 = [[16, "reel_stop", { rate = 0.9 }], [24, "reel_stop"], [32, "reel_stop", { rate = 1.12 }]], ultEnd = [[4, "reel_win", { gain = 0.7 }]] },
	dual = { dualMeet = [[10, "dual_meet"]], dualLand = [[30, "dual_land"]] }
}
## ult -> ult:fx name -> [sound, options]; "" = the picture's moment is heard through a cue, a hit or the silence itself
const FX := {
	tenrai = { vanish = ["u_tenrai_vanish"], dash = ["u_tenrai_snap"] },
	jigoku = { throw_up = ["u_jigoku_throw"], flames = ["u_jigoku_fire"] },
	daisango = { stone_hands = ["u_dai_hands"], walls_rise = ["u_dai_rise"], walls_clap = ["u_dai_clap"], pillar_rise = ["u_dai_rise", { rate = 1.15 }], pillar_swing = ["u_dai_hit"], slab = ["u_dai_rise", { rate = 0.8 }], slab_land = ["u_dai_slab"], moss = ["u_dai_settle"] },
	yamiyo = { dark = [""], clone = ["u_yami_feather"], wings = ["u_yami_wings"], feathers = ["u_yami_settle"] },
	tenpu = { gust = ["u_tenpu_gust"], tornado = [""], air_collapse = ["u_tenpu_clap", { prio = 7.0, jitter = 0.0 }] },
	zettai = { snow = ["u_zet_snow"], cut = ["u_zet_cut", { jitter = 0.0 }], ice_burst = ["u_zet_burst", { prio = 6.0 }] },
	seiten = { clones = ["clone_spawn"], staff_grow = ["u_sei_grow"], staff_pillar = ["u_sei_pillar"], staff_slam = ["u_sei_slam", { prio = 6.0 }] },
	houou = { orbs_orbit = ["u_hou_orbit"], swords_ring = ["u_hou_ring"], sword_fall = ["u_hou_sword"], sword_return = ["u_hou_sheath"] },
	shuen = { shot = [""], rocket = ["u_shu_bazooka", { prio = 6.0 }], explosion = ["boom_rocket", { prio = 6.0 }] },
	allin = { chair_roll = ["u_all_wheels"], keys = ["u_all_keys"], desk_slam = ["desk_slam", { prio = 4.0 }], slot_machine = [""], slot_land = ["u_all_machine", { prio = 6.0 }], coins = ["u_all_coins"] }
}
## what a strike of the scene sounds like on top of the blow: ult -> part ("*" any other) -> sound
const STRIKES := {
	"tenrai": { "ultIn": "u_tenrai_snap", "ult2": "hit_vajra" },
	"jigoku": { "ult1": "u_jigoku_butt", "ult3": "u_jigoku_iron", "ult4": "u_jigoku_crash" },
	"yamiyo": { "ult3": "u_yami_strike", "*": "u_yami_blade" },
	"tenpu": { "ult1": "u_tenpu_fan", "ult2": "u_tenpu_fan", "ultIn": "u_tenpu_fan" },
	"seiten": { "*": "u_sei_knock" },
	"houou": { "ultIn": "u_hou_bowl", "ult1": "u_hou_bowl", "ult3": "u_hou_flick" },
	"shuen": { "ultIn": "u_shu_slash", "ult1": "u_shu_slash" },
	"allin": { "ult1": "hit_chair", "ult2": "u_all_keyboard" }
}
## how far the music and the ambience step back for a whole scene
const MOOD := { "yamiyo": [0.02, 0.05], "zettai": [0.04, 0.05], "tenpu": [0.4, 0.35], "shuen": [0.5, 0.7], "*": [0.45, 0.6] }
const MATERIAL := { "lantern": "glass", "torii": "wood", "crystal": "crystal" }

var dual := false
var stage := 0
var beats := {}                      # f (or "dual") -> { ult, part, t (ticks), next }
var _a: Node
var _r: RefCounted
var _hits := {}
var _howl := -1.0                    # ticks since the tornado began, < 0 when there is none
var _press := -1.0
var _map_at := { brk = {}, lnd = {} }

func _init(audio: Node, reactions: RefCounted) -> void:
	_a = audio; _r = reactions

func clear() -> void:
	dual = false; beats.clear(); _hits.clear(); _howl = -1.0; _press = -1.0
	_a.set_mood(1.0, 1.0)

func _play(name: String, pos: Variant, o := {}) -> void:
	if name == "": return
	var q := o.duplicate(); q.pos = pos; q.prio = q.get("prio", 3.5)
	_a.play(name, q)

# ---- ultimates --------------------------------------------------------------------------------------------

func beat(e: Dictionary) -> void:
	var ult: String = e.get("ult", "")
	if not CUES.has(ult): return                 # a super: its cut-in sting and its shots are its sound
	var part: String = e.get("beat", "")
	var key: Variant = "dual" if ult == "dual" else e.get("f", 0)
	beats[key] = { ult = ult, part = part, t = 0.0, next = 0, f = e.get("f", 0), pos = e.get("pos") }
	_hits[key] = 0
	if part == "charge":
		var m: Array = MOOD.get(ult, MOOD["*"])
		_a.set_mood(m[0], m[1])
	match part:
		"dualCharge": _a.set_mood(0.6, 0.5)
		"dualLock":
			_a.loop("press", "dual_press", { pos = e.get("pos"), gain = 0.25, rate = 0.8, fade = 0.3 }); _press = 0.0
		"dualBreak": _stop_press()
		"dualLand": _a.stop_loop("fall", 0.35)
	_cues(beats[key])

func fx(e: Dictionary) -> void:
	var ult: String = e.get("ult", ""); var name: String = e.get("name", "")
	if name == "map":
		# what keeps burning or cooling after it: a quiet crackle that fades
		if ult in ["jigoku", "shuen", "tenrai"]: _r.ember(e.pos, 24.0)
		return
	var row: Array = FX.get(ult, {}).get(name, [])
	if row.is_empty(): return
	var o: Dictionary = row[1] if row.size() > 1 else {}
	_play(row[0], e.get("pos"), o)
	match "%s/%s" % [ult, name]:
		"shuen/shot":
			var rifle: bool = beats.get(e.f, {}).get("part", "") == "ult3"
			_play("u_shu_burst" if rifle else "u_shu_pistol", e.get("from"), { jitter = 0.02 })
			if not rifle: _play("u_shu_casings", e.get("from"), { delay = 0.3, prio = 1.0 })
		"tenpu/tornado":
			_howl = 0.0; _a.loop("howl", "u_tenpu_howl", { pos = e.get("pos"), gain = 0.15, rate = 0.75, fade = 0.4 })
		"tenpu/air_collapse":
			# the howl stops dead at the clap, and nothing comes back until the scene is over
			_howl = -1.0; _a.stop_loop("howl", 0.012); _a.set_mood(0.02, 0.05)
		"allin/slot_machine": _a.loop("slot", "reel_spin", { pos = e.get("pos"), gain = 1.0, fade = 0.05 })
		"allin/slot_land": _a.stop_loop("slot", 0.02)

## The character of a strike that lands during a scene. Returns false when the hit is not part of one.
func hit(e: Dictionary) -> bool:
	if e.get("kind", "") != "super": return false
	var id: String = _r._id(e.attacker)
	var ult: String = ULT_OF[id]
	if e.get("move", "") != ult: return false
	if dual: return true                          # the lock's damage lands with the breaking glass, which is its sound
	var part: String = beats.get(e.attacker, {}).get("part", "")
	var table: Dictionary = STRIKES.get(ult, {})
	var name: String = table.get(part, table.get("*", ""))
	var n: int = _hits.get(e.attacker, 0)
	_hits[e.attacker] = n + 1
	var o := { prio = 4.0 }
	if name == "u_hou_bowl": o.rate = 1.0 + 0.085 * n; o.jitter = 0.0
	_play(name, e.pos, o)
	if ult == "seiten" and n % 2 == 1: _play("u_sei_tail", e.pos, { delay = 0.05 })
	return true

# ---- the double ultimate and the two arenas ----------------------------------------------------------------

func dual_start(_e: Dictionary) -> void:
	dual = true
	_play("dual_start", null, { prio = 7.0, jitter = 0.0 })

func dual_result(e: Dictionary) -> void:
	_stop_press()
	_play("dual_result", null, { prio = 7.0, rate = 0.85 if e.get("winner", -1) < 0 else 1.0 })

func _stop_press() -> void:
	_press = -1.0; _a.stop_loop("press", 0.08)

func stage_break(e: Dictionary) -> void:
	_stop_press()
	_a.set_mood(0.25, 0.25)
	_play("glass_sky", e.get("pos"), { prio = 8.0, jitter = 0.0 })

func stage_enter(e: Dictionary) -> void:
	var to: int = e.get("stage", 0)
	var fighting := dual
	stage = to
	if fighting:
		# the moment of silence in the white, then the wind of the fall
		_a.stop_world()
		_a.hush(0.55)
		_a.loop("fall", "fall_wind", { bus = &"Amb", gain = 0.8, fade = 0.6, delay = 0.55 })
		_a.set_mood(0.3, 1.0)
	_a.set_stage_sound(to)

func super_end() -> void:
	_howl = -1.0; _a.stop_loop("howl", 0.05); _a.stop_loop("slot", 0.05)
	_stop_press(); _a.stop_loop("fall", 0.3)
	beats.clear(); dual = false
	_a.set_mood(1.0, 1.0)

# ---- the map that breaks -----------------------------------------------------------------------------------

## Thirty pieces must stay a handful of sounds: a short gap per material, a cap on how many ring at once, and the more
## there already are the quieter the next one.
func _debris(prefix: String, e: Dictionary, gap: float, cap: int, gain: float, prio: float) -> void:
	var material: String = MATERIAL.get(e.get("kind", ""), "stone")
	var now: float = _a.now()
	if now - float(_map_at[prefix].get(material, -1.0)) < gap: return
	var busy: int = _a.count(prefix + "_")
	if busy >= cap: return
	_map_at[prefix][material] = now
	var size: float = e.get("size", 0.5)
	var name := "%s_%s" % [prefix, material]
	_a.play(name, { pos = e.get("pos"), prio = prio, jitter = 0.09, rate = clampf(1.22 - size * 0.18, 0.72, 1.3), gain = gain * clampf(0.55 + size * 0.3, 0.4, 1.15) / (1.0 + busy * 0.22) })

func world_break(e: Dictionary) -> void:
	_debris("brk", e, 0.09, 5, 1.0, 1.4)
	match e.get("kind", ""):
		"torii": _r.ember(e.pos, 18.0)
		"fissure": _r.ember(e.pos, 6.0)

func world_land(e: Dictionary) -> void:
	_debris("lnd", e, 0.07, 4, clampf(float(e.get("speed", 4.0)) / 8.0, 0.35, 1.0), 0.4)

# ---- per frame ---------------------------------------------------------------------------------------------

func _cues(b: Dictionary) -> void:
	var list: Array = CUES[b.ult].get(b.part, [])
	while b.next < list.size() and b.t >= float(list[b.next][0]):
		var c: Array = list[b.next]; b.next += 1
		_play(c[1], b.pos, c[2] if c.size() > 2 else {})

func update(real_dt: float) -> void:
	if beats.is_empty() and _howl < 0.0: return
	var game: Variant = Core.mod.get("game")
	var cine: Variant = game.sim.cine if game != null and game.get("sim") != null else null
	var step := real_dt * 60.0 * Core.time.scale
	for key: Variant in beats:
		var b: Dictionary = beats[key]
		if cine != null and cine.part_name() == b.part and (key is String) == cine.dual: b.t = float(cine.pt)
		else: b.t += step
		_cues(b)
	if _howl >= 0.0:
		_howl += step
		var k := clampf(_howl / 110.0, 0.0, 1.0)
		_a.move("howl", null, 0.15 + 0.95 * k, 0.75 + 0.75 * k)
	if _press >= 0.0:
		_press += step
		var k := clampf(_press / 130.0, 0.0, 1.0)
		_a.move("press", null, 0.25 + 0.85 * k, 0.8 + 0.55 * k)
