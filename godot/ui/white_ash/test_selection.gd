extends RefCounted
## Run through the real menus with the fighter module present.
## python3 tools/lab.py "only=game,ui,fighters,audio size=1280x720" @ui/white_ash/test_selection.gd
const K := preload("res://ui/kit.gd")
var _m: Control
var _fighters: Node

func _versus(lab: Node) -> void:
	Core.mod.game.title()
	await lab.step(8)
	_m.command("down")
	_m.command("confirm")
	lab.check(_m.screen == "select" and _m._step == 0, "expected the two-player grid")

func _focus(id: String) -> void:
	_m._set_focus(K.IDS.find(id), false)

func _wait(lab: Node) -> void:
	var until := Time.get_ticks_msec() + 30000
	while (_m._loading or not _fighters.selection_ready()) and Time.get_ticks_msec() < until:
		await lab.step()
	lab.check(not _m._loading and _fighters.selection_ready(), "timed out draining fighter requests")

func _check_empty(lab: Node) -> void:
	lab.check(_fighters._staged.is_empty() and _fighters._wanted.is_empty() and _fighters._reading == "", "selection retained an extra fighter")
	lab.check(not _fighters.is_processing(), "loader still runs after selection")

func _check_fight(lab: Node, first: String, second: String) -> void:
	lab.check(_m.screen == "" and Core.mod.game.state.phase in ["intro", "fight"], "did not start a round")
	lab.check(Core.fighter_ids[0] == first and Core.fighter_ids[1] == second, "wrong pair " + str(Core.fighter_ids))
	for i in 2:
		var v: Node = _fighters.views[i]
		lab.check(v.has_model and v.id == Core.fighter_ids[i], "fighter missing its model")
	_check_empty(lab)

func run(lab: Node) -> void:
	Core.get_window().gui_disable_input = true
	_m = Core.mod.ui.menus
	_fighters = Core.mod.fighters
	await _versus(lab)
	for i in 9:
		_focus(K.IDS[i])
		await lab.step()
	lab.check(_fighters._staged.is_empty() and _fighters._reading == "", "rapid navigation initiated a load")
	_focus("gozan")
	_m.command("confirm")
	_focus("hitman")
	_m.command("confirm")
	lab.check(_m._loading, "cold picks should show loading")
	_m.command("right")
	_m.command("confirm")
	lab.check(_m._picks == ["gozan", "hitman"] and _m.items[_m.focus].id == "hitman", "unexpected change during loading")
	_m.command("back")
	lab.check(_m._step == 1 and not _m._loading and _m._picks[1] == "", "back should cancel the second pick")
	_m.command("back")
	_m.command("back")
	await _wait(lab)
	_check_empty(lab)
	lab.check(Core.mod.game.state.phase == "title" and _m.screen == "modes", "cancel started the game")
	print("SELECT rapid hover, double confirm and cancel OK")
	_m.command("confirm")
	_focus("gozan")
	var begin := Time.get_ticks_usec()
	await lab.step(16)
	await _wait(lab)
	lab.check(_fighters._staged.has("gozan"), "hover did not prepare the model")
	_m.command("confirm")
	_focus("hitman")
	await lab.step(16)
	await _wait(lab)
	lab.check(_fighters._staged.size() == 2 and _fighters._staged.has("hitman"), "did not stage both fighters")
	var confirm := Time.get_ticks_usec()
	_m.command("confirm")
	await _wait(lab)
	var end := Time.get_ticks_usec()
	_check_fight(lab, "gozan", "hitman")
	print("SELECT Gozan Hitman hover %.1f ms confirm %.1f ms" % [(confirm - begin) * .001, (end - confirm) * .001])
	await lab.step(5)
	await _versus(lab)
	_focus("jackpot")
	_m.command("confirm")
	_focus("jackpot")
	_m.command("confirm")
	lab.check(_m._loading and _fighters._wanted.size() == 1, "mirror should queue one cold model")
	await _wait(lab)
	_check_fight(lab, "jackpot", "jackpot")
	lab.check(_fighters.views[0]._model_scene == _fighters.views[1]._model_scene, "duplicate mirror scene")
	print("SELECT cold mirror OK")
	await lab.step(5)
	await _versus(lab)
	var original: Node3D = _fighters.views[0]._body
	var warm := Time.get_ticks_usec()
	_m.command("confirm")
	_m.command("confirm")
	lab.check(not _m._loading, "warm picks should be ready")
	lab.check(is_instance_valid(original) and original == _fighters.views[0]._body, "unchanged pick was rebuilt")
	_check_fight(lab, "jackpot", "jackpot")
	print("SELECT warm mirror %.1f ms" % [(Time.get_ticks_usec() - warm) * .001])
	await lab.step(5)
