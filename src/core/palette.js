// Shared art direction. All colors are LINEAR RGB. Everyone reads these, so soil, dust and energy match across modules.
export const SOIL = {
	dry: [ 0.335, 0.208, 0.122 ],     // sunbaked crust
	dryLight: [ 0.47, 0.32, 0.20 ],   // pale raised edges of the crust plates
	damp: [ 0.082, 0.047, 0.030 ],    // fresh soil exposed by craters and trenches
	dust: [ 0.56, 0.40, 0.275 ],      // airborne dust albedo
	rock: [ 0.285, 0.222, 0.180 ],
	rockDark: [ 0.105, 0.085, 0.080 ]
};

// HDR energy colors. Multiply by an intensity: body 2..6, core 8..20, single-frame flashes up to 40.
export const ENERGY = [
	{ name: 'RAIKEN', core: [ 0.80, 0.96, 1.0 ], main: [ 0.07, 0.46, 1.0 ], accent: [ 0.36, 0.20, 1.0 ], hot: [ 0.35, 0.85, 1.0 ] },   // storm: electric blue, violet fringe
	{ name: 'ENMA', core: [ 1.0, 0.90, 0.66 ], main: [ 1.0, 0.115, 0.018 ], accent: [ 1.0, 0.46, 0.05 ], hot: [ 1.0, 0.62, 0.20 ] }   // hellfire: crimson, gold fringe, near-black smoke
];

export const SPARK = { hot: [ 1.0, 0.72, 0.36 ], mid: [ 1.0, 0.36, 0.08 ], cold: [ 0.55, 0.06, 0.01 ] };
