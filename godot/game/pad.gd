extends RefCounted
## One player's buttons. Keys, gamepads and the computer all press through this, so every path is exercised by the same tests.

const BUFFER := 8             # input buffer, frames
const ACTIONS: Array[String] = ["left", "right", "up", "down", "light", "medium", "heavy", "projectile", "super", "ultimate", "charge", "guard", "teleport", "dash"]

var held := {}
var pending: Array[String] = []     # presses that arrived since the last tick
var releases: Array[String] = []    # taps: released after one tick has seen them
var buffer: Array = []              # [action, tick, used]
var tick := 0
var _last := { left = -99, right = -99, down = -99 }
const DOUBLE := { left = "dashLeft", right = "dashRight", down = "sidestep" }

func hold(action: String, on := true) -> void:
	if on:
		if not held.has(action):
			held[action] = true; pending.append(action)
	else: held.erase(action)

## A tap: down now, up after the next tick. Only presses trigger actions, so releasing a button can never fire one.
func press(action: String) -> void:
	var was := held.has(action)
	pending.append(action); held[action] = true
	if not was: releases.append(action)

func sample(t: int) -> void:
	tick = t
	for a in pending:
		buffer.append([a, t, false])
		if DOUBLE.has(a):
			if t - _last[a] <= 14:
				buffer.append([DOUBLE[a], t, false]); _last[a] = -99
			else: _last[a] = t
	pending.clear()
	while not buffer.is_empty() and t - buffer[0][1] > BUFFER: buffer.pop_front()

func after() -> void:
	for a in releases: held.erase(a)
	releases.clear()

func peek(a: String) -> bool:
	for e in buffer:
		if not e[2] and e[0] == a and tick - e[1] <= BUFFER: return true
	return false

func take(a: String) -> bool:
	for e in buffer:
		if not e[2] and e[0] == a and tick - e[1] <= BUFFER:
			e[2] = true
			return true
	return false

func is_down(a: String) -> bool: return held.has(a)

func clear() -> void:
	held.clear(); pending.clear(); releases.clear(); buffer.clear()
	_last = { left = -99, right = -99, down = -99 }
