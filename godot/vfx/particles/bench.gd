extends RefCounted
## GPU time in the heavy windows of the scripted fight. Run it twice and compare:
## python3 tools/lab.py "only=particles size=2560x1440" @vfx/particles/bench.gd
## python3 tools/lab.py "only=particles size=2560x1440 off=particles" @vfx/particles/bench.gd
## particles.sim and particles.smoke are this module's own passes; opaque, backdrop and transparent hold its draws (with the stand-ins' sky).

func run(lab) -> Variant:
	var out := {}
	await lab.skip(0.2)
	out.idle = _pick(await lab.bench(60))
	await lab.until("block")
	out.block = _pick(await lab.bench(60))
	await lab.until("beam:start", 2)
	out.beam = _pick(await lab.bench(90))
	await lab.until("groundbounce", 2, 60.0)
	out.slam = _pick(await lab.bench(90))
	return out

func _pick(r: Dictionary) -> Dictionary:
	var o := {}
	for k in r:
		if k.begins_with("particles") or k in ["opaque", "opaque raw", "backdrop", "transparent", "= gpu frame", "= cpu update"]: o[k] = r[k]
	return o
