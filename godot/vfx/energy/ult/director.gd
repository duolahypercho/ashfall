extends RefCounted
## Runs the effect file of whichever ultimate is playing, keeps the veil (each one's own sky) and dresses the ruins that break.

const Kit := preload("../kit.gd")
const Base := preload("base.gd")

const FILES := {
	tenrai = preload("tenrai.gd"), jigoku = preload("jigoku.gd"), daisango = preload("daisango.gd"), yamiyo = preload("yamiyo.gd"),
	tenpu = preload("tenpu.gd"), zettai = preload("zettai.gd"), seiten = preload("seiten.gd"), houou = preload("houou.gd"),
	shuen = preload("shuen.gd"), allin = preload("allin.gd"), dual = preload("dual.gd")
}

var mods := {}
var cur: Base = null
var name := ""
var veil := PackedFloat32Array()
var veil_buf := RID()
var veil_on := false
var _amount := 0.0
var _sky: Array = []
var _player := 0
var _broke := 0                 # ruins dressed this frame: a whole wall of them may fall at once
var kit: Kit

func _init(k: Kit, arcs, aura, ghosts, props) -> void:
	kit = k
	for n: String in FILES:
		var m: Base = FILES[n].new()
		m.kit = k; m.arcs = arcs; m.aura = aura; m.ghosts = ghosts; m.props = props
		mods[n] = m
	veil.resize(16)
	veil_buf = Core.gpu.buffer("energy.veil", 64)

func busy() -> bool: return cur != null
## In a double, those who have no magic keep none.
func aura_cap(f: int) -> float:
	if name == "dual" and str(Core.fighter_ids[f]) in ["hitman", "jackpot", "gozan"]: return 0.0
	return cur.aura_level() if cur else 1.0

func _start(n: String, f: int, views: Array) -> void:
	stop_now()
	if not mods.has(n): return
	name = n; cur = mods[n]
	cur.views = views; cur.f = f; cur.part = ""; cur.index = -1; cur.t = 0.0; cur._last = -1.0; cur.age = 0.0
	cur.d = 1.0 if views[1 - f].global_position.x >= views[f].global_position.x else -1.0
	_sky = cur.sky(); _player = f
	cur.begin()

func start(e: Dictionary, views: Array) -> void:
	if e.get("dual", false): _start("dual", e.get("f", 0), views)
	else: _start(str(e.ult), e.f, views)

func stop_now() -> void:
	if cur: cur.finish()
	cur = null; name = ""

## super:end of the attacker (or of either of the two in a double)
func stop(e: Dictionary) -> void:
	if cur and (name == "dual" or e.get("f", -1) == cur.f): stop_now()

func beat(e: Dictionary) -> void:
	if cur == null: return
	cur.part = str(e.beat); cur.index = int(e.get("i", 0)); cur.t = 0.0; cur._last = -1.0
	if cur.part != "charge" and cur.views.size() == 2 and name != "dual":
		cur.d = signf(cur.views[1 - cur.f].global_position.x - cur.views[cur.f].global_position.x)
		if cur.d == 0.0: cur.d = 1.0
	cur.beat(cur.part)

func fx(e: Dictionary) -> void:
	if cur: cur.fx(str(e.name), e)

## True when the blow belongs to the running ultimate and was drawn by it.
func hit(e: Dictionary) -> bool:
	if cur == null or str(e.get("kind", "")) != "super": return false
	if name != "dual" and e.get("attacker", -1) != cur.f: return false
	cur.hit(e)
	return true

func update(dt: float, real_dt: float) -> void:
	_broke = 0
	if cur:
		var was := cur.t
		var game: Variant = Core.mod.get("game")
		var cine: Variant = game.sim.cine if game and game.get("sim") != null else null
		if cine != null and cine.dual == (name == "dual") and cine.part_name() == cur.part: cur.t = float(cine.pt)
		else: cur.t += dt * 60.0
		cur._last = was if was > 0.0 else -1.0
		cur.age += dt
		if cur.part != "" and cur.part != "charge": cur.tick(dt)
		elif cur.part == "charge": _charge()
	else: for m: Base in mods.values(): m.rest(dt)
	_amount = move_toward(_amount, 1.0 if cur else 0.0, real_dt * (5.0 if cur else 4.0))
	if cur and not cur.mood().is_empty() and cur.views.size() == 2:
		var m: Array = cur.mood()
		var mid: Vector3 = (cur.views[0].global_position + cur.views[1].global_position) * 0.5
		cur.glow("mood", mid + Vector3(0, 2.6, -1.7), m[0], float(m[1]) * _amount, 10.0, 0.25)
	veil_on = _amount > 0.01 and not _sky.is_empty()
	if not veil_on: return
	var top: Vector3 = _sky[0]; var low: Vector3 = _sky[2]
	var world: float = _sky[1]; var figure: float = _sky[3]; var pattern: float = _sky[5]
	# the light of the sky comes back when the last part ends, and the white of the break takes over in the double
	if cur and name == "dual" and cur.part == "dualBreak": world *= 1.0 - clampf(cur.t / 40.0, 0.0, 0.8)
	if cur and name == "dual" and cur.part == "dualLand": world *= 1.0 - clampf(cur.t / 30.0, 0.0, 1.0); figure *= 0.0
	var A := Core.fighter_aura[0]; var B := Core.fighter_aura[1]
	var depth := maxf((Vector3(A.x, A.y, A.z) - kit.eye).dot(kit.fwd), (Vector3(B.x, B.y, B.z) - kit.eye).dot(kit.fwd))
	if cur and cur.figure_dim() >= 0.0: figure = maxf(figure, cur.figure_dim())
	var vals := [top.x, top.y, top.z, world * _amount, low.x, low.y, low.z, figure * _amount, _sky[4], pattern * _amount * (cur.pattern_scale() if cur else 0.0), Core.time.game, depth, _player, 0.0, 0.0, 0.0]
	for i in 16: veil[i] = vals[i]
	Core.gpu.write(veil_buf, veil)

## The bar empties: the air around them gathers toward the one who starts.
func _charge() -> void:
	if cur.beat_every(3.0):
		var c := cur.ap("chest")
		var from := c + kit.screen_dir(randf() * TAU) * (1.2 + randf())
		if not name in ["daisango", "shuen"]: kit.needle(from, (c - from) * 4.0, 0.4, 0.012, 0.2, cur.f, 0.0, 0.3)
		else: cur.dust(cur.ground(c + Vector3(Kit.rnd(1.2), 0, Kit.rnd(0.6)), 0.1), 2.0, 0.25, 1.0)

# ---- the map breaking ------------------------------------------------------------------------------

func _emit(kind: String, o: Dictionary) -> void:
	var p: Variant = Core.mod.get("particles")
	if p and Core.toggles.get("particles", true): p.emit(kind, o)

func world_break(e: Dictionary) -> void:
	if _broke >= 6: return
	_broke += 1
	var pos: Vector3 = e.pos; var size := clampf(float(e.get("size", 0.6)), 0.15, 2.5)
	var dir: Vector3 = e.get("dir", Vector3.UP); var power: float = e.get("power", 0.5)
	var kind := str(e.get("kind", "")).to_lower()
	_emit("chips", { pos = pos, count = 14.0 + size * 22.0, speed = 4.0 + power * 6.0, dir = (dir + Vector3(0, 0.6, 0)).normalized(), spread = 0.7 })
	_emit("dust", { pos = pos, count = 5.0 + size * 6.0, radius = 0.25 + size * 0.4, speed = 2.0 + power * 3.0, life = 1.5 })
	if "lantern" in kind:
		_emit("embers", { pos = pos, count = 50, speed = 3.0, radius = 0.25 })
		_emit("sparks", { pos = pos, dir = dir, count = 60, speed = 6.0, spread = 0.9 })
		kit.flash(pos + Vector3(0, 0, 0.5), Vector3(1.0, 0.6, 0.25), 70.0, 6.0, 0.25)
	elif "torii" in kind:
		_emit("embers", { pos = pos, count = 90, speed = 2.5, radius = size * 0.6 })
		kit.flash(pos + Vector3(0, 0, 0.8), Vector3(1.0, 0.45, 0.15), 60.0, 7.0, 0.8, 0.6)
	elif "glass" in kind or "crystal" in kind or "column" in kind and Core.mod.get("arena") != null and Core.mod.arena.get("stage") == 1:
		_emit("ice", { pos = pos, count = 30, speed = 5.0, color = Vector3(0.05, 0.04, 0.09) })
		_emit("sparks", { pos = pos, dir = dir, count = 50, speed = 7.0, spread = 0.9 })
	else:
		_emit("sparks", { pos = pos, dir = dir, count = 18.0 + power * 30.0, speed = 6.0, spread = 0.8 })

func world_land(e: Dictionary) -> void:
	var speed: float = e.get("speed", 2.0)
	if speed < 1.5 or _broke >= 6: return
	_broke += 1
	var pos: Vector3 = e.pos; var size := clampf(float(e.get("size", 0.3)), 0.1, 1.5)
	_emit("dust", { pos = pos + Vector3(0, 0.06, 0), count = 2.0 + size * 7.0, radius = 0.15 + size * 0.4, speed = 0.6 + speed * 0.25, life = 1.1 })
	if speed > 3.5: _emit("chips", { pos = pos + Vector3(0, 0.08, 0), count = 4.0 + size * 10.0, speed = speed * 0.5 })
