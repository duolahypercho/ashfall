class_name GameModule extends Node
## Base of every module (arena, dirt, vsm, gi, post, energy, particles, fighters, game, ui, audio).
## setup() runs once in load order and may await. ready_late() runs when all modules exist (Core.mod is complete).
## update() runs every frame, before anything is drawn: dt is slow-motion time, real_dt is wall time.
func setup() -> void: pass
func ready_late() -> void: pass
func update(_dt: float, _real_dt: float) -> void: pass
