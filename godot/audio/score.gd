extends RefCounted
## All tracks run on one sample clock. A fractional position crossfades
## adjacent arrangements without restarting a stem in the middle of a bar.
const BPM := 160.0
const BEAT := 60.0 / BPM
var intensity := 0.0
var elapsed := 0.0
var critical := false

func reset() -> void:
	elapsed = 0.0
	critical = false

static func hp(p: Dictionary) -> float:
	return clampf(float(p.hp) / maxf(float(p.max_hp), 1.0), 0.0, 1.0)

func target(state: Dictionary, health: float) -> float:
	if state.get("phase") != "fight": return 0.0
	# Ease the drums in over four bars, then give the fighters' remaining
	# health control of the arrangement. A charged meter alone isn't danger.
	var opening := 0.14 + 0.76 * smoothstep(0.0, BEAT * 16, elapsed)
	if state.get("mode") == "training": opening *= 0.6
	elif state.get("round", 1) >= 3: opening += 0.24
	var pressure := 1.0 - smoothstep(0.25, 0.9, health)
	var finish := 1.0 - smoothstep(0.06, 0.30, health)
	var urgency := 0.0
	if state.get("mode") != "training":
		urgency = 1.45 * (1.0 - smoothstep(1.0, 13.0, float(state.get("timer", 99))))
	return minf(3.0, opening + maxf(pressure * 1.15, urgency) + finish * 1.1)

## True exactly once per round at the HUD's red-health threshold.
func advance(state: Dictionary, dt: float) -> bool:
	if state.get("paused", false): return false
	var low := 1.0
	if state.get("phase") == "fight":
		elapsed += dt
		for p: Dictionary in state.players: low = minf(low, hp(p))
	else: reset()
	var pivot := low > 0.0 and low <= 0.25 and not critical
	critical = critical or pivot
	var want := target(state, low)
	# A large hit should open up the mix quickly. A heal should let it breathe.
	var tau := BEAT * (1.6 if low <= 0.25 else 3.2)
	if state.get("phase") != "fight": tau = BEAT
	elif want < intensity: tau = BEAT * 6.0
	intensity = lerpf(intensity, want, 1.0 - exp(-dt / tau))
	if absf(intensity - want) < 0.0001: intensity = want
	return pivot

func gain(row: Array) -> float:
	var i := mini(2, int(intensity))
	return lerpf(row[i], row[i + 1], intensity - float(i))
