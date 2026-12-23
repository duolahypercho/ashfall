extends RefCounted
## Keyboard (physical key codes, so any layout works) and gamepads feed one Pad per player, with rumble.

const Pad := preload("pad.gd")

const DEFAULT_MAP := [
	{ "left": KEY_A, "right": KEY_D, "up": KEY_W, "down": KEY_S, "light": KEY_J, "medium": KEY_K, "heavy": KEY_L, "projectile": KEY_U, "super": KEY_I, "ultimate": KEY_O, "charge": KEY_SPACE, "guard": KEY_H, "teleport": KEY_E, "dash": KEY_SHIFT },
	{ "left": KEY_LEFT, "right": KEY_RIGHT, "up": KEY_UP, "down": KEY_DOWN, "light": KEY_KP_1, "medium": KEY_KP_2, "heavy": KEY_KP_3, "projectile": KEY_KP_4, "super": KEY_KP_5, "ultimate": KEY_KP_6, "charge": KEY_KP_0, "guard": KEY_KP_PERIOD, "teleport": KEY_KP_7, "dash": KEY_KP_ADD }
]
const PAD_BUTTONS := {
	JOY_BUTTON_A: "projectile", JOY_BUTTON_B: "heavy", JOY_BUTTON_X: "light", JOY_BUTTON_Y: "medium", JOY_BUTTON_LEFT_SHOULDER: "guard", JOY_BUTTON_RIGHT_SHOULDER: "super",
	JOY_BUTTON_LEFT_STICK: "dash", JOY_BUTTON_RIGHT_STICK: "teleport", JOY_BUTTON_DPAD_UP: "up", JOY_BUTTON_DPAD_DOWN: "down", JOY_BUTTON_DPAD_LEFT: "left", JOY_BUTTON_DPAD_RIGHT: "right"
}
const PAD_NAMES := { "left": "D-Left", "right": "D-Right", "up": "D-Up", "down": "D-Down", "light": "X", "medium": "Y", "heavy": "B", "projectile": "A", "super": "RB", "ultimate": "RT", "charge": "LT", "guard": "LB", "teleport": "R3", "dash": "L3" }

var pads := [Pad.new(), Pad.new()]
var map: Array = []
var _joy_held := [{}, {}]
var _start_held := false
var rumble_enabled := true

func _init() -> void:
	for m in DEFAULT_MAP: map.append(m.duplicate())

func press(player: int, action: String) -> void: pads[player].press(action)
func hold(player: int, action: String, on := true) -> void: pads[player].hold(action, on)
func release(player: int, action: String) -> void: pads[player].hold(action, false)
func bind(player: int, action: String, code: int) -> void: map[player][action] = code

## Returns true when the key belongs to a player.
func key(e: InputEventKey) -> bool:
	if e.meta_pressed or e.ctrl_pressed: return false
	# physical key codes; the left shift only, the right one stays free
	if e.physical_keycode == KEY_SHIFT and e.location == KEY_LOCATION_RIGHT: return false
	var used := false
	for p in 2:
		for a in map[p]:
			if map[p][a] == e.physical_keycode:
				used = true
				if not e.echo: pads[p].hold(a, e.pressed)
	return used

func release_all() -> void:
	for p in pads: p.held.clear()

## Returns true when a gamepad asked for pause this frame.
func poll_gamepads() -> bool:
	var p := 0
	var pause := false
	var start_any := false
	for d in Input.get_connected_joypads():
		if p > 1: break
		var now := {}
		for b in PAD_BUTTONS:
			if Input.is_joy_button_pressed(d, b): now[PAD_BUTTONS[b]] = true
		var x := Input.get_joy_axis(d, JOY_AXIS_LEFT_X); var y := Input.get_joy_axis(d, JOY_AXIS_LEFT_Y)
		if x < -0.45: now.left = true
		if x > 0.45: now.right = true
		if y < -0.6: now.up = true
		if y > 0.6: now.down = true
		if Input.get_joy_axis(d, JOY_AXIS_TRIGGER_LEFT) > 0.5: now.charge = true
		if Input.get_joy_axis(d, JOY_AXIS_TRIGGER_RIGHT) > 0.5: now.ultimate = true
		if Input.is_joy_button_pressed(d, JOY_BUTTON_START): start_any = true
		# only the changes, so a gamepad never releases a key held on the keyboard
		var was: Dictionary = _joy_held[p]
		for a in now:
			if not was.has(a): pads[p].hold(a, true)
		for a in was:
			if not now.has(a): pads[p].hold(a, false)
		_joy_held[p] = now
		p += 1
	if start_any and not _start_held: pause = true
	_start_held = start_any
	return pause

func rumble(player: int, weak: float, strong: float, seconds: float) -> void:
	if not rumble_enabled: return
	var joys := Input.get_connected_joypads()
	if player < joys.size(): Input.start_joy_vibration(joys[player], clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)

## Rows for the controls screen.
static func controls_list() -> Array:
	var labels := { "left": "Move left", "right": "Move right", "up": "Jump (tap: short, hold: high, again: double)", "down": "Crouch (twice: sidestep)", "light": "Light", "medium": "Medium", "heavy": "Heavy", "projectile": "Projectile / signature", "super": "Super (1 bar)", "ultimate": "Ultimate (3 bars)", "charge": "Charge energy (hold)", "guard": "Guard", "teleport": "Teleport behind / escape", "dash": "Dash (or double tap), cancel on contact" }
	var short := func(code: int) -> String:
		if code == KEY_SHIFT: return "L-Shift"
		return OS.get_keycode_string(code).replace("Kp ", "Num ")
	var out := []
	for a in Pad.ACTIONS:
		out.append({ action = a, label = labels[a], p1 = short.call(DEFAULT_MAP[0][a]), p2 = short.call(DEFAULT_MAP[1][a]), pad = PAD_NAMES[a] })
	out.append({ action = "throw", label = "Throw / throw escape", p1 = "J + K", p2 = "Num 1 + Num 2", pad = "X + Y" })
	out.append({ action = "sidestep", label = "Sidestep", p1 = "S, S or H + L-Shift", p2 = "Down, Down", pad = "LB + L3" })
	out.append({ action = "clash", label = "Beam clash: press any attack", p1 = "J / K / L", p2 = "Num 1 / 2 / 3", pad = "X / Y / B" })
	out.append({ action = "pause", label = "Pause", p1 = "Esc", p2 = "Esc", pad = "Start" })
	return out
