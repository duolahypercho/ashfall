extends RefCounted
## Pictures of the interface around the ultimates, in the real game and in both arenas.
##   GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "size=1280x720" @ui/look_moves.gd

const Shot := preload("shot.gd")

var lab: Node
var ui: Node
var game: Node
var arena := 0

func _shot(name: String) -> void: await Shot.grab(lab, name, Vector2i(1920, 1080))

func _setup(a: String, b: String) -> void:
	Core.events.emit("match:reset", {})
	game.set_mode("training"); game.select(0, a); game.select(1, b)
	game.skip_intro({ gap = 3.0, meter = 3.0 })
	# a new fight starts in the first arena: go to the wanted one afterwards
	if arena == 1: game.sim.stage = 1; Core.events.emit("stage:enter", { stage = 1 })
	await lab.step(20)

func _until_part(name: String, extra := 0) -> void:
	for k in 900:
		var cine: Variant = game.sim.cine
		if cine != null and cine.has_method("part_name") and cine.part_name() == name: break
		await lab.step(1)
	await lab.step(extra)

func _finish() -> void:
	for k in 1200:
		if game.sim.cine == null: break
		await lab.step(1)
	await lab.step(30)

func run(l: Node) -> void:
	lab = l; ui = Core.mod.ui; game = Core.mod.game
	for stage in 2:
		var tag := "" if stage == 0 else "-hollow"
		arena = stage
		await _setup("hitman", "jackpot")
		await lab.step(60)
		game.sim.fighters[0].hp = 640.0; game.sim.fighters[1].hp = 210.0; game.sim.fighters[1].combo = 6; game.sim.fighters[1].combo_damage = 190.0
		await lab.step(8)
		await _shot("hud-stage" + tag)
		# the second fighter opens: the first one is asked
		await _setup("enma", "kuroha")
		game.input.press(1, "ultimate"); await lab.step(7)
		lab.check(ui.answer.who == 0, "player 1 was not asked (%d)" % ui.answer.who)
		await _shot("answer" + tag)
		game.input.press(0, "ultimate"); await lab.step(14)
		lab.check(game.sim.cine != null and game.sim.cine.dual, "the answer did not make a double ultimate")
		lab.check(ui.answer.who < 0, "the prompt stays after the answer")
		await _shot("dual-card" + tag)
		await _until_part("dualLock", 45)
		await _shot("dual-lock" + tag)
		await _finish()
		lab.check(game.sim.stage == 1 - stage, "the arena did not change")
		await _setup("raiken", "lingyu")
		game.input.press(0, "ultimate"); await lab.step(30)
		lab.check(ui.answer.who == 1, "player 2 was not asked (%d)" % ui.answer.who)
		await _shot("answer-p2" + tag)
		await _until_part("ultIn")
		lab.check(ui.answer.who < 0, "the prompt outlives its window")
		await _finish()
	arena = 0
	await _setup("hisame", "hitman")
	game.pause(true); await lab.step(5)
	ui.menus.root("pause"); ui.menus.open("moves"); await lab.step(3)
	await _shot("moves-hisame")
	ui.menus.command("right"); await lab.step(2)
	await _shot("moves-hitman")
	game.pause(false)
	Core.events.emit("match:reset", {})
