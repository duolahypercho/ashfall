extends RefCounted
## Do shadows and the ground survive a long fight: FIGHT_S seconds of computer against computer, then pictures and the shadow books.
func run(lab: Node) -> void:
	var secs := int(OS.get_environment("FIGHT_S")) if OS.has_environment("FIGHT_S") else 45
	Core.mod.game.set_mode("demo"); Core.mod.game.start()
	for i in secs / 15:
		await lab.step(900)
		await lab.snap("long-shadow-%d" % i, 0.7)
		var s: Dictionary = Core.mod.vsm.stats
		print("after %d s: places %s of 1048576, dropped %s, skipped %s, failed %s, casters %s" % [(i + 1) * 15, s.get("places"), s.get("dropped"), s.get("skipped"), s.failed, s.casters])
