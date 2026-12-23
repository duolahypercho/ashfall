// Shared numbers of the simulation. Units: metres, seconds, and frames of the 60 Hz tick.
export const TICK = 1 / 60;
export const STAGE_X = 12;
export const MAX_GAP = 8.4;         // further apart the fighters get too small to read
export const GRAVITY = 26;
export const BAR = 1, MAX_METER = 3, MAX_HP = 1000, GUARD_MAX = 100;
export const ROUND_TIME = 99;
export const BUFFER = 8;            // input buffer, frames
export const JUGGLE_LIMIT = 11;

/** Deterministic generator (mulberry32). The simulation and the AI use nothing else. */
export function makeRng( seed ) {

	let s = seed >>> 0;
	const next = () => {

		s = ( s + 0x6d2b79f5 ) >>> 0;
		let t = s;
		t = Math.imul( t ^ ( t >>> 15 ), t | 1 );
		t ^= t + Math.imul( t ^ ( t >>> 7 ), t | 61 );
		return ( ( t ^ ( t >>> 14 ) ) >>> 0 ) / 4294967296;

	};
	next.reseed = ( v ) => { s = v >>> 0; };
	next.pick = ( a ) => a[ Math.floor( next() * a.length ) ];
	return next;

}

export const clamp = ( v, a, b ) => ( v < a ? a : v > b ? b : v );
