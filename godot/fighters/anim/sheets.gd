extends RefCounted
## Contact sheets of clips as the game plays them, from the fight camera and a three-quarter camera.
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=960x720" @fighters/anim/sheets.gd
## Environment: SHEET_ID (fighter), SHEET_CLIPS (comma list), SHEET_NAME, SHEET_FRAMES (cells per row), SHEET_FACING.
## One row per clip, side view; the next row the same moments from three quarters. Cells run left to right in time.

## SHEET_SETS="id:name:clip,clip;id:name:clip" makes several sheets in one start.
func run(lab) -> void:
	var sets := _env("SHEET_SETS", "%s:%s:%s" % [_env("SHEET_ID", "raiken"), _env("SHEET_NAME", _env("SHEET_ID", "raiken")), _env("SHEET_CLIPS", "idle,jab,cross,heavy")])
	for part in sets.split(";", false):
		await _sheet(lab, part.get_slice(":", 0), part.get_slice(":", 1), part.get_slice(":", 2).split(","))

func _sheet(lab, id: String, title: String, clips: PackedStringArray) -> void:
	var fighters = Core.mod.fighters
	var cells := int(_env("SHEET_FRAMES", "8"))
	var facing := float(_env("SHEET_FACING", "1"))
	Core.fighter_ids[0] = id
	fighters.rebuild(0, id)
	var v = fighters.views[0]
	var other = fighters.views[1]
	other.position = Vector3(40, 0, 0)
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	if _env("SHEET_MODEL", "") != "": v.build(0, id, load(_env("SHEET_MODEL", "")))
	v.position = Vector3.ZERO; v.facing = facing
	if _env("SHEET_CLOTH", "1") == "0": Core.toggles.cloth = false
	var tall: float = v.HEIGHTS[id]
	var cw := 300; var ch := 340
	var rows := []
	for clip in clips:
		var lib = v._lib.find(id, clip if clip != "sig2Reload" else "sig2Reload")
		if lib == null: lab.check(false, "no clip %s for %s" % [clip, id]); continue
		var dur: float = lib.dur
		var side: Array = []; var quarter: Array = []
		# SHEET_VIEW=side or quarter: one view only
		for view in ([["side", side], ["quarter", quarter]] if _env("SHEET_VIEW", "") == "" else [[_env("SHEET_VIEW", ""), side]]):
			var h := tall * 0.52
			var dist := tall * 2.15 + 0.3
			if view[0] == "side": lab.cam([Vector3(0.1 * facing, h + 0.25, dist * 1.7), Vector3(0.1 * facing, h, 0), 24.0])
			else: lab.cam([Vector3(dist * 1.2 * facing, h + 0.9, dist * 1.2), Vector3(0, h, 0), 24.0])
			v.play("idle", { fade = 0.0, restart = true }); await lab.step(20)
			var args := { fade = 0.0 if not lib.loop else 0.0, restart = true }
			if lib.strike > 0.0: args.merge({ startup = lib.strike, active = maxf(0.01, lib.recover - lib.strike), recovery = lib.dur - lib.recover })
			v.play(clip if clip != "sig2Reload" else "sig2", args if clip != "sig2Reload" else { restart = true, fade = 0.0 })
			if lib.cycle > 0.0: v.set_locomotion({ vx = lib.speed * (-1.0 if clip == "walkB" else 1.0) * v._scale * v._hip_ratio, grounded = true })
			else: v.set_locomotion({ vx = 0.0, grounded = clip not in ["jump", "fall", "airdash", "airPunch", "airKick", "airSpike"] })
			var air := 0.6 if clip in ["fall", "airdash", "airPunch", "airKick", "airSpike", "jump"] else 0.0
			v.position = Vector3(0, air, 0)
			if "_pos" in game: game._pos[0] = Vector3(0, air, 0); game._vel[0] = Vector3(0, 22.0 / 60.0 if air > 0.0 else 0.0, 0)
			# which moments: the phases of an attack, evenly spread otherwise
			var times: Array = []
			if lib.strike > 0.0:
				times = [0.0, lib.strike * 0.45, lib.strike - 0.05, lib.strike, lib.strike + 0.05, lib.recover, lerpf(lib.recover, dur, 0.45), dur - 0.02]
			else:
				for i in cells: times.append(dur * i / float(cells if lib.loop else cells - 1) * (0.999))
			if _env("SHEET_EVERY", "") != "":          # motion, not poses: every n-th frame from the start
				times = []
				for i in cells: times.append(minf(dur - 0.001, i * int(_env("SHEET_EVERY", "2")) / 60.0))
			var frame := 0
			for t: float in times.slice(0, cells):
				var want := roundi(t * 60.0)
				while frame < want:
					await lab.step(1); frame += 1
					if "_pos" in game: game._pos[0] = Vector3(0, air, 0); game._vel[0] = Vector3.ZERO
				var img: Image = await lab.image()
				frame += 1
				img = img.get_region(Rect2i((img.get_width() - img.get_height() * cw / ch) / 2, 0, img.get_height() * cw / ch, img.get_height()))
				img.resize(cw, ch, Image.INTERPOLATE_LANCZOS)
				view[1].append(img)
		rows.append(side)
		if not quarter.is_empty(): rows.append(quarter)
	var out := Image.create(cw * cells, ch * rows.size(), false, Image.FORMAT_RGB8)
	out.fill(Color(0.1, 0.1, 0.1))
	for r in rows.size():
		for i in (rows[r] as Array).size(): out.blit_rect(rows[r][i], Rect2i(0, 0, cw, ch), Vector2i(i * cw, r * ch))
		for x in cw * cells: out.set_pixel(x, r * ch, Color(1, 0.8, 0.2) if r % 2 == 0 else Color(0.3, 0.3, 0.3))
	DirAccess.make_dir_recursive_absolute("res://.snaps/")
	out.save_png("res://.snaps/fighters-%s.png" % title)
	print("wrote .snaps/fighters-%s.png" % title)

static func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.has_environment(k) else d
