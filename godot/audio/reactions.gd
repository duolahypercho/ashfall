extends RefCounted
## Core.events -> sound. Every event of core/events.gd is either handled here or listed in SILENT with the reason
## (audio/test.gd checks that). The same holds for every phase of the "signature" event.

const Scenes := preload("scenes.gd")
const R := preload("res://game/roster.gd")

const EVENTS: Array[String] = [
	"guardbreak", "ult:fx", "dual:start", "dual:result", "stage:break", "stage:enter", "world:break", "world:land",
	"match:intro", "round:start", "round:count", "round:fight", "round:end", "match:end", "match:reset",
	"move:start", "move:active", "hit", "block", "whiff", "clash",
	"footstep", "jump", "land", "dash", "backdash", "airdash", "teleport", "teleport:mark", "knockdown", "groundbounce", "wallbounce", "slide",
	"charge:start", "charge:stop", "powerup", "projectile:spawn", "projectile:hit", "projectile:end", "beam:charge", "beam:start", "beam:hit", "beam:end",
	"super:start", "super:beat", "super:end", "signature", "hitstop", "ui:confirm", "ui:move", "setting"
]
const SILENT := {
	"stage:switch": "an internal scenery swap covered by the break and arrival sounds",
	"move:end": "the swing was heard when the blow became active; recovering makes no sound",
	"slowmo": "heard as pitch and low-pass that follow Core.time.scale every frame",
	"camera:cut": "a picture event (temporal history), nothing happens in the world",
	"shake": "camera only; whatever causes it has its own sound"
}
## id/phase -> sound, for the phases that are a single one-shot
const SIGNATURE := {
	"cancel/flash": "cancel", "cancel/dash": "airdash", "cancel/pursuit": "airdash", "escape/burst": "escape", "escape/substitute": "substitute",
	"sidestep/start": "sidestep", "armor/absorb": "armor", "burn/tick": "burn_tick",
	"wall/raise": "wall_raise", "wall/hit": "wall_hit", "wall/break": "wall_break", "wall/crumble": "wall_crumble",
	"clone/spawn": "clone_spawn", "clone/strike": "clone_strike", "clone/pop": "clone_pop",
	"tornado/lift": "tornado_lift", "tornado/return": "tornado_return", "icefield/end": "ice_end",
	"stance/start": "stance_start", "stance/catch": "stance_catch", "extend/start": "extend",
	"orbs/hang": "orb_hang", "orbs/return": "orb_return", "orbs/broken": "orb_broken",
	"laser/aim": "laser_aim", "laser/fire": "laser_fire", "reload/start": "reload", "reload/done": "reload_done",
	"reels/stop1": "reel_stop", "reels/stop2": "reel_stop", "reels/stop3": "reel_stop", "reels/heal": "reel_heal", "reels/dud": "reel_dud",
	"slam/grab": "grab", "slam/hit": "desk_slam", "slam/mark": "desk_mark", "slam/coins_mark": "coins_mark"
}
## phases that start or end a loop, or branch on the payload (see _signature)
const SIGNATURE_SPECIAL: Array[String] = ["burn/start", "burn/end", "icefield/start", "reels/start", "reels/result"]
const SIGNATURE_SILENT := {
	"stance/end": "the stance just relaxes; catching a blow has its own sound",
	"extend/end": "the staff is back before the extension sound has died",
	"laser/end": "the aiming line disappears; the shots have been heard",
	"tornado/spawn": "the projectile:spawn of the tornado is its sound"
}

const SWING := { "light": "swingLight", "medium": "swingMedium", "special": "swingMedium", "heavy": "swingHeavy", "super": "swingHeavy", "ultimate": "swingHeavy", "throw": "swingHeavy" }
const HUMS: Array[String] = ["orb", "spear", "tornado", "jade", "rocket"]
## beam family (0 electric, 1 fire) and its pitch, per fighter
const BEAM := { raiken = [0, 1.0], enma = [1, 1.0], gozan = [1, 0.8], kuroha = [0, 0.8], seiran = [0, 0.92], hisame = [0, 1.25], wukong = [1, 1.2], lingyu = [0, 1.15], hitman = [1, 0.9], jackpot = [1, 1.1] }
const VOICE_RATE := { raiken = 1.06, enma = 0.86, gozan = 0.78, kuroha = 1.1, seiran = 1.16, hisame = 1.0, wukong = 1.2, lingyu = 1.14, hitman = 0.98, jackpot = 1.3 }

var hitstop_until := 0.0
var focus_until := 0.0
var _a: Node                               # audio.gd
var _kind := ["light", "light"]
var _shots := {}                           # id -> projectile Dictionary
var _beams := {}
var _charging := {}                        # f -> start time
var _timed := {}                           # loop key -> end time
var scenes: RefCounted
var _clip := ["", ""]
var _move := ["", ""]
var _supers := 0
var _clash_at := -1.0

func install(audio: Node) -> void:
	_a = audio
	scenes = Scenes.new(audio, self)
	for name in EVENTS:
		var handler := Callable(self, "_on_" + name.replace(":", "_"))
		assert(handler.is_valid(), "no handler for " + name)
		Core.events.on(name, handler)

func _id(f: int) -> String: return Core.fighter_ids[clampi(f, 0, 1)]

func _pos(f: int) -> Variant:
	var fighters: Variant = Core.mod.get("fighters")
	return fighters.views[f].position + Vector3(0, 1.0, 0) if fighters != null and f >= 0 and f < fighters.views.size() else null

func _attract() -> float: return 0.55 if Core.mod.has("game") and Core.mod.game.state.get("phase", "") == "title" else 1.0

func _at(name: String, pos: Variant, o := {}) -> void:
	o.pos = pos
	_a.play(name, o)

func _sting(name: String, o := {}) -> void:
	o.prio = o.get("prio", 4.0); o.jitter = o.get("jitter", 0.012); o.gain = float(o.get("gain", 1.0)) * _attract()
	_a.play(name, o)

func clear() -> void:
	_a.stop_world()
	_next_chime = 0.0
	_shots.clear(); _beams.clear(); _charging.clear(); _timed.clear()
	scenes.clear()
	_supers = 0; focus_until = 0.0; hitstop_until = 0.0

# ---- moves and contact ----------------------------------------------------------------------------------

func _on_move_start(e: Dictionary) -> void:
	_kind[e.f] = e.get("kind", "light"); _move[e.f] = e.get("move", ""); _clip[e.f] = e.get("clip", e.get("move", ""))

## What is in the hand (or is the hand) when fighter f's move lands, "" for a bare limb. The event says which limb; where
## it does not, the roster does (game/roster.gd STRIKES, DESIGN_MOVES.md section 3).
func weapon_of(f: int, move: String, limb := "") -> String:
	var id := _id(f)
	var close: bool = _move[f] == move and (_clip[f] as String).ends_with("C")
	if limb == "":
		var row: Variant = R.STRIKES[id].get(_clip[f] if _move[f] == move else move, R.STRIKES[id].get(move))
		limb = row[0] if row != null else ("footR" if move in ["roundhouse", "sweep", "axekick", "airKick"] else "handR")
	var held := limb.begins_with("weapon")
	var hand := held or limb.begins_with("hand")
	match id:
		"raiken": return "vajra" if held else ""
		"enma": return "club" if held else ""
		"gozan": return "maul" if held else "stone"
		"kuroha": return "blade" if hand else ""
		"seiran": return "fan" if hand else ""
		"hisame": return ("shaft" if close else "naginata") if held else ""
		"wukong": return "staff" if held else ""
		"lingyu": return "jian" if held else ""
		"hitman":
			if not held: return ""
			if move in ["jab", "cross"]: return "knife" if close else "butt"
			return "butt" if move == "heavy" else "knife"
		"jackpot": return ("chair" if move == "heavy" else "keyboard") if held else ""
	return ""

func _on_move_active(e: Dictionary) -> void:
	var id := _id(e.f); var kind: String = _kind[e.f]; var limb: String = e.get("limb", "")
	var name: String = SWING.get(kind, "swingMedium")
	var rate: float = 1.0 + (VOICE_RATE[id] - 1.0) * 0.6
	var weapon := weapon_of(e.f, e.get("move", ""), limb)
	if weapon != "":
		name = "swing_" + ("staff" if weapon == "shaft" else weapon)
		rate = 1.0
	elif limb.begins_with("hand") and id == "lingyu": name = "swing_ribbon"
	elif limb.begins_with("hand") and id == "kuroha": name = "swing_wing"
	_at(name, _pos(e.f), { rate = rate, prio = 1.0 })

const CHAIN := {3: "chain1", 5: "chain2", 8: "chain3", 12: "chain4"}
var _next_chime := 0.0

func _on_hit(e: Dictionary) -> void:
	var power: float = e.get("power", 0.3); var kind: String = e.get("kind", "light")
	var tier := "hitLight" if power < 0.3 else ("hitMedium" if power < 0.55 else ("hitHeavy" if power < 0.86 else "hitSuper"))
	_at(tier, e.pos, { gain = 0.9 + 0.15 * power, rate = 1.06 - 0.1 * power, prio = 2.0 + power })
	if e.get("counter", false): _at("counter", e.pos, { prio = 3.0 })
	var combo := int(e.get("combo", 0))
	if CHAIN.has(combo) and _a.now() >= _next_chime and _attract() == 1.0:
		# Keep the contact transient clear. Don't pile several chimes on a beam.
		_sting(CHAIN[combo], { delay = 0.045, gain = 0.65, jitter = 0.0, prio = 3.8 })
		_next_chime = _a.now() + 0.17
	if scenes.hit(e): pass
	else:
		# a weapon is heard as itself; without one the bigger blows carry a trace of the attacker's element
		var move: String = e.get("move", "")
		var weapon := weapon_of(e.attacker, move, e.get("limb", "")) if kind in ["light", "medium", "heavy"] or move in ["extend", "counter"] else ""
		if weapon != "": _at("hit_" + weapon, e.pos, { gain = 0.7 + 0.5 * power, prio = 2.2 + power })
		elif kind in ["special", "super", "heavy"]: _at("zap_" + _id(e.attacker), e.pos, { delay = 0.008, gain = 0.5 + 0.5 * power, prio = 1.5 })
		# the stock smash ends in one pistol shot
		if weapon == "butt" and move == "heavy": _at("hit_pistol", e.pos, { delay = 0.11, prio = 2.5 })
	if power >= 0.35: _a.duck(1.0 - 0.6 * power, 0.05 + 0.3 * power, 0.12 + 0.25 * power)

func _on_block(e: Dictionary) -> void:
	var heavy: bool = e.get("power", 0.3) > 0.45
	_at("blockHeavy" if heavy else "blockLight", e.pos, { prio = 2.5 })
	var f: int = e.get("attacker", 0)
	var weapon := weapon_of(f, _move[f]) if e.get("kind", "") in ["light", "medium", "heavy"] else ""
	if weapon != "": _at("hit_" + weapon, e.pos, { gain = 0.3, rate = 1.12, prio = 1.8 })
	if heavy: _a.duck(0.65, 0.1)

func _on_guardbreak(e: Dictionary) -> void:
	_at("guardbreak", e.pos, { prio = 3.5 }); _a.duck(0.5, 0.3)

func _on_whiff(e: Dictionary) -> void: _at("whiff", e.pos, { rate = VOICE_RATE[_id(e.f)], prio = 0.6 })

func _on_clash(e: Dictionary) -> void:
	# a beam struggle repeats this about eight times a second: between its start and its end a smaller, brighter spark of it
	var now: float = _a.now()
	var again: bool = e.get("hold", now - _clash_at < 0.3)
	_clash_at = now
	var power: float = e.get("power", 0.7)
	_at("clash", e.pos, { gain = 0.35 if again else 0.6 + 0.45 * power, rate = 1.25 if again else 1.0, prio = 1.5 if again else 3.0 })
	_a.duck(1.0 - 0.55 * power, 0.25, 0.3)

# ---- movement -------------------------------------------------------------------------------------------

func _on_footstep(e: Dictionary) -> void:
	if scenes.beats.get(e.f, {}).get("ult", "") == "zettai": return
	_at("footstep", e.pos, { gain = minf(1.2, 0.55 + e.get("speed", 4.0) / 16.0), jitter = 0.1, prio = 0.0 })
func _on_jump(e: Dictionary) -> void: _at("jump", e.pos, { rate = VOICE_RATE[_id(e.f)], prio = 0.8 })

func _on_land(e: Dictionary) -> void:
	var speed: float = e.get("speed", 5.0); var hard := speed > 10.0
	_at("landHard" if hard else "landSoft", e.pos, { gain = minf(1.2, speed / 14.0) if hard else minf(1.1, 0.5 + speed / 16.0), prio = 1.6 if hard else 0.8 })

func _on_dash(e: Dictionary) -> void: _at("dash", e.pos, { rate = VOICE_RATE[_id(e.f)], prio = 1.0 })
func _on_backdash(e: Dictionary) -> void: _at("dash", e.pos, { rate = VOICE_RATE[_id(e.f)] * 0.87, gain = 0.8, prio = 1.0 })
func _on_airdash(e: Dictionary) -> void: _at("airdash", e.pos, { rate = VOICE_RATE[_id(e.f)], prio = 1.0 })
func _on_teleport(e: Dictionary) -> void: _at("teleport", e.to, { rate = VOICE_RATE[_id(e.f)], prio = 1.8 })
func _on_teleport_mark(e: Dictionary) -> void: _at("mark", e.to, { prio = 1.2 })
func _on_slide(e: Dictionary) -> void: _at("slide", e.pos, { gain = minf(1.1, 0.4 + e.get("speed", 6.0) / 12.0), prio = 0.8 })

func _on_knockdown(e: Dictionary) -> void:
	_at("knockdown", e.pos, { gain = minf(1.15, 0.65 + e.get("speed", 8.0) / 30.0), prio = 2.4 }); _a.duck(0.6, 0.15)

func _on_groundbounce(e: Dictionary) -> void:
	_at("groundbounce", e.pos, { prio = 2.8 }); _a.duck(0.45, 0.25, 0.3)

func _on_wallbounce(e: Dictionary) -> void:
	_at("wallbounce", e.pos, { prio = 2.8 }); _a.duck(0.45, 0.25, 0.3)

# ---- energy ---------------------------------------------------------------------------------------------

func _on_charge_start(e: Dictionary) -> void:
	_a.loop("charge%d" % e.f, "charge_" + _id(e.f), { pos = _pos(e.f), gain = 0.3, rate = 0.8, fade = 0.15 })
	_charging[e.f] = _a.now()

func _on_charge_stop(e: Dictionary) -> void:
	_a.stop_loop("charge%d" % e.f, 0.09); _charging.erase(e.f)

func _on_powerup(e: Dictionary) -> void:
	_at("powerup_" + _id(e.f), e.pos, { prio = 3.0 }); _a.duck(0.4, 0.35, 0.3)

func _kind_of(p: Dictionary) -> String:
	var k: String = p.get("kind", "orb")
	if k == "wave": return "boulder"
	return k if _a.sounds.has("shot_" + k) else "orb"

func _on_projectile_spawn(e: Dictionary) -> void:
	var p: Dictionary = e.p; var kind := _kind_of(p)
	_at("shot_" + kind, p.pos, { prio = 2.0 })
	if kind in HUMS:
		_a.loop("shot%d" % p.id, "hum_" + kind, { pos = p.pos, fade = 0.12 })
		_shots[p.id] = p

func _stop_shot(id: int) -> void:
	_a.stop_loop("shot%d" % id, 0.06); _shots.erase(id)

func _on_projectile_hit(e: Dictionary) -> void:
	var blocked: bool = e.get("blocked", false)
	_at("boom_" + _kind_of(e.p), e.pos, { gain = 0.65 if blocked else 1.0, rate = 1.15 if blocked else 1.0, prio = 2.8 })
	_stop_shot(e.p.id)
	_a.duck(0.5, 0.2)

func _on_projectile_end(e: Dictionary) -> void: _stop_shot(e.p.id)

# raiken's ultimate calls its bolt down as a beam of its own
func _is_bolt(b: Dictionary) -> bool: return b.get("kind", "") == "ultimate" and _id(b.f) == "raiken"

func _on_beam_charge(e: Dictionary) -> void:
	if _is_bolt(e.b): return
	var b: Dictionary = e.b; var family: Array = BEAM[_id(b.f)]
	_a.loop("rise%d" % b.id, "beamCharge%d" % family[0], { pos = b.origin, rate = family[1], fade = 0.05 })
	_timed["rise%d" % b.id] = _a.now() + 2.5 / family[1]
	_beams[b.id] = b
	_a.duck(0.22, 1.8, 0.3)

func _on_beam_start(e: Dictionary) -> void:
	if _is_bolt(e.b):
		_a.hush(0.05)
		_at("u_tenrai_bolt", Vector3(e.b.origin.x, 1.0, 0), { delay = 0.052, prio = 7.0, jitter = 0.0 })
		_a.duck(0.15, 1.2, 0.5)
		return
	var b: Dictionary = e.b; var family: Array = BEAM[_id(b.f)]; var ultimate: bool = b.get("kind", "super") == "ultimate"
	_a.stop_loop("rise%d" % b.id, 0.012); _timed.erase("rise%d" % b.id)
	_a.hush(0.056)
	var pitch: float = family[1] * (0.86 if ultimate else 1.0)
	_at("beamBlast%d" % family[0], b.origin, { delay = 0.06, prio = 6.0, jitter = 0.01, gain = (1.15 if ultimate else 1.0) * _attract(), rate = pitch })
	_a.loop("beam%d" % b.id, "beamLoop%d" % family[0], { pos = b.origin, rate = pitch, fade = 0.2 })
	_beams[b.id] = b
	_a.duck(0.18, 1.4, 0.5)

func _on_beam_hit(e: Dictionary) -> void:
	if not _is_bolt(e.b): _at("zap_" + _id(e.b.f), e.pos, { gain = 0.9, prio = 1.5 })

func _stop_beam(id: int) -> void:
	_a.stop_loop("beam%d" % id, 0.25); _a.stop_loop("rise%d" % id, 0.03)
	_beams.erase(id); _timed.erase("rise%d" % id)

func _on_beam_end(e: Dictionary) -> void:
	if _is_bolt(e.b): return
	_stop_beam(e.b.id)
	_at("beamEnd", e.b.origin, { prio = 3.0 })

# ---- supers ---------------------------------------------------------------------------------------------

func _on_super_start(e: Dictionary) -> void:
	# an ultimate opens with its own charge (scenes.gd), only a super has the sting
	if e.get("tier", 1) != 2:
		_sting("super_" + _id(e.f), { prio = 5.0 })
		_a.duck(0.3, 0.7, 0.4)
	_supers += 1; focus_until = _a.now() + 7.0

func _on_super_beat(e: Dictionary) -> void: scenes.beat(e)

func _on_super_end(_e: Dictionary) -> void:
	_supers -= 1
	if _supers <= 0: _supers = 0; focus_until = 0.0; scenes.super_end()

func _on_ult_fx(e: Dictionary) -> void: scenes.fx(e)
func _on_dual_start(e: Dictionary) -> void: scenes.dual_start(e)
func _on_dual_result(e: Dictionary) -> void: scenes.dual_result(e)
func _on_stage_break(e: Dictionary) -> void: scenes.stage_break(e)
func _on_stage_enter(e: Dictionary) -> void: scenes.stage_enter(e)
func _on_world_break(e: Dictionary) -> void: scenes.world_break(e)
func _on_world_land(e: Dictionary) -> void: scenes.world_land(e)

## Burning or cooling ground: one quiet crackle, moved to the latest place.
func ember(pos: Vector3, seconds: float) -> void:
	_a.loop("ember", "u_ember", { pos = pos, gain = 0.9, fade = 1.2 })
	_a.move("ember", pos, 0.9)
	_timed["ember"] = _a.now() + seconds

func _on_hitstop(e: Dictionary) -> void: hitstop_until = _a.now() + e.get("ms", 0.0) / 1000.0

# ---- the fighters' own mechanics -----------------------------------------------------------------------

func _on_signature(e: Dictionary) -> void:
	var key := "%s/%s" % [e.id, e.phase]
	var pos: Variant = e.get("pos")
	if SIGNATURE.has(key):
		var o := { prio = 2.2 }
		if e.id == "reels" and e.phase.begins_with("stop"): o.rate = 1.0 + 0.12 * (int(e.phase.right(1)) - 1); o.jitter = 0.0
		if key == "reels/stop3": _a.stop_loop("reels%d" % e.f, 0.03)
		# gozan's grab ends in stone on stone, jackpot's desk in wood
		var name: String = SIGNATURE[key]
		if key == "slam/hit" and _id(e.f) == "gozan": name = "boom_boulder"
		_at(name, pos, o)
		return
	match key:
		"burn/start":
			_at("burn_start", pos, { prio = 2.2 })
			_a.loop("zone%d" % e.f, "burn_loop", { pos = pos, fade = 0.3 })
			_timed["zone%d" % e.f] = _a.now() + e.get("dur", 2.0) + 0.3
		"burn/end":
			_a.stop_loop("zone%d" % e.f, 0.4); _timed.erase("zone%d" % e.f)
		"icefield/start": _at("ice_start", pos, { prio = 2.2 })
		"reels/start":
			_a.loop("reels%d" % e.f, "reel_spin", { pos = pos, gain = 0.9, fade = 0.02 })
			_timed["reels%d" % e.f] = _a.now() + 2.0
		"reels/result":
			_a.stop_loop("reels%d" % e.f, 0.03)
			if e.get("result", "") in ["coins", "slam"]: _at("reel_win", pos, { prio = 3.0 })

# ---- match and interface -------------------------------------------------------------------------------

func _on_match_intro(_e: Dictionary) -> void:
	clear(); _sting("timeUp", { gain = 0.8 })

func _on_round_start(e: Dictionary) -> void:
	clear()
	_a.score.reset()
	if not e.get("countdown", false): _sting("roundStart")

func _voice(name: String, delay := 0.0) -> void:
	# Announcements stay at normal pitch through the KO slowdown and obey
	# the separate announcer slider. Reset cancels any delayed victory call.
	_a.play(name, { bus = &"Announcer", delay = delay, jitter = 0.0, gain = 0.94, prio = 9.0 })

func _on_round_count(e: Dictionary) -> void:
	var n: int = e.remaining
	_sting("count%d" % n, { gain = 0.51 + (3 - n) * 0.035, jitter = 0.0, prio = 6.0 })
	_voice(["", "vo_one", "vo_two", "vo_three"][n])
	_a.duck(0.40 if n > 1 else 0.2, 0.56, 0.13)

func _on_round_fight(e: Dictionary) -> void:
	var counted: bool = e.get("countdown", false)
	_sting("fight", { gain = 0.60 if counted else 1.0 })
	if counted:
		_sting("taiko", { bus = &"SFX", gain = 0.63, jitter = 0.0, prio = 6.0 })
		_voice("vo_fight")
	_a.duck(0.4, 0.44, 0.27)

func _on_round_end(e: Dictionary) -> void:
	clear()
	var ko: bool = e.get("ko", true)
	_sting("ko" if ko else "timeUp", { prio = 7.0, gain = 0.74 if ko else 1.0 })
	if ko and _attract() == 1.0:
		_sting("bronze", { bus = &"SFX", gain = 0.26, jitter = 0.0, prio = 6.0 })
		_voice("vo_ko", 0.16)
		if e.get("perfect", false): _voice("vo_perfect", 2.7)
	_a.duck(0.12, 2.4 if ko else 1.0, 0.7)

func _on_match_end(_e: Dictionary) -> void:
	_sting("win", { delay = 0.1, prio = 7.0 }); _a.duck(0.3, 2.2, 0.8)

func _on_match_reset(_e: Dictionary) -> void:
	clear()
	_a.score.reset()

func _on_ui_move(e: Dictionary) -> void: _a.play("uiBack" if e.get("back", false) else "uiMove", { bus = &"UI", prio = 8.0, jitter = 0.02 })
func _on_ui_confirm(_e: Dictionary) -> void: _a.play("uiConfirm", { bus = &"UI", prio = 8.0, jitter = 0.0 })

func _on_setting(e: Dictionary) -> void:
	var value: Variant = e.get("value")
	if value is float or value is int: _a.set_volume(e.get("key", ""), float(value))

# ---- per frame: loops follow their emitters and end when their object has gone without an event ------------

func update(_real_dt: float) -> void:
	var now: float = _a.now()
	var game: Variant = Core.mod.get("game")
	var real: bool = game != null and game.has_method("title")
	for f: int in _charging.keys():
		var age: float = now - _charging[f]
		var over: bool = age > 0.2 and game.state.players[f].state != "charge" if real else age > 9.0
		if over: _on_charge_stop({ f = f }); continue
		_a.move("charge%d" % f, _pos(f), 0.3 + 0.8 * minf(1.0, age / 2.2), 0.8 + 0.5 * minf(1.0, age / 3.5))
	for id: int in _shots.keys():
		var p: Dictionary = _shots[id]
		if not p.alive or (game != null and not game.projectiles.has(p)): _stop_shot(id); continue
		_a.move("shot%d" % id, p.pos, 1.0)
	for id: int in _beams.keys():
		var b: Dictionary = _beams[id]
		if b.phase == "end" or (game != null and not game.beams.has(b)): _stop_beam(id)
	for key: String in _timed.keys():
		if now >= _timed[key]: _a.stop_loop(key, 4.0 if key == "ember" else 0.15); _timed.erase(key)
	scenes.update(_real_dt)
