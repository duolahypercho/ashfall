extends RefCounted
## Deterministic generator (mulberry32). The simulation and the computer players use nothing else.

var state := 1

func _init(seed_value := 1) -> void: state = seed_value & 0xffffffff

func next() -> float:
	state = (state + 0x6d2b79f5) & 0xffffffff
	var t := state
	t = ((t ^ (t >> 15)) * (t | 1)) & 0xffffffff
	t = (t ^ ((t + (((t ^ (t >> 7)) * (t | 61)) & 0xffffffff)) & 0xffffffff)) & 0xffffffff
	return float((t ^ (t >> 14)) & 0xffffffff) / 4294967296.0

func chance(p: float) -> bool: return next() < p
func range_f(a: float, b: float) -> float: return a + next() * (b - a)
