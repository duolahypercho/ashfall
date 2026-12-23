extends RefCounted
## One row per fighter: what makes its energy recognisable apart from its hue. The shapes are shared; a row picks them.
## Colours derive from Palette.ENERGY (the hue of a player) plus the few extra tones that are part of the character.
##   style   shader variant (beam body, aura seal, crack colour)
##   aura    [jag, curl, height, wind, strength, mist]
##   hot_k, main_k   body tones are held down so they stay saturated through the tone curve
##   fringe  outer band, deep  outline, alt  material colour (black feather, rock, gold), ember  second light colour

const TABLE := {
	raiken = { style = 0, aura = [1.0, 0.0, 1.0, 0.0, 1.0, 0.0], hot_k = 0.5, main_k = 0.6, fringe = Vector3(0.22, 0.12, 0.62), deep = Vector3(0.035, 0.008, 0.16), alt = Vector3(0.05, 0.07, 0.16), ember = Vector3(0.36, 0.2, 1.0) },
	enma = { style = 1, aura = [0.0, 1.15, 1.2, 0.0, 1.0, 0.12], hot_k = 0.6, main_k = 0.68, fringe = Vector3(0.3, 0.003, 0.006), deep = Vector3(0.012, 0.001, 0.001), alt = Vector3(0.02, 0.008, 0.008), ember = Vector3(1.0, 0.46, 0.05) },
	gozan = { style = 2, aura = [0.55, 0.0, 0.3, 0.0, 0.7, 0.0], hot_k = 0.5, main_k = 0.55, fringe = Vector3(0.36, 0.17, 0.02), deep = Vector3(0.04, 0.026, 0.012), alt = Vector3(0.2, 0.135, 0.085), ember = Vector3(1.0, 0.42, 0.03) },
	kuroha = { style = 3, aura = [0.0, 0.8, 0.7, 0.0, 0.9, 1.0], hot_k = 0.55, main_k = 0.7, fringe = Vector3(0.36, 0.02, 0.3), deep = Vector3(0.012, 0.002, 0.03), alt = Vector3(0.008, 0.005, 0.016), ember = Vector3(0.95, 0.12, 0.72) },
	seiran = { style = 4, aura = [0.0, 0.6, 0.55, 1.0, 0.75, 0.0], hot_k = 0.45, main_k = 0.6, fringe = Vector3(0.02, 0.22, 0.12), deep = Vector3(0.004, 0.05, 0.03), alt = Vector3(0.45, 0.8, 0.2), ember = Vector3(0.7, 1.0, 0.36) },
	hisame = { style = 5, aura = [0.8, 0.0, 0.45, 0.0, 0.65, 0.0], hot_k = 0.5, main_k = 0.55, fringe = Vector3(0.1, 0.28, 0.6), deep = Vector3(0.02, 0.07, 0.18), alt = Vector3(0.55, 0.72, 0.9), ember = Vector3(0.8, 0.9, 1.0) },
	wukong = { style = 6, aura = [0.0, 1.0, 1.0, 0.0, 0.95, 0.0], hot_k = 0.55, main_k = 0.7, fringe = Vector3(0.55, 0.045, 0.004), deep = Vector3(0.11, 0.012, 0.002), alt = Vector3(0.95, 0.62, 0.18), ember = Vector3(1.0, 0.13, 0.04) },
	lingyu = { style = 7, aura = [0.0, 0.45, 0.5, 0.0, 0.55, 0.0], hot_k = 0.42, main_k = 0.5, fringe = Vector3(0.62, 0.11, 0.24), deep = Vector3(0.003, 0.085, 0.065), alt = Vector3(1.0, 0.42, 0.62), ember = Vector3(1.0, 0.42, 0.62) },
	hitman = { style = 8, aura = [0.3, 0.0, 0.05, 0.0, 0.1, 0.0], hot_k = 0.55, main_k = 0.62, fringe = Vector3(0.36, 0.085, 0.008), deep = Vector3(0.03, 0.014, 0.006), alt = Vector3(0.12, 0.1, 0.09), ember = Vector3(1.0, 0.03, 0.02) },
	jackpot = { style = 9, aura = [0.45, 0.35, 0.55, 0.0, 0.7, 0.0], hot_k = 0.5, main_k = 0.6, fringe = Vector3(0.02, 0.42, 0.16), deep = Vector3(0.09, 0.004, 0.06), alt = Vector3(1.0, 0.6, 0.06), ember = Vector3(0.1, 1.0, 0.44) }
}
const NEUTRAL := [Vector3(1.0, 0.97, 0.92), Vector3(0.55, 0.53, 0.5), Vector3(0.3, 0.32, 0.38), Vector3(0.14, 0.15, 0.2), Vector3(0.02, 0.02, 0.03), Vector3(0.3, 0.24, 0.18), Vector3(1.0, 0.72, 0.36)]

## How much of the usual light this fighter's own energy throws on the world and on the fighter.
static func light(id: String) -> float: return 0.4 if id == "jackpot" else 1.0

## Writes the 7 vec4 of one palette into `out` at float offset `at`. id "" = the neutral set (steel white, for blocks and movement).
static func write(out: PackedFloat32Array, at: int, id: String) -> void:
	var v: Array = NEUTRAL; var style := 10
	if id != "":
		var e: Dictionary = Palette.ENERGY[id]; var s: Dictionary = TABLE[id]
		style = s.style
		v = [e.core, e.hot * float(s.hot_k), e.main * float(s.main_k), s.fringe, s.deep, s.alt, s.ember]
	for i in 7:
		var c: Vector3 = v[i]
		out[at + i * 4] = c.x; out[at + i * 4 + 1] = c.y; out[at + i * 4 + 2] = c.z; out[at + i * 4 + 3] = style if i == 0 else 0.0
