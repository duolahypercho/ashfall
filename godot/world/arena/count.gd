extends RefCounted
## python3 tools/lab.py "only=arena,dirt,game size=1280x720 who=enma vs=lingyu" @world/arena/count.gd
## Computer against computer for 60 s with the meter held under an ultimate: what the normal moves do to the map.
## Counted when each round ends (ruins stay broken for the whole match): broken / damaged but standing.

var rounds := []

func tally() -> String:
	var broken := 0; var cracked := 0
	for t in Core.mod.arena.breakables[0].things:
		if t.level >= 2: broken += 1
		elif t.level == 1: cracked += 1
	return "%d broken + %d cracked" % [broken, cracked]

func run(lab: Node) -> Variant:
	var g: Node = Core.mod.game
	g.select(0, str(lab._opts.get("who", "enma"))); g.select(1, str(lab._opts.get("vs", "lingyu")))
	g.set_mode("demo"); g.start(); g.skip_intro(); g._ai_on = [true, true]
	Core.events.on("round:end", func(_e): rounds.append([snappedf(Core.time.real, 1.0), tally()]))
	var seen := {}
	for type in ["hit", "projectile:end", "super:start", "beam:start", "wallbounce", "groundbounce", "knockdown"]:
		Core.events.on(type, func(e):
			var key: String = type + ("(heavy)" if type == "hit" and e.power >= 0.5 else "")
			seen[key] = seen.get(key, 0) + 1)
	var t0 := Core.time.real
	while Core.time.real - t0 < 60.0:
		for f in g.sim.fighters: f.meter = minf(f.meter, 1.9)
		await lab.skip(1.0)
		for i in 2: g._ai_on[i] = true
	await lab.step(120)
	await lab.snap("arena-count-%s" % lab._opts.get("who", "enma"))
	lab.cam([Vector3(0, 7.5, 13.0), Vector3(0, 0, -2.5), 42.0]); await lab.step(20)
	await lab.snap("arena-count-%s-over" % lab._opts.get("who", "enma"))
	return "%s vs %s: round ends %s; after 60 s %s; events %s" % [g.sim.fighters[0].id, g.sim.fighters[1].id, str(rounds), tally(), str(seen)]
