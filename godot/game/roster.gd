extends RefCounted
## All fighter data. Units: metres, seconds, frames of the 60 Hz tick.
##
## SIGNATURE INPUTS  (on top of the shared J K L U I O Space H E Shift)
##   gozan   down+U stone wall; J+K is the command throw (1.6 m, cannot be escaped, jump it)
##   hisame  down+U ice field; back+U counter stance
##   wukong  down+U staff extend (3 m); back+U hair clone
##   lingyu  down+U recall the hanging orbs
##   hitman  down+U aimed burst; back+U bazooka
##   jackpot down+U reels (costs 60 health)
## SHARED RULES  double-tap down or H+Shift: sidestep (evades straight blows and shots; roundhouse, sweep and throws catch it).
##   Dash during a blow that connected: 1/2 bar cancel (blue flash). E while being hit: one escape per round (1 bar;
##   kuroha substitutes for 1/2 bar and lands behind). E right after a connected uppercut: 1/2 bar air pursuit.
##
## EVENTS  signature {f, id, phase, pos, ...}; f = the owner of the mechanic.
##   cancel    flash {}                                   the 1/2 bar cancel (raiken's also dashes: phase "dash")
##   escape    burst | substitute {from, to}              the once-per-round escape
##   sidestep  start {}
##   armor     absorb {}                                  enma's heavy swallowed a hit
##   burn      start {x, radius, dur} | tick {} | end {}  burning ground under enma's spear
##   wall      raise {x, height} | hit {hp} | break {} | crumble {}
##   clone     spawn {x, facing, dur} | strike {move} | pop {}       kuroha's feather decoy and wukong's hair clone
##   tornado   spawn {} | lift {} | return {}             seiran: the tornado caught someone / the fans sent a shot back
##   icefield  start {x, radius, dur} | end {}
##   stance    start {dur} | catch {} | end {}
##   extend    start {reach} | end {}
##   orbs      hang {p} | return {p} | broken {p}
##   laser     aim {from, to, dur} | fire {from, to} | end {}
##   reload    start {dur} | done {ammo}
##   reels     start {result, symbols} | stop1 | stop2 | stop3 {symbol} | result {result, dur} | heal {amount} | dud {}
##   slam      mark {x, radius, dur} | hit {}             jackpot's desk; also the flight of coin rain: "coins_mark"
## Also emitted: teleport:mark {f, from, to, dur}  (the real destination, before arrival)

const IDS: Array[String] = ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
const MOVE_IDS: Array[String] = ["jab", "cross", "roundhouse", "heavy", "sweep", "uppercut", "axekick", "throw", "airPunch", "airKick", "airSpike"]

# frames: [startup, active, recovery, damage] in MOVE_IDS order
# scale: dmg = damage dealt, taken = damage received. These two and hp are the balance knobs.
const CHARACTERS := {
	raiken = { name = "RAIKEN", title = "STORM FIST", walk_f = 3.3, walk_b = 2.6, dash = 12.5, run = 7.2, back = 11.0, jump = 9.4, hop = 6.4, half = 0.36, height = 1.80, air_jumps = 1, air_dashes = 1,
		hp = 1000.0, dmg = 0.90, taken = 1.20, reach = 1.0, yscale = 1.0,
		frames = [[5, 3, 9, 30], [6, 3, 12, 40], [9, 4, 16, 62], [13, 4, 20, 95], [10, 4, 22, 58], [9, 5, 22, 78], [18, 4, 18, 85], [5, 2, 30, 130], [5, 5, 9, 30], [7, 5, 11, 46], [11, 5, 16, 75]],
		shot = { kind = "orb", startup = 13, active = 2, recovery = 22, speed = 14.0, up = 0.0, gravity = 0.0, radius = 0.22, damage = 62.0, power = 0.45, hitstun = 24, blockstun = 16, height = 1.22, hitstop = 70, push = 4.5, life = 2.2 },
		sup = { type = "beam", name = "raikouha", title = "雷光破", radius = 0.42, damage = 270.0, hits = 8, charge = 50, fire = 68, reach = 22.0 },
		ultimate = { name = "tenrai", title = "天雷神滅", radius = 0.8, finisher = "sky", mult = 1.08 } },
	enma = { name = "ENMA", title = "CRIMSON ONI", walk_f = 2.7, walk_b = 2.1, dash = 10.8, run = 6.3, back = 9.0, jump = 8.8, hop = 6.0, half = 0.43, height = 2.35, air_jumps = 1, air_dashes = 1,
		hp = 1000.0, dmg = 0.89, taken = 0.97, reach = 1.0, yscale = 1.0,
		frames = [[7, 3, 11, 42], [9, 4, 15, 58], [13, 5, 19, 92], [18, 5, 22, 150], [14, 4, 24, 85], [12, 5, 26, 115], [21, 5, 19, 122], [6, 2, 34, 170], [7, 5, 12, 44], [10, 5, 14, 68], [14, 5, 20, 108]],
		shot = { kind = "spear", startup = 21, active = 2, recovery = 26, speed = 10.0, up = 3.0, gravity = 7.5, radius = 0.3, damage = 105.0, power = 0.65, hitstun = 30, blockstun = 20, height = 1.7, hitstop = 100, push = 6.5, life = 3.0 },
		sup = { type = "beam", name = "gouen", title = "業炎砲", radius = 0.55, damage = 320.0, hits = 6, charge = 50, fire = 68, reach = 22.0 },
		ultimate = { name = "jigoku", title = "地獄落とし", radius = 0.9, finisher = "meteor", mult = 1.0 } },
	gozan = { name = "GOZAN", title = "IRON MOUNTAIN", walk_f = 2.5, walk_b = 1.9, dash = 10.4, run = 6.0, back = 8.4, jump = 8.4, hop = 5.8, half = 0.52, height = 2.45, air_jumps = 0, air_dashes = 1,
		hp = 1120.0, dmg = 0.88, taken = 1.00, reach = 1.05, yscale = 1.05,
		frames = [[7, 3, 12, 44], [9, 4, 15, 58], [13, 5, 20, 90], [19, 5, 23, 145], [14, 5, 24, 82], [12, 5, 26, 110], [21, 5, 20, 118], [12, 3, 38, 205], [8, 5, 12, 44], [10, 5, 14, 68], [14, 5, 20, 105]],
		shot = { kind = "boulder", startup = 24, active = 2, recovery = 26, speed = 9.0, up = 3.4, gravity = 9.0, radius = 0.36, damage = 95.0, power = 0.65, hitstun = 28, blockstun = 20, height = 1.8, hitstop = 100, push = 6.0, life = 3.0 },
		sup = { type = "wave", name = "jiretsu", title = "地裂波", radius = 0.55, damage = 290.0, charge = 44, speed = 12.0 },
		ultimate = { name = "daisango", title = "大山崩し", radius = 0.9, finisher = "meteor", mult = 1.05 } },
	kuroha = { name = "KUROHA", title = "BLACK FEATHER", walk_f = 3.4, walk_b = 2.7, dash = 12.8, run = 7.4, back = 11.2, jump = 9.6, hop = 6.5, half = 0.37, height = 1.95, air_jumps = 1, air_dashes = 1,
		hp = 950.0, dmg = 0.98, taken = 1.07, reach = 1.0, yscale = 1.0,
		frames = [[5, 3, 10, 31], [7, 3, 12, 40], [10, 4, 17, 62], [14, 4, 21, 96], [10, 4, 22, 56], [9, 5, 22, 76], [17, 4, 18, 84], [5, 2, 30, 128], [6, 5, 9, 31], [8, 5, 11, 46], [11, 5, 16, 74]],
		shot = { kind = "feather", startup = 11, active = 2, recovery = 19, speed = 15.0, up = 0.0, gravity = 0.0, radius = 0.16, damage = 46.0, power = 0.35, hitstun = 22, blockstun = 14, height = 1.3, hitstop = 55, push = 3.5, life = 1.6 },
		sup = { type = "volley", name = "karasu", title = "鴉羽嵐", damage = 300.0, charge = 38, count = 12, every = 4 },
		ultimate = { name = "yamiyo", title = "闇夜葬", radius = 0.8, finisher = "meteor", mult = 1.0 } },
	seiran = { name = "SEIRAN", title = "GALE FANS", walk_f = 3.4, walk_b = 2.8, dash = 12.4, run = 7.3, back = 11.0, jump = 10.0, hop = 6.8, half = 0.33, height = 1.74, air_jumps = 2, air_dashes = 2,
		hp = 930.0, dmg = 0.95, taken = 1.12, reach = 1.08, yscale = 0.97,
		frames = [[6, 3, 10, 30], [7, 3, 12, 38], [10, 5, 16, 60], [15, 5, 20, 90], [11, 4, 22, 54], [10, 5, 22, 74], [18, 4, 18, 82], [5, 2, 30, 122], [5, 6, 9, 32], [7, 6, 10, 48], [11, 6, 15, 76]],
		shot = { kind = "tornado", startup = 18, active = 2, recovery = 22, speed = 4.6, up = 0.0, gravity = 0.0, radius = 0.45, radius_y = 0.9, damage = 58.0, power = 0.5, hitstun = 30, blockstun = 18, height = 0.95, hitstop = 70, push = 2.0, life = 2.3, lift = true },
		sup = { type = "beam", name = "rankaze", title = "嵐舞扇", radius = 0.62, damage = 255.0, hits = 8, charge = 46, fire = 60, reach = 18.0 },
		ultimate = { name = "tenpu", title = "天風乱舞", radius = 0.8, finisher = "sky", mult = 0.95 } },
	hisame = { name = "HISAME", title = "WINTER EDGE", walk_f = 3.0, walk_b = 2.5, dash = 11.6, run = 6.8, back = 10.4, jump = 9.0, hop = 6.2, half = 0.35, height = 1.90, air_jumps = 1, air_dashes = 1,
		hp = 980.0, dmg = 1.08, taken = 0.93, reach = 1.38, yscale = 1.0,
		frames = [[8, 3, 13, 36], [10, 4, 16, 48], [13, 5, 20, 72], [17, 5, 23, 112], [13, 5, 24, 64], [12, 5, 26, 86], [21, 5, 20, 96], [6, 2, 34, 130], [8, 5, 12, 36], [10, 5, 14, 54], [13, 5, 20, 86]],
		shot = { kind = "ice", startup = 16, active = 2, recovery = 24, speed = 12.0, up = 0.0, gravity = 0.0, radius = 0.2, damage = 56.0, power = 0.45, hitstun = 24, blockstun = 16, height = 1.25, hitstop = 70, push = 4.0, life = 2.0 },
		sup = { type = "beam", name = "hyoga", title = "氷牙穿", radius = 0.34, damage = 285.0, hits = 5, charge = 44, fire = 48, reach = 16.0 },
		ultimate = { name = "zettai", title = "絶対零度", radius = 0.8, finisher = "meteor", mult = 0.92 } },
	wukong = { name = "WUKONG", title = "STAFF KING", walk_f = 3.3, walk_b = 2.7, dash = 12.6, run = 7.4, back = 11.0, jump = 9.8, hop = 6.6, half = 0.34, height = 1.65, air_jumps = 1, air_dashes = 1,
		hp = 950.0, dmg = 0.87, taken = 1.19, reach = 1.24, yscale = 0.92,
		frames = [[6, 3, 11, 31], [7, 3, 13, 41], [10, 5, 17, 62], [15, 5, 21, 96], [11, 5, 23, 56], [10, 5, 23, 76], [18, 4, 19, 86], [5, 2, 31, 124], [6, 5, 10, 31], [8, 5, 12, 47], [11, 5, 17, 76]],
		shot = { kind = "staff", startup = 15, active = 2, recovery = 23, speed = 13.0, up = 0.0, gravity = 0.0, radius = 0.25, damage = 54.0, power = 0.45, hitstun = 24, blockstun = 16, height = 1.1, hitstop = 70, push = 4.0, life = 1.2 },
		sup = { type = "beam", name = "nyoi", title = "如意貫天", radius = 0.3, damage = 260.0, hits = 4, charge = 38, fire = 36, reach = 11.0 },
		ultimate = { name = "seiten", title = "斉天大聖", radius = 0.8, finisher = "meteor", mult = 1.0 } },
	lingyu = { name = "LINGYU", title = "JADE RIBBON", walk_f = 3.1, walk_b = 2.7, dash = 11.8, run = 6.9, back = 10.8, jump = 9.4, hop = 6.4, half = 0.32, height = 1.74, air_jumps = 1, air_dashes = 1,
		hp = 950.0, dmg = 0.98, taken = 1.03, reach = 1.14, yscale = 0.97,
		frames = [[7, 3, 11, 30], [8, 4, 13, 40], [11, 5, 17, 62], [16, 5, 21, 94], [12, 5, 23, 56], [11, 5, 23, 76], [19, 4, 19, 84], [6, 2, 31, 122], [6, 5, 10, 30], [8, 6, 12, 46], [12, 5, 17, 74]],
		shot = { kind = "jade", startup = 14, active = 2, recovery = 18, speed = 9.0, up = 0.0, gravity = 0.0, radius = 0.24, damage = 44.0, power = 0.35, hitstun = 24, blockstun = 16, height = 1.2, hitstop = 55, push = 3.0, life = 7.0, hang = 0.42 },
		sup = { type = "beam", name = "gyokuryu", title = "玉龍綾", radius = 0.5, damage = 265.0, hits = 7, charge = 46, fire = 60, reach = 20.0 },
		ultimate = { name = "houou", title = "百花繚乱", radius = 0.8, finisher = "sky", mult = 0.95 } },
	hitman = { name = "HITMAN", title = "THE CONTRACT", walk_f = 2.9, walk_b = 2.8, dash = 11.2, run = 6.6, back = 11.4, jump = 8.8, hop = 6.0, half = 0.37, height = 1.88, air_jumps = 1, air_dashes = 1,
		hp = 920.0, dmg = 1.46, taken = 0.72, reach = 1.0, yscale = 1.0,
		frames = [[6, 3, 11, 30], [8, 3, 13, 39], [11, 4, 17, 60], [15, 4, 21, 92], [11, 4, 23, 55], [10, 5, 23, 74], [19, 4, 19, 82], [5, 2, 30, 126], [6, 5, 10, 29], [8, 5, 12, 44], [12, 5, 17, 72]],
		shot = { kind = "bullet", startup = 10, active = 2, recovery = 17, speed = 30.0, up = 0.0, gravity = 0.0, radius = 0.1, damage = 38.0, power = 0.25, hitstun = 18, blockstun = 12, height = 1.3, hitstop = 40, push = 2.5, life = 0.9 },
		rocket = { kind = "rocket", startup = 26, active = 2, recovery = 30, speed = 9.0, up = 0.0, gravity = 0.0, radius = 0.4, damage = 125.0, power = 0.8, hitstun = 34, blockstun = 24, height = 1.25, hitstop = 110, push = 8.0, life = 2.4, knockdown = true, recoil = 8.5 },
		sup = { type = "volley", name = "kaisho", title = "掃射終曲", damage = 300.0, charge = 36, count = 10, every = 4 },
		ultimate = { name = "shuen", title = "終焉契約", radius = 0.7, finisher = "sky", mult = 0.62 } },
	jackpot = { name = "JACKPOT", title = "HIGH ROLLER", walk_f = 3.0, walk_b = 2.5, dash = 11.8, run = 6.8, back = 10.2, jump = 9.2, hop = 6.3, half = 0.34, height = 1.40, air_jumps = 1, air_dashes = 1,
		hp = 900.0, dmg = 1.11, taken = 0.90, reach = 0.92, yscale = 0.82,
		frames = [[5, 3, 10, 30], [6, 3, 12, 40], [10, 4, 17, 64], [14, 4, 21, 100], [10, 4, 22, 58], [9, 5, 22, 80], [17, 4, 18, 88], [5, 2, 30, 132], [5, 5, 9, 30], [7, 5, 11, 46], [11, 5, 16, 76]],
		shot = { kind = "coin", startup = 11, active = 2, recovery = 19, speed = 13.0, up = 1.6, gravity = 5.0, radius = 0.18, damage = 48.0, power = 0.35, hitstun = 22, blockstun = 14, height = 1.0, hitstop = 55, push = 3.5, life = 2.0 },
		sup = { type = "volley", name = "daikin", title = "大当たり", damage = 310.0, charge = 36, count = 16, every = 3 },
		ultimate = { name = "allin", title = "一攫千金", radius = 0.8, finisher = "meteor", mult = 0.9 } }
}

const REEL_SYMBOLS: Array[String] = ["coin", "desk", "heart", "skull"]

## The computer's plan: range = distance it wants to keep in neutral, zone = how much it prefers shooting, aggr = offence bias.
const PLANS := {
	raiken = { range = 1.2, zone = 0.12, aggr = 1.1 }, enma = { range = 1.7, zone = 0.3, aggr = 0.95 }, gozan = { range = 1.4, zone = 0.15, aggr = 1.0 },
	kuroha = { range = 1.8, zone = 0.3, aggr = 1.0 }, seiran = { range = 2.6, zone = 0.4, aggr = 0.95 }, hisame = { range = 2.2, zone = 0.25, aggr = 0.9 },
	wukong = { range = 2.0, zone = 0.2, aggr = 1.05 }, lingyu = { range = 3.4, zone = 0.55, aggr = 0.85 }, hitman = { range = 4.6, zone = 0.75, aggr = 0.7 }, jackpot = { range = 2.4, zone = 0.35, aggr = 1.0 }
}

const CLOSE_GAP := 1.25          # under this gap a light plays its close version (jabC, crossC)
const CLOSE_GAPS := { hitman = 1.75 }   # his knife is the normal light, the rifle only for the end of its reach

## Normals (DESIGN_MOVES.md section 3): what hits, and each fighter's own reach and weight on top of the frame data above.
## move = [limb, reach multiplier, extra startup, extra recovery]. weapon = whatever is in the hand (get_point("weapon")).
const STRIKES := {
	raiken = { heavy = ["weapon", 1.0, 0, 0], uppercut = ["weapon", 1.0, 0, 0], airSpike = ["weapon", 1.0, 0, 0], jabC = ["handR", 1.0, 0, 0], crossC = ["handL", 1.0, 0, 0] },
	enma = { jab = ["weapon", 1.0, 0, 0], cross = ["handL", 1.0, 0, 0], sweep = ["weapon", 1.0, 0, 0], heavy = ["weapon", 1.0, 0, 0], uppercut = ["weapon", 1.0, 0, 0], airSpike = ["weapon", 1.0, 0, 0], jabC = ["body", 1.0, 0, 0], crossC = ["footR", 1.0, 0, 0] },
	gozan = { heavy = ["weapon", 1.08, 2, 0], sweep = ["handR", 1.1, 0, 1], axekick = ["body", 1.0, 0, 1], airSpike = ["body", 1.0, 1, 0] },
	kuroha = { jab = ["weapon", 1.04, 0, 0], cross = ["handL", 1.04, 0, 0], jabC = ["weapon", 1.0, 0, 0], crossC = ["handL", 1.0, 0, 0], heavy = ["weapon", 1.04, 0, 1], uppercut = ["body", 1.0, 0, 0] },
	seiran = { jab = ["weapon", 0.97, 0, 0], cross = ["handL", 0.97, 0, 0], heavy = ["weapon", 1.03, -1, 0], uppercut = ["weapon", 1.0, 0, 0], airSpike = ["weapon", 1.0, 0, 0] },
	hisame = { jab = ["weapon", 1.0, 0, 0], cross = ["weapon", 1.0, 0, 0], jabC = ["weapon", 0.8, 0, 0], crossC = ["weapon", 0.8, 0, 0], sweep = ["weapon", 1.05, 0, 0], axekick = ["weapon", 1.0, 0, 0], heavy = ["weapon", 1.04, 0, 1], uppercut = ["weapon", 1.0, 0, 0], airSpike = ["weapon", 1.0, 0, 0] },
	wukong = { jab = ["weapon", 1.06, 0, 0], cross = ["weapon", 1.06, 0, 0], jabC = ["weapon", 0.85, 0, 0], crossC = ["footR", 0.85, 0, 0], sweep = ["weapon", 1.08, 0, 0], heavy = ["weapon", 1.04, 1, 0], uppercut = ["weapon", 1.0, 0, 0], airSpike = ["weapon", 1.0, 0, 0] },
	lingyu = { jab = ["handR", 0.92, 0, 0], cross = ["handL", 0.92, 0, 0], sweep = ["weapon", 1.1, 0, 0], heavy = ["weapon", 1.18, 1, 2], uppercut = ["weapon", 1.0, 0, 0], airSpike = ["weapon", 1.0, 0, 0] },
	hitman = { jab = ["weapon", 1.1, 0, 0], cross = ["weapon", 1.1, 0, 0], jabC = ["weapon", 0.95, 0, 0], crossC = ["weapon", 0.95, 0, 0], heavy = ["weapon", 1.12, 1, 1], uppercut = ["weapon", 0.95, 0, 0], airSpike = ["weapon", 1.0, 0, 0] },
	jackpot = { jab = ["weapon", 1.12, 0, 0], cross = ["weapon", 1.12, 0, 0], jabC = ["handR", 0.95, 0, 0], crossC = ["body", 0.95, 0, 0], heavy = ["weapon", 1.14, 1, 1], uppercut = ["body", 1.0, 0, 0], airSpike = ["body", 1.0, 0, 0] }
}

## The names on the move list: [J J, K, S+K, forward+K, L, S+L, air L]
const MOVE_NAMES := {
	raiken = ["Snap Jab > Body Hook", "Shin Kick", "Spinning Sweep", "Axe Kick", "Vajra Thrust", "Vajra Rising Cut", "Vajra Drop"],
	enma = ["Horn and Knee / Club Poke", "Stamp Kick", "Club Drag", "Overhead Stomp", "Kanabo Upswing", "Golf Swing", "Dead Weight"],
	gozan = ["Palm Shove > Forearm Chop", "Stump Kick", "Ground Slap", "Belly Drop", "Stone Maul", "Twin Palm Scoop", "Boulder Fall"],
	kuroha = ["Twin Feather Slash", "Talon Kick", "Wing Sweep", "Talon Drop", "Black Whirl", "Wing Lift", "Folded Dive"],
	seiran = ["Fan Tap > Snap Cut", "Crescent Kick", "Low Fan Turn", "Heel Drop", "Figure Eight", "Rising Spiral", "Fan Ride"],
	hisame = ["Shaft Blows / Twin Thrust", "Front Kick", "Low Reap", "Vertical Cut", "Full Circle", "Rising Blade", "Falling Point"],
	wukong = ["Staff Jabs / Long Thrust", "Vault Kick", "Low Staff Sweep", "Monkey Stomp", "Back Spin Slam", "Staff Climb Kick", "Stake Drop"],
	lingyu = ["Twin Soft Palms", "Crescent Kick", "Skimming Sword", "Heel Drop", "Sword Command", "Sword Ascent", "Line of the Sword"],
	hitman = ["Knife Work / Muzzle and Stock", "Knee Kick", "Leg Sweep", "Elbow Drop", "Stock Smash and Shot", "Chin Cut", "Knee Drop"],
	jackpot = ["Slap Fit / Keyboard Swings", "Wild Spin Kick", "Seat Slide", "Chair Jump", "Chair Swing", "Headbutt Up", "Belly Flop"]
}
## The ultimates' names on the move list, with the price of the scene: O
const ULT_NAMES := { raiken = "TENRAI", enma = "JIGOKU", gozan = "DAISANGO", kuroha = "YAMIYO", seiran = "TENPU", hisame = "ZETTAI", wukong = "SEITEN", lingyu = "HOUOU", hitman = "SHUEN", jackpot = "ALLIN" }

const HITSTOP := { light = 50, medium = 80, heavy = 120 }

static func _move(c: Dictionary, k: int, id: String, kind: String, limb: String, hitstun: int, blockstun: int, box: Array, extra: Dictionary) -> Dictionary:
	var fr: Array = c.frames[k]
	var weight: String = extra.get("weight", "light" if kind == "light" else ("medium" if kind == "medium" else "heavy"))
	var reach: float = c.reach
	var ys: float = c.yscale
	var m := { id = id, kind = kind, limb = limb, clip = id, startup = int(fr[0]), active = int(fr[1]), recovery = int(fr[2]), damage = float(fr[3]), hitstun = hitstun, blockstun = blockstun,
		box = [box[0] * reach, box[1] * ys, box[2] * ys], height = "mid", push = { light = 3.2, medium = 4.6, heavy = 6.6 }[weight], power = { light = 0.2, medium = 0.4, heavy = 0.65 }[weight],
		hitstop = HITSTOP[weight], meter = { light = 0.07, medium = 0.11, heavy = 0.17 }[weight], guard = { light = 6, medium = 11, heavy = 20 }[weight],
		level = 1, juggle = 1, ideal = 1.05, chip = 0.0, air = false, launch = null, knockdown = false, spike = false, lunge = 0.0, drop = false, armor = 0, linear = false, shot = null }
	m.merge(extra, true)
	m.ideal *= reach
	return m

static func moves_of(id: String) -> Dictionary:
	var c: Dictionary = CHARACTERS[id]
	var hand := "handR"
	var out := {
		jab = _move(c, 0, "jab", "light", "handR", 18, 12, [1.2, 1.15, 1.7], { level = 1, linear = true }),
		cross = _move(c, 1, "cross", "light", "handL", 20, 14, [1.3, 1.1, 1.7], { level = 2, linear = true }),
		roundhouse = _move(c, 2, "roundhouse", "medium", "footR", 24, 16, [1.45, 0.8, 1.75], { level = 3, ideal = 1.1, juggle = 2 }),
		heavy = _move(c, 3, "heavy", "heavy", hand, 28, 19, [1.45, 0.8, 1.75], { level = 4, ideal = 1.1, juggle = 3, lunge = 2.5, linear = true }),
		sweep = _move(c, 4, "sweep", "medium", "footR", 30, 15, [1.55, 0.0, 0.45], { level = 4, height = "low", knockdown = true, ideal = 1.2, juggle = 3 }),
		uppercut = _move(c, 5, "uppercut", "heavy", hand, 46, 18, [1.2, 0.5, 2.5], { level = 5, launch = { vx = 0.9, vy = 11.0 }, ideal = 0.9, juggle = 2, linear = true }),
		axekick = _move(c, 6, "axekick", "heavy", "footR", 30, 15, [1.35, 0.3, 2.3], { level = 4, height = "overhead", ideal = 1.05, juggle = 3, lunge = 3.0, drop = true, linear = true }),
		airPunch = _move(c, 8, "airPunch", "light", "handR", 20, 12, [1.25, 0.0, 1.9], { level = 1, air = true, height = "overhead", ideal = 0.9 }),
		airKick = _move(c, 9, "airKick", "medium", "footR", 22, 15, [1.35, 0.2, 1.8], { level = 2, air = true, height = "overhead", ideal = 0.95, juggle = 2 }),
		airSpike = _move(c, 10, "airSpike", "heavy", hand, 34, 18, [1.35, -0.7, 1.8], { level = 3, air = true, height = "overhead", ideal = 0.95, spike = true, juggle = 1 })
	}
	out["throw"] = _move(c, 7, "throw", "throw", "handR", 40, 0, [1.0, 0.4, 1.6], { level = 9, height = "throw", ideal = 0.85, meter = 0.2 })
	# the close lights share the far ones' frames; only the picture and the limb differ
	for base in ["jab", "cross"]:
		out[base + "C"] = out[base].duplicate(true)
		out[base + "C"].clip = base + "C"
	var strikes: Dictionary = STRIKES.get(id, {})
	for mid in strikes:
		var st: Array = strikes[mid]
		var m: Dictionary = out[mid]
		m.limb = st[0]; m.box = [m.box[0] * st[1], m.box[1], m.box[2]]; m.ideal *= st[1]
		m.startup += st[2]; m.recovery += st[3]
	if id == "enma":
		out.heavy.armor = 1; out.heavy.box = [1.6, 0.6, 1.95]; out.heavy.push = 8.5
	if id == "gozan":
		# command throw: long grab, slow and very punishable on a miss, cannot be escaped, never catches a jumper
		out["throw"].box = [1.6, 0.4, 1.7]; out["throw"].ideal = 1.45; out["throw"].command = true; out["throw"].clip = "sig1"
	return out

## Rows for the move list screen.
static func move_list(id: String) -> Array:
	var c: Dictionary = CHARACTERS[id]
	var row := func(n: String, input: String, kind: String, note: String) -> Dictionary: return { name = n, input = input, kind = kind, note = note }
	var own: Array = {
		raiken = [row.call("Storm Orb", "U", "special", "fast straight shot, also in the air"), row.call("Storm Cancel", "Shift on contact", "signature", "1/2 bar, flashes blue, dashes in")],
		enma = [row.call("Oni Spear", "U", "special", "arcing throw, the ground burns for 2 s"), row.call("Iron Skin", "L", "signature", "the heavy swallows one hit")],
		gozan = [row.call("Boulder", "U", "special", "lobbed rock"), row.call("Stone Wall", "S + U", "signature", "blocks shots, breaks after two hits"), row.call("Mountain Grip", "J + K", "throw", "1.6 m command throw, jump it")],
		kuroha = [row.call("Black Feather", "U", "special", "quick shot"), row.call("Feather Clone", "E", "signature", "teleport leaves a decoy"), row.call("Substitution", "E while hit", "escape", "once a round, 1/2 bar, behind")],
		seiran = [row.call("Tornado", "U", "special", "slow, lifts"), row.call("Fan Return", "H just in time", "signature", "sends shots back")],
		hisame = [row.call("Ice Shard", "U", "special", "straight shot"), row.call("Frost Field", "S + U", "signature", "slows dashes for 4 s"), row.call("Still Water", "back + U", "signature", "counter stance, a throw beats it")],
		wukong = [row.call("Staff Toss", "U", "special", "short range shot"), row.call("Ruyi Extend", "S + U", "signature", "3 m poke"), row.call("Hair Clone", "back + U", "signature", "repeats your last blow, vanishes if hit")],
		lingyu = [row.call("Jade Orb", "U", "special", "flies then hangs, two at most"), row.call("Recall", "S + U", "signature", "the orbs fly back")],
		hitman = [row.call("Rifle", "U", "special", "6 rounds, then reload"), row.call("Aimed Burst", "S + U", "signature", "laser line, then 3 rounds"), row.call("Bazooka", "back + U", "signature", "2 rounds, knocks him back")],
		jackpot = [row.call("Coin Flick", "U", "special", "arcing coin"), row.call("Reels", "S + U", "signature", "60 health: coin rain, desk slam, heal or dud")]
	}[id]
	var names: Array = MOVE_NAMES[id]
	var out: Array = [
		row.call(names[0], "J, J", "light", "close and far versions"), row.call(names[1], "K", "medium", "catches a sidestep"), row.call(names[4], "L", "heavy", "lunging blow"),
		row.call(names[2], "S + K", "medium", "low, knocks down"), row.call(names[5], "S + L", "heavy", "launcher, jump to follow or E to pursue"), row.call(names[3], "forward + K", "heavy", "overhead"),
		row.call("Throw", "J + K", "throw", "beats guard, press J + K to escape"), row.call("Air Strikes", "J / K in air", "air", "follow a launch"), row.call(names[6], "L in air", "air", "spike bounces off the ground"),
		row.call("Sidestep", "S, S or H + Shift", "defence", "evades straight blows and shots"), row.call("Cancel", "Shift on contact", "energy", "1/2 bar"),
		row.call("Teleport", "E", "movement", "behind the opponent, costs 1/2 bar"), row.call("Escape", "E while hit", "escape", "once a round, 1 bar"), row.call("Charge", "hold Space", "energy", "builds meter"), row.call("Guard", "H or hold back", "defence", "crouch to block lows")]
	out.append_array(own)
	out.append(row.call(c.sup.name.capitalize() + " " + c.sup.title, "I", "super", "1 bar"))
	out.append(row.call(ULT_NAMES[id] + " " + c.ultimate.title, "O", "ultimate", "3 bars; answer theirs with yours for the double ultimate"))
	return out
