class_name Palette
## Shared art direction. All colors are LINEAR RGB. Everyone reads these, so soil, dust and energy match across modules.

const SOIL := {
	dry = Vector3(0.335, 0.208, 0.122),       # sunbaked crust
	dry_light = Vector3(0.47, 0.32, 0.20),    # pale raised edges of the crust plates
	damp = Vector3(0.082, 0.047, 0.030),      # fresh soil exposed by craters and trenches
	dust = Vector3(0.56, 0.40, 0.275),        # airborne dust albedo
	rock = Vector3(0.285, 0.222, 0.180),
	rock_dark = Vector3(0.105, 0.085, 0.080)
}
const SPARK := { hot = Vector3(1.0, 0.72, 0.36), mid = Vector3(1.0, 0.36, 0.08), cold = Vector3(0.55, 0.06, 0.01) }

## HDR energy colors per fighter. Multiply by an intensity: body 2..6, core 8..20, single-frame flashes up to 40.
const ENERGY := {
	raiken = { core = Vector3(0.80, 0.96, 1.0), main = Vector3(0.07, 0.46, 1.0), accent = Vector3(0.36, 0.20, 1.0), hot = Vector3(0.35, 0.85, 1.0) },     # storm: electric blue, violet fringe
	enma = { core = Vector3(1.0, 0.90, 0.66), main = Vector3(1.0, 0.115, 0.018), accent = Vector3(1.0, 0.46, 0.05), hot = Vector3(1.0, 0.62, 0.20) },     # hellfire: crimson, gold fringe, near-black smoke
	gozan = { core = Vector3(1.0, 0.93, 0.62), main = Vector3(0.40, 0.62, 0.07), accent = Vector3(1.0, 0.50, 0.07), hot = Vector3(0.80, 0.90, 0.30) },    # mountain: moss green, amber heat in the cracks
	kuroha = { core = Vector3(0.92, 0.84, 1.0), main = Vector3(0.33, 0.07, 1.0), accent = Vector3(0.95, 0.12, 0.72), hot = Vector3(0.62, 0.38, 1.0) },    # night: ultraviolet, magenta fringe, black feathers
	seiran = { core = Vector3(0.90, 1.0, 0.92), main = Vector3(0.05, 0.78, 0.30), accent = Vector3(0.70, 1.0, 0.36), hot = Vector3(0.42, 1.0, 0.60) },    # gale: leaf green, pale lime fringe
	hisame = { core = Vector3(0.95, 0.99, 1.0), main = Vector3(0.42, 0.78, 1.0), accent = Vector3(0.80, 0.90, 1.0), hot = Vector3(0.70, 0.92, 1.0) },     # winter: pale ice, almost white
	wukong = { core = Vector3(1.0, 0.96, 0.74), main = Vector3(1.0, 0.56, 0.05), accent = Vector3(1.0, 0.13, 0.04), hot = Vector3(1.0, 0.80, 0.30) },     # sunburst: gold, vermilion fringe
	lingyu = { core = Vector3(0.96, 1.0, 0.98), main = Vector3(0.20, 0.88, 0.70), accent = Vector3(1.0, 0.42, 0.62), hot = Vector3(0.62, 1.0, 0.88) },    # qi: white jade, lotus pink fringe
	hitman = { core = Vector3(1.0, 0.96, 0.86), main = Vector3(1.0, 0.68, 0.34), accent = Vector3(1.0, 0.05, 0.04), hot = Vector3(1.0, 0.84, 0.58) },     # powder: tungsten muzzle light, red laser
	jackpot = { core = Vector3(1.0, 0.95, 0.66), main = Vector3(0.95, 0.08, 0.62), accent = Vector3(0.10, 1.0, 0.44), hot = Vector3(1.0, 0.72, 0.16) }    # casino: neon magenta, slot-machine green, gold coins
}

## Energy colors of player f (0 or 1): depends on the fighter they picked.
static func of(f: int) -> Dictionary: return ENERGY[Core.fighter_ids[f]]
