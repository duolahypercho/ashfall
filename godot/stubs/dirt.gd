extends GameModule
## Stand-in dirt: the ground never moves.
func impulse(_o: Dictionary) -> void: pass
func ground_height(x: float, z: float) -> float: return Terrain.base_height(x, z)
func reset() -> void: pass
