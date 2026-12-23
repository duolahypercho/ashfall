extends RefCounted
## The ten ultimates and the double ultimate as data (DESIGN_MOVES.md sections 4 and 5), played by ultimate.gd and dual.gd.
##
## A part: n = name (also the clip and the super:beat), t = ticks, s = also in the SHORT cut, hits = strike ticks inside the part,
##   w = damage weight of each strike (a number or one per strike; the total of an ultimate is fixed, weights only split it),
##   p = power, vc = the victim's shared reaction, ground = the strike drives the victim into the floor.
##   vs = [clip, ticks]  what the victim does through parts without a strike, the whole clip stretched over that many ticks (longer than the parts: the stagger never ends before the strike)
## Movement, all keys [tick, x, y, ease, z]; x is measured along the attacker's starting facing; ease "" smooth, "in", "out", "!" cut.
##   v   the victim, x from the anchor (where the entry caught them, pulled away from the stage walls)
##   a   the attacker, x = distance BEYOND body contact from the victim, the sign is the side (-0.1 just in front, +0.1 just behind),
##       so the two can never be inside each other. With free = true, x is measured from the anchor instead (walking past, circling).
##   z   metres into depth (+ toward the camera), presentation only: how one fighter walks around the other
##   hold = [x, y]  the attacker holds the victim: victim = attacker + hold, and a is measured from the anchor
##   face = "away" | "walk"   fx = [[tick, name], ...] -> ult:fx events     beam = true: a bolt from the sky (charge, then fires at the strike)

const CHARGE := 36          # both cuts: the answer window for the other fighter's ultimate
const STRIKE_BASE := { sky = 518.0, meteor = 465.0 }          # total damage before the fighters' multipliers, as before

## Clips an animator has not delivered yet. The one place that decides what plays instead.
const CLIP_FALLBACK := { jabC = "jab", crossC = "cross", ultIn = "rushDash", ult1 = "flurry", ult2 = "uppercut", ult3 = "ultSlam", ult4 = "finisher", ultEnd = "taunt",
	dualCharge = "ultCharge", dualMeet = "rushDash", dualLock = "beamFire", dualBreak = "beamFire", dualFall = "fall", dualLand = "land" }

const PARTS := {
	raiken = [
		{ n = "ultIn", t = 12, s = true, hits = [12], vc = "hitHeavy", p = 0.6, a = [[12, -0.05, 0.0, "in"]], fx = [[1, "vanish"]] },
		{ n = "ult1", t = 72, s = false, hits = [8, 17, 26, 35, 44, 53, 62], p = 0.4, vc = "hitHigh", fx = [[8, "dash"], [17, "dash"], [26, "dash"], [35, "dash"], [44, "dash"], [53, "dash"], [62, "dash"]],
			a = [[4, -2.0, 0.0, "!"], [8, -0.05, 0.0, "in"], [13, 2.0, 0.5, "!"], [17, 0.05, 0.15, "in"], [22, -2.0, 0.0, "!"], [26, -0.05, 0.0, "in"], [31, 2.0, 1.0, "!"], [35, 0.05, 0.3, "in"], [40, -2.0, 0.0, "!"], [44, -0.05, 0.0, "in"], [49, 2.0, 0.6, "!"], [53, 0.05, 0.2, "in"], [58, -2.0, 0.0, "!"], [62, -0.05, 0.0, "in"], [72, -0.1, 0.0]] },
		{ n = "ult2", t = 40, s = true, hits = [10], w = 2.0, p = 0.8, vc = "launch", a = [[10, -0.05, 0.0, "out"], [40, -0.3, 0.0]], v = [[10, 0.0, 0.0], [30, 0.3, 3.4, "out"], [40, 0.3, 3.4]] },
		{ n = "ult3", t = 56, s = true, hits = [38], w = 5.0, p = 1.0, vc = "hitHeavy", ground = true, beam = true, a = [[14, -0.3, 0.0], [56, -0.3, 0.0]], v = [[38, 0.3, 3.3], [52, 0.3, 0.0, "in"]] },
		{ n = "ultEnd", t = 40, s = true, face = "away", a = [[40, -1.8, 0.0]], v = [[12, 0.4, 0.0]] }
	],
	enma = [
		{ n = "ultIn", t = 14, s = true, hits = [14], vc = "hitHeavy", p = 0.7, a = [[14, -0.05, 0.0, "in"]] },
		{ n = "ult1", t = 60, s = false, hits = [22, 40], p = 0.6, vc = "hitHigh", hold = [1.05, 0.55], a = [[60, -1.05, 0.0]] },
		{ n = "ult2", t = 44, s = false, a = [[10, -0.2, 0.0], [44, -0.2, 0.0]], v = [[20, 0.2, 3.0, "out"], [44, 0.3, 3.6]], fx = [[1, "throw_up"]] },
		{ n = "ult3", t = 48, s = true, hits = [30], w = 2.0, p = 0.85, vc = "launch", a = [[30, -0.05, 0.0], [48, -0.05, 0.0]], v = [[30, 0.3, 1.3, "in"], [48, 0.6, 4.2, "out"]] },
		{ n = "ult4", t = 50, s = true, hits = [38], w = 5.0, p = 1.0, vc = "knockdown", ground = true, a = [[22, -0.1, 4.4, "out"], [38, -0.05, 0.0, "in"]], v = [[18, 0.7, 4.0], [38, 1.0, 0.0, "in"]] },
		{ n = "ultEnd", t = 44, s = true, a = [[44, -1.5, 0.0]], fx = [[1, "flames"]] }
	],
	gozan = [
		{ n = "ultIn", t = 16, s = true, hits = [16], vc = "hitLow", p = 0.6, a = [[16, -0.9, 0.0, "in"]], fx = [[16, "stone_hands"]] },
		{ n = "ult1", t = 56, s = false, hits = [40], w = 2.0, p = 0.8, vc = "hitHeavy", a = [[20, -1.0, 0.0]], fx = [[6, "walls_rise"], [40, "walls_clap"]] },
		{ n = "ult2", t = 60, s = true, hits = [44], w = 2.0, p = 0.85, vc = "launch", a = [[30, -0.4, 0.0]], v = [[44, 0.0, 0.0], [60, 0.4, 3.2, "out"]], fx = [[6, "pillar_rise"], [44, "pillar_swing"]] },
		{ n = "ult3", t = 54, s = true, hits = [40], w = 5.0, p = 1.0, vc = "knockdown", ground = true, a = [[20, -0.8, 0.0]], v = [[20, 0.4, 3.0], [40, 0.4, 0.0, "in"]], fx = [[14, "slab"], [40, "slab_land"]] },
		{ n = "ultEnd", t = 50, s = true, a = [[34, -0.3, 0.0]], fx = [[20, "moss"]] }
	],
	kuroha = [
		{ n = "ultIn", t = 12, s = true, hits = [12], vc = "hitHigh", p = 0.6, a = [[8, -1.4, 0.0, "!"], [12, -0.05, 0.0, "in"]], fx = [[1, "dark"]] },
		{ n = "ult1", t = 66, s = false, hits = [8, 18, 28, 38, 48, 58], p = 0.4, vc = "hitHigh", fx = [[8, "clone"], [18, "clone"], [28, "clone"], [38, "clone"], [48, "clone"], [58, "clone"]],
			a = [[4, -1.6, 0.0, "!"], [8, -0.05, 0.0, "in"], [14, 1.4, 1.6, "!"], [18, 0.05, 0.6, "in"], [24, -1.6, 0.2, "!"], [28, -0.05, 0.0, "in"], [34, 1.5, 1.8, "!"], [38, 0.05, 0.7, "in"], [44, -1.6, 0.0, "!"], [48, -0.05, 0.0, "in"], [54, 1.4, 1.2, "!"], [58, 0.05, 0.3, "in"], [66, -0.1, 0.0, "!"]] },
		{ n = "ult2", t = 46, s = true, hits = [10], p = 0.6, vc = "launch", hold = [0.0, -1.0], a = [[10, 0.0, 1.0], [46, 0.3, 4.6]], fx = [[10, "wings"]] },
		{ n = "ult3", t = 34, s = true, hits = [30], w = 5.0, p = 1.0, vc = "knockdown", ground = true, hold = [0.0, -1.0], a = [[30, 0.7, 1.0, "in"], [34, 0.7, 1.0]] },
		{ n = "ultEnd", t = 44, s = true, a = [[24, -1.5, 0.0]], fx = [[10, "feathers"]] }
	],
	seiran = [
		{ n = "ultIn", t = 14, s = true, hits = [14], vc = "hitHigh", p = 0.5, a = [[14, -0.5, 0.0, "in"]], fx = [[14, "gust"]] },
		{ n = "ult1", t = 70, s = true, hits = [14, 28, 42, 56], p = 0.45, vc = "launch", fx = [[1, "tornado"]], v = [[14, 0.0, 0.3], [70, 0.0, 2.4]],
			a = [[12, -0.6, 0.0], [20, 0.6, 0.0, "!"], [28, 0.1, 0.0], [34, -0.6, 0.0, "!"], [42, -0.1, 0.0], [48, 0.6, 0.0, "!"], [56, 0.1, 0.0], [70, -0.8, 0.0, "!"]] },
		{ n = "ult2", t = 52, s = false, hits = [16, 34], p = 0.6, vc = "hitHeavy", a = [[16, -0.1, 3.9, "out"], [24, 0.9, 4.2], [34, 0.1, 3.7, "in"], [52, -0.8, 2.0]], v = [[52, 0.0, 2.4]] },
		{ n = "ult3", t = 42, s = true, hits = [26], w = 5.0, p = 1.0, vc = "knockdown", ground = true, a = [[18, -1.4, 0.0]], v = [[26, 0.0, 2.0], [40, 0.0, 0.0, "in"]], fx = [[26, "air_collapse"]] },
		{ n = "ultEnd", t = 46, s = true, a = [[46, -1.9, 0.0]] }
	],
	hisame = [
		{ n = "ultIn", t = 14, s = true, hits = [14], vc = "hitHigh", p = 0.5, a = [[14, -0.3, 0.0, "in"]] },
		{ n = "ult1", t = 80, s = false, free = true, face = "walk", vs = ["guardBreak", 390], fx = [[1, "snow"]], a = [[18, -1.0, 0.0, "", -0.9], [40, 0.0, 0.0, "", -1.1], [62, 1.0, 0.0, "", -0.9], [80, 1.8, 0.0]] },
		{ n = "ult2", t = 40, s = true, free = true, face = "walk", vs = ["guardBreak", 175], fx = [[20, "cut"]], a = [[14, -0.2, 0.0, "", -1.1], [24, 1.7, 0.0, "in", -0.6], [40, 1.9, 0.0]] },
		{ n = "ult3", t = 46, s = true, free = true, face = "away", hits = [24], w = 14.0, p = 1.0, vc = "launch", a = [[46, 1.9, 0.0]], v = [[24, 0.0, 0.0], [36, -0.3, 1.6, "out"], [46, -0.4, 0.0, "in"]], fx = [[24, "ice_burst"]] },
		{ n = "ultEnd", t = 40, s = true, free = true, face = "away", a = [[40, 2.0, 0.0]] }
	],
	wukong = [
		{ n = "ultIn", t = 14, s = true, hits = [14], vc = "hitLow", p = 0.5, a = [[14, -0.6, 0.0, "in"]] },
		{ n = "ult1", t = 72, s = false, hits = [10, 24, 38, 52, 64], p = 0.45, vc = "launch", fx = [[4, "clones"]], free = true, a = [[10, -2.6, 0.0], [72, -2.6, 0.0]],
			v = [[10, 0.0, 1.2, "out"], [24, 1.2, 1.7], [38, -0.8, 1.7], [52, 0.8, 2.1], [64, -0.3, 1.5], [72, 0.0, 0.0, "in"]] },
		{ n = "ult2", t = 40, s = true, hits = [12], p = 0.6, vc = "launch", a = [[12, -0.9, 0.0]], v = [[12, 0.0, 0.0], [36, 0.0, 4.0, "out"]], fx = [[12, "staff_grow"]] },
		{ n = "ult3", t = 56, s = true, hits = [40], w = 5.0, p = 1.0, vc = "knockdown", ground = true, a = [[24, -1.4, 0.3]], v = [[24, 0.0, 4.0], [40, 0.3, 0.0, "in"]], fx = [[10, "staff_pillar"], [40, "staff_slam"]] },
		{ n = "ultEnd", t = 46, s = true, a = [[20, -1.6, 0.0]] }
	],
	lingyu = [
		{ n = "ultIn", t = 14, s = true, hits = [14], vc = "hitHigh", p = 0.5, a = [[14, -0.05, 0.0, "in"]] },
		{ n = "ult1", t = 64, s = false, hits = [10, 22, 34, 46, 58], p = 0.45, vc = "hitHigh", free = true, fx = [[1, "orbs_orbit"]],
			a = [[10, -1.1, 0.0], [16, -0.8, 0.0, "", 0.8], [22, 0.0, 0.0, "", 1.1], [28, 0.8, 0.0, "", 0.8], [34, 1.1, 0.0], [40, 0.8, 0.0, "", -0.8], [46, 0.0, 0.0, "", -1.1], [52, -0.8, 0.0, "", -0.8], [58, -1.1, 0.0], [64, -1.3, 0.0]] },
		{ n = "ult2", t = 60, s = true, hits = [30, 36, 42, 48], w = 2.0, p = 0.7, vc = "hitHeavy", a = [[20, -1.6, 0.0]], fx = [[4, "swords_ring"], [30, "sword_fall"], [36, "sword_fall"], [42, "sword_fall"], [48, "sword_fall"]] },
		{ n = "ult3", t = 44, s = true, hits = [22], w = 4.0, p = 1.0, vc = "launch", free = true, a = [[22, -1.6, 0.0]], v = [[22, 0.0, 0.0], [34, 1.8, 1.7, "out"], [44, 2.4, 0.0, "in"]] },
		{ n = "ultEnd", t = 46, s = true, free = true, a = [[46, -1.8, 0.0]], fx = [[10, "sword_return"]] }
	],
	hitman = [
		{ n = "ultIn", t = 12, s = true, hits = [12], vc = "hitLow", p = 0.5, a = [[12, -0.05, 0.0, "in"]] },
		{ n = "ult1", t = 48, s = false, hits = [10, 22, 36], p = 0.5, vc = "hitHigh", a = [[48, -0.05, 0.0]] },
		{ n = "ult2", t = 44, s = true, hits = [10, 22, 29, 36], p = 0.55, vc = "launch", a = [[10, -0.05, 0.0], [20, -1.3, 0.0]], v = [[10, 0.0, 0.0], [26, 0.6, 3.0, "out"], [44, 0.9, 0.5, "in"]], fx = [[22, "shot"], [29, "shot"], [36, "shot"]] },
		{ n = "ult3", t = 58, s = false, hits = [14, 22, 30, 38, 46], p = 0.45, vc = "hitHeavy", a = [[12, -2.0, 0.0]], v = [[10, 0.9, 0.0]], fx = [[14, "shot"], [22, "shot"], [30, "shot"], [38, "shot"], [46, "shot"]] },
		{ n = "ult4", t = 52, s = true, hits = [34], w = 8.0, p = 1.0, vc = "launch", ground = true, face = "away", a = [[16, -2.8, 0.0], [52, -2.8, 0.0]], v = [[20, 0.9, 0.0], [34, 0.9, 0.0], [44, 1.4, 1.4, "out"], [52, 1.7, 0.0, "in"]], fx = [[20, "rocket"], [34, "explosion"]] },
		{ n = "ultEnd", t = 44, s = true, face = "away", a = [[44, -3.2, 0.0]] }
	],
	jackpot = [
		{ n = "ultIn", t = 14, s = true, hits = [14], vc = "hitLow", p = 0.5, a = [[14, -0.05, 0.0, "in"]], fx = [[1, "chair_roll"]] },
		{ n = "ult1", t = 64, s = false, hits = [10, 20, 30, 40, 50], p = 0.45, vc = "hitLow", a = [[64, -0.05, 0.0]] },
		{ n = "ult2", t = 50, s = false, hits = [20, 36], p = 0.6, vc = "hitHeavy", a = [[16, -0.05, 0.0]], fx = [[36, "keys"]] },
		{ n = "ult3", t = 56, s = true, hits = [12, 24, 36], p = 0.55, vc = "hitHigh", a = [[10, -0.9, 0.0]], fx = [[12, "desk_slam"], [24, "desk_slam"], [36, "desk_slam"]] },
		{ n = "ult4", t = 60, s = true, hits = [42], w = 9.0, p = 1.0, vc = "knockdown", ground = true, a = [[20, -2.2, 0.0]], fx = [[8, "slot_machine"], [42, "slot_land"], [44, "coins"]] },
		{ n = "ultEnd", t = 50, s = true, a = [[16, -0.8, 0.0], [32, -1.8, 0.0, "", -0.8], [50, -1.0, 0.0]] }
	]
}

## The double ultimate (section 5); dual.gd moves the fighters.
const DUAL := [["dualCharge", 40], ["dualMeet", 12], ["dualLock", 130], ["dualBreak", 50], ["dualFall", 70], ["dualLand", 40]]

static func parts_of(id: String, long: bool) -> Array:
	return PARTS[id] if long else PARTS[id].filter(func(p): return p.s)

static func ticks_of(id: String, long: bool) -> int:
	var n := CHARGE
	for p in parts_of(id, long): n += int(p.t)
	return n
