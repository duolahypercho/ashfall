extends RefCounted
## Contact sheets of every event of the stand-in game's script.
##   python3 tools/lab.py "only=energy" @vfx/energy/test_script.gd

const OPT := { cols = 4, width = 480 }

func run(lab) -> void:
	await lab.until("dash", 2); await lab.sheet("energy-s01-dash", 4, 3, OPT)
	await lab.until("hit", 1); await lab.sheet("energy-s02-hit-light", 4, 2, OPT)
	await lab.until("move:active", 1); await lab.until("hit", 1); await lab.until("move:active", 0); await lab.sheet("energy-s03-hit-medium", 4, 2, OPT)
	await lab.until("hit", 1); await lab.sheet("energy-s04-hit-heavy", 8, 2, OPT)
	await lab.until("teleport", 0); await lab.sheet("energy-s05-teleport", 8, 2, OPT)
	await lab.until("block", 1); await lab.sheet("energy-s06-block", 8, 2, OPT)
	await lab.until("charge:start", 30); await lab.sheet("energy-s07-charge", 4, 10, OPT)
	await lab.until("powerup", 1); await lab.sheet("energy-s08-powerup", 8, 3, OPT)
	await lab.until("projectile:spawn", 1); await lab.sheet("energy-s09-projectiles", 8, 4, OPT)
	await lab.until("super:start", 2); await lab.sheet("energy-s10-super-start", 8, 8, OPT)
	await lab.until("beam:start", 1); await lab.sheet("energy-s11-beam", 8, 4, OPT)
	await lab.until("beam:end", 1); await lab.sheet("energy-s12-beam-end", 8, 3, OPT)
	await lab.until("super:start", 6); await lab.sheet("energy-s13-ultimate", 8, 8, OPT)
	await lab.until("super:beat", 1); await lab.sheet("energy-s14-slam", 8, 4, OPT)
