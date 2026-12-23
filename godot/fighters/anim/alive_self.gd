extends "self_test.gd"
## self_test.gd with the anim_alive switch off, to compare the overlaps with and without this layer.
##   SELF_SHEET=0 python3 tools/lab.py "only=fighters size=640x640" @fighters/anim/alive_self.gd

func run(lab) -> void:
	Core.toggles.anim_alive = false
	await super.run(lab)
	Core.toggles.anim_alive = true
