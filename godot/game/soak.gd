extends RefCounted
## All 45 pairings, computer against computer, rules only.   LAB_TIMEOUT=900 python3 tools/lab.py "only=game headless" @game/soak.gd
## Environment: SOAK_MATCHES per pairing (default 14, sides alternate), SOAK_SEED, SOAK_LEVEL 0..3, SOAK_TUNE, SOAK_SHARD "k/n" to split the work over processes (prints RAW lines).

const R := preload("res://game/roster.gd")
const K := preload("res://game/consts.gd")
const Sim := preload("res://game/sim.gd")
const AI := preload("res://game/ai.gd")

var bad: Array[String] = []
var longest_wait := 0
var longest_quiet := 0
var longest_state := {}
var releases := 0
var ticks := 0
var uses := {}
var tune := {}          # SOAK_TUNE "id:damage:taken,..." tries a balance change without editing the roster

## Plays one match, best of three. Returns 0 or 1 for the winner, -1 for a draw.
func play(ids: Array, seed_value: int, level: Dictionary) -> int:
	var sim := Sim.new(seed_value, ids)
	for f in sim.fighters:
		if tune.has(f.id):
			f.c = f.c.duplicate(); f.c.dmg *= tune[f.id][0]; f.c.taken *= tune[f.id][1]
	var ais := [AI.new(sim, 0, seed_value), AI.new(sim, 1, seed_value)]
	for a in ais: a.level = level
	sim.damage_rate = 0.85
	var wins := [0, 0]
	var meters := [0.0, 0.0]
	for round_i in 5:
		sim.reset()
		for k in 2:
			sim.fighters[k].meter = meters[k]; ais[k].reset(); sim.pads[k].clear()
		var same := [["", 0], ["", 0]]
		var quiet := 0
		var last_hp := [0.0, 0.0]
		var t := 0
		while t < K.ROUND_TIME * 60:
			ais[0].update(); ais[1].update()
			sim.step()
			ticks += 1
			# the clock stands still during super flashes and ultimates, as in the game
			if sim.cine == null and sim.freeze_t == 0: t += 1
			var down := false
			for k in 2:
				var f: RefCounted = sim.fighters[k]
				if not is_finite(f.x + f.y + f.vx + f.vy + f.hp + f.meter) or absf(f.x) > 12.001 or f.y < -0.000001 or f.y > 9.0:
					if bad.size() < 20: bad.append("out of bounds: %s x %f y %f %s (seed %d %s)" % [f.id, f.x, f.y, f.state, seed_value, ids])
				var s: Array = same[k]
				if s[0] == f.state: s[1] += 1
				else:
					s[0] = f.state; s[1] = 0
				if not (f.state in ["idle", "walk", "crouch", "block", "charge"]):
					longest_state[f.state] = maxi(longest_state.get(f.state, 0), s[1])
					if s[1] == 600 and bad.size() < 20: bad.append("stuck: %s in %s (seed %d %s)" % [f.id, f.state, seed_value, ids])
				if f.hp <= 0.0: down = true
			var hurt: bool = sim.fighters[0].hp != last_hp[0] or sim.fighters[1].hp != last_hp[1]
			last_hp = [sim.fighters[0].hp, sim.fighters[1].hp]
			quiet = 0 if hurt or sim.cine != null else quiet + 1
			longest_quiet = maxi(longest_quiet, quiet)
			if sim.projectiles.size() > 40 or sim.beams.size() > 4:
				bad.append("leak %d %d (seed %d %s)" % [sim.projectiles.size(), sim.beams.size(), seed_value, ids])
				break
			if down: break
		var a: RefCounted = sim.fighters[0]; var b: RefCounted = sim.fighters[1]
		var ra: float = a.hp / a.max_hp; var rb: float = b.hp / b.max_hp
		if ra > rb: wins[0] += 1
		elif rb > ra: wins[1] += 1
		meters = [a.meter, b.meter]
		if wins[0] >= 2 or wins[1] >= 2: break
	longest_wait = maxi(longest_wait, sim.max_locked)
	for key in sim.counts:
		if key.begins_with("signature/") or key.begins_with("super/") or key.begins_with("ultimate/") or key.begins_with("clash/") or key.begins_with("tech/") or key.begins_with("lock/") or key.begins_with("dual/"):
			uses[key] = uses.get(key, 0) + sim.counts[key]
	sim.dispose()
	return 0 if wins[0] > wins[1] else (1 if wins[1] > wins[0] else -1)

func run(lab) -> void:
	var n := int(OS.get_environment("SOAK_MATCHES")) if OS.get_environment("SOAK_MATCHES") != "" else 14
	var shard := OS.get_environment("SOAK_SHARD")
	var k0 := int(shard.get_slice("/", 0)) if shard != "" else 0
	var shards := int(shard.get_slice("/", 1)) if shard != "" else 1
	var level: Dictionary = AI.LEVELS[int(OS.get_environment("SOAK_LEVEL")) if OS.get_environment("SOAK_LEVEL") != "" else 2]
	for part in OS.get_environment("SOAK_TUNE").split(",", false):
		var q := part.split(":"); tune[q[0]] = [float(q[1]), float(q[2])]
	var seed0 := 1000 + (int(OS.get_environment("SOAK_SEED")) * 100000)
	var t0 := Time.get_ticks_msec()
	var score := {}; var games := {}
	for id in R.IDS:
		score[id] = 0.0; games[id] = 0
	var pair := -1
	for i in R.IDS.size():
		for j in range(i + 1, R.IDS.size()):
			pair += 1
			if pair % shards != k0: continue
			var w := 0.0
			for m in n:
				var swap := m % 2 == 1
				var ids := [R.IDS[j], R.IDS[i]] if swap else [R.IDS[i], R.IDS[j]]
				var win := play(ids, seed0 + pair * 100 + m, level)
				w += 0.5 if win < 0 else (1.0 if (win == 0) != swap else 0.0)
			score[R.IDS[i]] += w; score[R.IDS[j]] += n - w
			games[R.IDS[i]] += n; games[R.IDS[j]] += n
			print("RAW %s %s %.1f %d" % [R.IDS[i], R.IDS[j], w, n])
	var out := []
	for id in R.IDS:
		if games[id] == 0: continue
		var rate: float = 100.0 * score[id] / games[id]
		out.append("%s %.1f%%" % [id, rate])
		if shard == "": lab.check(rate >= 40.0 and rate <= 60.0, "%s wins %.1f%%, outside 40..60" % [id, rate])
	print("WINS  ", ", ".join(out))
	print("WAIT  %d ticks (%.2f s), limit %d" % [longest_wait, longest_wait / 60.0, K.MAX_LOCK])
	print("QUIET %.1f s without anyone losing health" % (longest_quiet / 60.0))
	print("STATE longest frames in one state: ", longest_state)
	print("USES  ", uses)
	print("TIME  %d sim ticks in %.1f s" % [ticks, (Time.get_ticks_msec() - t0) / 1000.0])
	for b in bad: lab.check(false, b)
	lab.check(longest_wait <= K.MAX_LOCK, "a defender waited %d ticks" % longest_wait)
