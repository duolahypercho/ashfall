extends RefCounted
## Pictures of every screen, for looking at. Size with the lab's size= option.
##   GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "only=ui,game size=1920x1080" @ui/look.gd

const Shot := preload("shot.gd")

var lab: Node
var ui: Node
var tag := ""

func _shot(name: String) -> void: await Shot.grab(lab, name + tag, Core.out_size)

func run(l: Node) -> void:
	lab = l; ui = Core.mod.ui
	if Core.out_size.x != 1920: tag = "-%d" % Core.out_size.x
	var game: Node = Core.mod.game
	var glyphs := ""
	for ch in "灰燼ノ拳雷鬼岳鴉嵐氷猿玉殺賭闘士選択技表設定一時停止難易度激突対決勝引分返追撃崩完抜第戦":
		if not preload("kit.gd").font("jp").has_char(ch.unicode_at(0)): glyphs += ch
	lab.check(glyphs == "", "the Japanese font has no " + glyphs)
	game.title(); await lab.step(40)
	ui.menus.command("back"); await lab.step(3)
	await _shot("title")
	ui.menus.command("confirm"); await lab.step(5)
	await _shot("modes")
	ui.menus.command("confirm"); await lab.step(3)
	await _shot("difficulty")
	ui.menus.command("confirm"); await lab.step(3)
	ui.menus.command("down"); ui.menus.command("right"); ui.menus.command("up"); ui.menus.command("down")
	await _shot("select-p1")
	ui.menus.command("confirm"); await lab.step(3)
	ui.menus.command("right"); ui.menus.command("right"); ui.menus.command("up"); await lab.step(2)
	await _shot("select-p2")
	ui.menus.root("modes"); ui.menus.open("moves"); await lab.step(3)
	await _shot("moves")
	ui.menus.command("right"); ui.menus.command("right"); await lab.step(2)
	await _shot("controls")
	ui.menus.root("modes"); ui.menus.open("settings"); await lab.step(3)
	ui.menus.command("down"); ui.menus.command("down")
	await _shot("settings")
	ui.menus.close()

	game.set_mode("cpu"); game.select(0, "hitman"); game.select(1, "jackpot"); game.skip_intro({ gap = 4.0, meter = [3.0, 1.4] })
	game.sim.hitstop = 1e6
	await lab.step(10)
	var s: Dictionary = game.state
	game.sim.fighters[0].hp = 610.0; game.sim.fighters[0].recover = 700.0; game.sim.fighters[1].hp = 180.0; game.sim.fighters[1].recover = 180.0
	game.sim.fighters[0].combo = 7; game.sim.fighters[0].combo_damage = 214.0; game.sim.fighters[0].ammo = 4; game.sim.fighters[1].wins = 1
	s.players[1].wins = 1
	game.sim.fighters[1].tag = { text = "COUNTER", t = 0 }
	await lab.step(3)
	lab.fire("signature", { f = 1, id = "reels", phase = "start", symbols = ["coin", "coin", "coin"], result = "coins", pos = Vector3.ZERO })
	await lab.step(6)
	lab.fire("signature", { f = 1, id = "reels", phase = "stop1", symbol = "coin", pos = Vector3.ZERO })
	lab.fire("signature", { f = 1, id = "reels", phase = "stop2", symbol = "coin", pos = Vector3.ZERO })
	await lab.step(6)
	await _shot("hud")
	lab.fire("signature", { f = 1, id = "reels", phase = "stop3", symbol = "coin", pos = Vector3.ZERO })
	lab.fire("signature", { f = 1, id = "reels", phase = "result", result = "coins", pos = Vector3.ZERO })
	game.sim.fighters[0].ammo = 0
	lab.fire("signature", { f = 0, id = "reload", phase = "start", dur = 1.6, pos = Vector3.ZERO })
	await lab.step(30)
	await _shot("hud-reels")
	game.sim.clash = { p = 0.62, pos = Vector3(0.6, 1.2, 0), t = 30, dur = 95 }
	await lab.step(2)
	lab.fire("clash", { pos = Vector3(0.6, 1.2, 0), power = 1.0, hold = true })
	await lab.step(2)
	await _shot("clash")
	game.sim.clash = null
	game.skip_intro({ gap = 4.0, meter = 3.0 }); game.sim.hitstop = 1e6
	await lab.step(5)
	lab.fire("super:start", { f = 0, name = "kaisho", title = "掃射終曲", tier = 1 })
	await lab.step(18)
	await _shot("super")
	ui.show_.clear()
	lab.fire("super:start", { f = 1, name = "allin", title = "一攫千金", tier = 2 })
	await lab.step(10)
	await _shot("ultimate-veil")
	await lab.step(24)
	await _shot("ultimate-card")
	ui.show_.clear()
	for a in [["ROUND 1", ""], ["FIGHT", ""], ["K.O.", ""], ["HITMAN  VS  JACKPOT", "THE CONTRACT  —  HIGH ROLLER"], ["JACKPOT WINS", "PERFECT"]]:
		ui.show_.announce(a[0], a[1]); await lab.step(16)
		await _shot("announce-" + str(a[0]).to_lower().replace(".", "").replace(" ", "").substr(0, 6))
		ui.show_.clear_announce()
	game.pause(true); await lab.step(5)
	await _shot("pause")
	game.pause(false); await lab.step(3)
	ui.settings.set_value("perf", true); await lab.step(45)
	await _shot("perf")
	ui.settings.set_value("perf", false)
	s.phase = "result"; game.sim.fighters[0].wins = 0; game.sim.fighters[1].wins = 2; s.mode = "cpu"
	game._flow = { step = "result", t = 0.0, winner = 1 }
	await lab.step(60)
	await _shot("result")
