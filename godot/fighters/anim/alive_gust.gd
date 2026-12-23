extends RefCounted
## One gust crossing two fighters: eight pictures 0.15 s apart, and how far each one's loose tips travel while it passes.
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=1200x600 off=motion_blur,taa" @fighters/anim/alive_gust.gd
## Writes .snaps/alive-gust.png (two pictures a row). ALIVE_PAIR: left:right (lingyu:raiken). ALIVE_ALL=1: numbers for all ten.

const Wind := preload("res://world/wind.gd")
const Roster := preload("res://game/roster.gd")
const DT := 1.0 / 60.0

var lab: Node
var f

func run(l) -> void:
	lab = l
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3(-1.4, 0, 0), Vector3(1.4, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	f = Core.mod.fighters
	if OS.get_environment("ALIVE_ALL") == "1":
		for k in range(0, Roster.IDS.size(), 2): await _pair([Roster.IDS[k], Roster.IDS[k + 1]], false)
		return
	await _pair(Array((OS.get_environment("ALIVE_PAIR") if OS.has_environment("ALIVE_PAIR") else "lingyu:raiken").split(":")), true)

func _place(ids: Array) -> void:
	for i in 2:
		f.views[i].position = Vector3(-1.4 + 2.8 * i, 0, 0)
		f.views[i].facing = -1.0 if i else 1.0

## Tips in the world, less the walking about of the root they hang from.
func _tips(v) -> Array:
	var sk: Skeleton3D = v._skel
	return v._cloth.chains.map(func(c): return (sk.get_bone_global_pose(c.bones[c.bones.size() - 1]) * Vector3(0, -0.12 if c.long > 0.2 else -0.06, 0)) - sk.get_bone_global_pose(c.anchor).origin)

## The furthest each kind of loose thing has been from where it hung at the start.
func _note(far: Array, rest: Array, n: int) -> void:
	for i in 2:
		var now := _tips(f.views[i])
		var chains: Array = f.views[i]._cloth.chains
		for k in now.size():
			var d: float = (now[k] as Vector3).distance_to(rest[i][k])
			var key: String = chains[k].kind if chains[k].long > 0.2 or chains[k].kind != "hair" else "short hair"
			if d > float(far[i].get(key, [0.0, 0])[0]): far[i][key] = [d, n]

func _pair(ids: Array, pictures: bool) -> void:
	for i in 2:
		f.rebuild(i, ids[i])
		f.views[i].other = null
		f.views[i].play("idle", { fade = 0.0, restart = true })
	_place(ids)
	Wind._next = 1e9
	Wind._born = Vector2(-99.0, -99.0)
	await lab.step(150)
	var rest: Array = [_tips(f.views[0]), _tips(f.views[1])]
	var far: Array = [{}, {}]
	lab.cam([Vector3(0.0, 1.15, 4.7), Vector3(0.0, 0.95, 0), 36.0])
	# the same four seconds with no gust first: what the stance itself moves
	var still: Array = [{}, {}]
	for n in 240:
		_place(ids)
		await lab.step(1)
		_note(still, rest, n)
	Wind.gust()
	var out := Image.create(1200, 1200, false, Image.FORMAT_RGB8)
	# the front needs about 1.4 s from where it sets out to the left fighter
	var first := 84
	var shot := 0
	var top := [0.0, 0.0]
	for n in 240:
		_place(ids)
		for i in 2: top[i] = maxf(top[i], f.views[i]._face._sway.length())
		if pictures and n >= first and (n - first) % 9 == 0 and shot < 8:
			var img: Image = await lab.image()
			img.resize(600, 300, Image.INTERPOLATE_LANCZOS)
			out.blit_rect(img, Rect2i(0, 0, 600, 300), Vector2i(shot % 2 * 600, shot / 2 * 300))
			shot += 1
		else: await lab.step(1)
		_note(far, rest, n)
	for i in 2:
		var line := PackedStringArray()
		for key: String in far[i]: line.append("%s %.0f cm at %.2f s (no gust %.0f)" % [key, far[i][key][0] * 100.0, far[i][key][1] * DT, still[i].get(key, [0.0])[0] * 100.0])
		var extra := ""
		if f.views[i]._face.LOOSE_TOPS.has(ids[i]): extra = ", top %.1f cm" % (top[i] * 100.0)
		print("%s (%s): %s%s" % [ids[i], "left" if i == 0 else "right", ", ".join(line), extra])
	if pictures:
		out.save_png("res://.snaps/alive-gust.png")
		print("wrote .snaps/alive-gust.png")
	Wind._next = Wind._t + 4.0
