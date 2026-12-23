// Frame data. startup = frames before the first active frame; the view receives the same three numbers in seconds, so the strike pose and the hit coincide.
// box = [ forward reach, y min, y max ] from the attacker's feet. ideal = root distance at which the limb visibly meets the body: a short step closes the rest during startup.
// height: 'mid' (either guard), 'low' (crouch guard only), 'overhead' (stand guard only), 'throw' (unblockable). level orders the cancel chain.

const HITSTOP = { light: 50, medium: 80, heavy: 120 };

const M = ( id, kind, limb, frames, damage, stun, box, extra = {} ) => {

	const [ startup, active, recovery ] = frames, [ hitstun, blockstun ] = stun;
	const weight = extra.weight ?? ( kind === 'light' ? 'light' : kind === 'medium' ? 'medium' : 'heavy' );
	return {
		id, kind, limb, clip: id, startup, active, recovery, damage, hitstun, blockstun, box,
		height: 'mid', push: { light: 3.2, medium: 4.6, heavy: 6.6 }[ weight ], power: { light: 0.2, medium: 0.4, heavy: 0.65 }[ weight ],
		hitstop: HITSTOP[ weight ], meter: { light: 0.07, medium: 0.11, heavy: 0.17 }[ weight ], guard: { light: 6, medium: 11, heavy: 20 }[ weight ],
		level: 1, juggle: 1, ideal: 1.05, chip: 0, air: false, launch: null, ...extra
	};

};

// frames: [ startup, active, recovery ]   stun: [ hit, block ]
function table( F ) {

	const [ jab, cross, round, heavy, sweep, upper, axe, thr, aP, aK, aS ] = F;
	return {
		jab: M( 'jab', 'light', 'handR', jab.f, jab.d, [ 18, 12 ], [ 1.2, 1.15, 1.7 ], { level: 1 } ),
		cross: M( 'cross', 'light', 'handL', cross.f, cross.d, [ 20, 14 ], [ 1.3, 1.1, 1.7 ], { level: 2 } ),
		roundhouse: M( 'roundhouse', 'medium', 'footR', round.f, round.d, [ 24, 16 ], [ 1.45, 0.8, 1.75 ], { level: 3, ideal: 1.1, juggle: 2 } ),
		heavy: M( 'heavy', 'heavy', 'handR', heavy.f, heavy.d, [ 28, 19 ], [ 1.45, 0.8, 1.75 ], { level: 4, ideal: 1.1, juggle: 3, lunge: 2.5 } ),
		sweep: M( 'sweep', 'medium', 'footR', sweep.f, sweep.d, [ 30, 15 ], [ 1.55, 0, 0.45 ], { level: 4, height: 'low', knockdown: true, ideal: 1.2, juggle: 3 } ),
		uppercut: M( 'uppercut', 'heavy', 'handR', upper.f, upper.d, [ 46, 18 ], [ 1.2, 0.5, 2.5 ], { level: 5, launch: { vx: 0.9, vy: 11 }, ideal: 0.9, juggle: 2 } ),
		axekick: M( 'axekick', 'heavy', 'footR', axe.f, axe.d, [ 30, 15 ], [ 1.35, 0.3, 2.3 ], { level: 4, height: 'overhead', ideal: 1.05, juggle: 3, lunge: 3, drop: true } ),
		throw: M( 'throw', 'throw', 'handR', thr.f, thr.d, [ 40, 0 ], [ 1.0, 0.4, 1.6 ], { level: 9, height: 'throw', ideal: 0.85, meter: 0.2 } ),
		airPunch: M( 'airPunch', 'light', 'handR', aP.f, aP.d, [ 20, 12 ], [ 1.25, - 0.1, 1.9 ], { level: 1, air: true, height: 'overhead', ideal: 0.9 } ),
		airKick: M( 'airKick', 'medium', 'footR', aK.f, aK.d, [ 22, 15 ], [ 1.35, - 0.4, 1.8 ], { level: 2, air: true, height: 'overhead', ideal: 0.95, juggle: 2 } ),
		airSpike: M( 'airSpike', 'heavy', 'handR', aS.f, aS.d, [ 34, 18 ], [ 1.35, - 0.7, 1.8 ], { level: 3, air: true, height: 'overhead', ideal: 0.95, spike: true, juggle: 1 } )
	};

}

const f = ( frames, d ) => ( { f: frames, d } );

export const MOVES = [
	table( [ f( [ 5, 3, 9 ], 30 ), f( [ 6, 3, 12 ], 40 ), f( [ 9, 4, 16 ], 62 ), f( [ 13, 4, 20 ], 95 ), f( [ 10, 4, 22 ], 58 ), f( [ 9, 5, 22 ], 78 ), f( [ 18, 4, 18 ], 85 ), f( [ 5, 2, 30 ], 130 ), f( [ 5, 5, 9 ], 30 ), f( [ 7, 5, 11 ], 46 ), f( [ 11, 5, 16 ], 75 ) ] ),
	table( [ f( [ 7, 3, 11 ], 42 ), f( [ 9, 4, 15 ], 58 ), f( [ 13, 5, 19 ], 92 ), f( [ 18, 5, 22 ], 150 ), f( [ 14, 4, 24 ], 85 ), f( [ 12, 5, 26 ], 115 ), f( [ 21, 5, 19 ], 122 ), f( [ 6, 2, 34 ], 170 ), f( [ 7, 5, 12 ], 44 ), f( [ 10, 5, 14 ], 68 ), f( [ 14, 5, 20 ], 108 ) ] )
];
// ENMA's signature: the heavy swallows one hit while it winds up.
MOVES[ 1 ].heavy.armor = 1;
MOVES[ 1 ].heavy.box = [ 1.6, 0.6, 1.95 ];
MOVES[ 1 ].heavy.push = 8.5;

export const PROJECTILE = [
	{ kind: 'orb', startup: 13, active: 2, recovery: 22, speed: 14, up: 0, gravity: 0, radius: 0.22, damage: 62, power: 0.45, hitstun: 24, blockstun: 16, height: 1.22, hitstop: 70, push: 4.5, life: 2.2 },
	{ kind: 'spear', startup: 21, active: 2, recovery: 26, speed: 10, up: 3.0, gravity: 7.5, radius: 0.3, damage: 105, power: 0.65, hitstun: 30, blockstun: 20, height: 1.7, hitstop: 100, push: 6.5, life: 3 }
];

export const CHARACTERS = [
	{ name: 'RAIKEN', title: 'STORM FIST', walkF: 3.3, walkB: 2.6, dash: 12.5, run: 7.2, back: 11, jump: 9.4, hop: 6.4, half: 0.36, height: 1.76, airDashes: 1, taken: 1.08,
		super: { name: 'raikouha', title: '雷光破', radius: 0.42, damage: 270, hits: 8 }, ultimate: { name: 'tenrai', title: '天雷神滅', radius: 0.8 } },
	{ name: 'ENMA', title: 'CRIMSON ONI', walkF: 2.7, walkB: 2.1, dash: 10.8, run: 6.3, back: 9, jump: 8.8, hop: 6.0, half: 0.43, height: 1.9, airDashes: 1, taken: 0.84,
		super: { name: 'gouen', title: '業炎砲', radius: 0.55, damage: 320, hits: 6 }, ultimate: { name: 'jigoku', title: '地獄落とし', radius: 0.9 } }
];

export function moveList( i ) {

	const row = ( name, input, kind, note ) => ( { name, input, kind, note } );
	const own = i === 0
		? [ row( 'Raiken Orb', 'U', 'special', 'fast straight shot, also in the air' ), row( 'Raikouha 雷光破', 'I', 'super', '1 bar: beam' ), row( 'Tenrai Shinmetsu 天雷神滅', 'O', 'ultimate', '3 bars: rush, launch, sky beam' ) ]
		: [ row( 'Oni Spear', 'U', 'special', 'heavy arcing throw' ), row( 'Gouen Cannon 業炎砲', 'I', 'super', '1 bar: wide beam' ), row( 'Jigoku Otoshi 地獄落とし', 'O', 'ultimate', '3 bars: rush, launch, meteor slam' ) ];
	return [
		row( 'Jab > Cross', 'J, J', 'light', 'starter' ), row( 'Roundhouse', 'K', 'medium', '' ), row( 'Heavy', 'L', 'heavy', i === 1 ? 'armoured wind-up' : 'lunging blow' ),
		row( 'Sweep', 'S + K', 'medium', 'low, knocks down' ), row( 'Rising Fist', 'S + L', 'heavy', 'launcher, jump to follow' ), row( 'Axe Kick', 'forward + K', 'heavy', 'overhead' ),
		row( 'Throw', 'J + K', 'throw', 'beats guard, press J + K to escape' ), row( 'Air Punch / Kick / Spike', 'J / K / L in air', 'air', 'spike bounces off the ground' ),
		row( 'Teleport', 'E', 'movement', 'behind the opponent, costs 1/2 bar' ), row( 'Charge', 'hold Space', 'energy', 'builds meter' ), row( 'Guard', 'H or hold back', 'defence', 'crouch to block lows' ), ...own
	];

}
