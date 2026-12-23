// All authored motion. buildClips(style) -> { name: clip }.
// A clip is either keyed ({ keys, phases? }) or procedural ({ cyc(t, out) }, for loops).
// Attack key times are written against the phases and resolved at play():
//   's0.4' 40% through startup   'h-0.05' 50 ms before the hit   'h0' the hit   'A1' end of active   'r0.5' halfway through recovery
import { C, pose, mix, apply } from './pose.js';

const TAU = Math.PI * 2;
const sin = Math.sin, cos = Math.cos, max = Math.max, min = Math.min;
const sm = ( x ) => ( x <= 0 ? 0 : x >= 1 ? 1 : x * x * ( 3 - 2 * x ) );
const frac = ( x ) => x - Math.floor( x );

// ---- stances ------------------------------------------------------------------------------------------------------

// RAIKEN: light, narrow and side-on, up on the balls of the feet. Right hand and foot lead (nearest the camera).
const RAIKEN = pose( null, {
	hips: [ 0, 0.875, 0 ], hr: [ -10, 5, 0 ], sp: [ -4, 4, 0 ], ch: [ -7, 4, 0 ], hd: [ 0, 8, 0 ],
	R: { p: [ 0.14, - 0.1, 0.66 ], e: [ - 0.45, - 1, - 0.1 ], palm: [ 1, - 0.25, 0 ], c: [ 0.85, 0.9 ] },
	L: { p: [ - 0.2, 0.06, 0.45 ], e: [ 0.55, - 1, - 0.1 ], palm: [ - 1, 0, 0.1 ], c: [ 1, 1 ] },
	fr: { p: [ - 0.09, 0, 0.4 ], yaw: - 4, pitch: 10 },
	fl: { p: [ 0.14, 0, - 0.22 ], yaw: 48, pitch: 24 }
} );

// ENMA: wide, low, heavy. Claws open, one low in front, one hanging high behind, chin down.
const ENMA = pose( null, {
	hips: [ 0, 0.735, - 0.02 ], hr: [ -14, 8, 0 ], sp: [ -4, 8, 0 ], ch: [ -8, 9, 0 ], hd: [ 0, 6, 0 ],
	R: { p: [ - 0.18, - 0.56, 0.66 ], e: [ - 1, - 0.3, - 0.5 ], palm: [ 0.3, - 1, 0.25 ], flex: - 14, c: [ 0.2, 0.7 ] },
	L: { p: [ 0.04, 0.46, 0.4 ], e: [ 1, 0, - 0.3 ], palm: [ - 0.2, - 0.6, 1 ], flex: - 20, c: [ 0.25, 0.75 ] },
	fr: { p: [ - 0.27, 0, 0.53 ], yaw: - 16, pitch: 0 },
	fl: { p: [ 0.32, 0, - 0.38 ], yaw: 56, pitch: 6 }
} );

// ---- key helpers --------------------------------------------------------------------------------------------------

const parse = ( t ) => ( typeof t === 'number' ? [ '', t ] : [ t[ 0 ], Number( t.slice( 1 ) ) ] );
const K = ( t, p, ease = 'io', expr = null ) => ( { at: parse( t ), p, ease, expr } );

const timed = ( keys, o = {} ) => ( { keys, dur: keys[ keys.length - 1 ].at[ 1 ], fade: 0.12, ...o } );

/**
 * The anime strike: anticipate, chamber, snap across in ~3 frames, overshoot, hold, recover with drag.
 * anti/chamber/strike/follow/back are pose changes on top of the stance `g`.
 */
function attack( g, [ S, A, R ], { anti, chamber, strike, follow, back, through = false, over = 0.07, limb, expr = 'shout', ...o } ) {

	const a = pose( g, anti ), c = pose( a, chamber ), x = pose( c, strike );
	const hold = follow ? pose( x, follow ) : mix( x, c, 0.05 );
	const b = back ? pose( g, back ) : mix( hold, g, 0.55 );
	return {
		phases: { s: S, a: A, r: R }, limb, fade: 0.09, look: 0.6,
		keys: [
			K( 's0', g ), K( 's0.42', a, 'io', 'angry' ), K( 'h-0.052', c, 'io', 'angry' ),
			K( 'h0', x, 'acc', expr ),
			// a launcher keeps travelling up through the contact instead of settling back onto it
			...( through ? [ K( 'h0.05', hold, 'out' ) ] : [ K( 'h0.034', mix( c, x, 1 + over ), 'out' ), K( 'h0.095', x, 'io' ) ] ),
			K( 'A1', hold, follow ? 'out' : 'lin', 'angry' ), K( 'r0.48', b, 'io' ), K( 'r1', g, 'io', 'neutral' )
		],
		...o
	};

}

// ---- locomotion ---------------------------------------------------------------------------------------------------

/** Cycle where each foot is on the ground for `duty` of the time and travels 2*amp backwards, so it can match ground speed exactly. */
function gait( base, o ) {

	const { amp, duty, lift, speed, kick = 0, bob, arms, lean = 0 } = o;
	const cyc = ( u, out, dir = 1 ) => {

		out.set( base );
		for ( let i = 0; i < 2; i ++ ) {

			const f = i ? C.FR : C.FL, p = frac( u + ( i ? 0 : 0.5 ) );
			const c = o.center[ i ];
			if ( p < duty ) {

				const s = p / duty;
				out[ f + 2 ] = c + amp - 2 * amp * s;
				out[ f + 1 ] = 0;
				out[ f + 4 ] = o.heel + sm( ( s - 0.6 ) / 0.4 ) * o.push; // roll off the ball

			} else {

				const s = ( p - duty ) / ( 1 - duty );
				out[ f + 2 ] = c - amp + 2 * amp * sm( s );
				out[ f + 1 ] = lift * sin( Math.PI * s ) ** 0.8 + 0.001 + kick * max( 0, sin( Math.PI * min( 1, s * 1.5 ) ) );
				out[ f + 4 ] = o.heel + ( 1 - s ) * ( o.push + kick * 140 ) - sm( ( s - 0.7 ) / 0.3 ) * o.push * 0.3;

			}

		}
		const step = sin( TAU * 2 * ( u - duty * 0.5 ) );
		out[ C.hips + 1 ] += bob * ( duty < 0.4 ? - cos( TAU * 2 * ( u - duty * 0.5 ) ) : step );
		out[ C.hr + 1 ] += lean * dir;
		arms?.( u, out );

	};
	return { cyc, loop: true, loco: { cycle: ( 2 * amp ) / duty, speed }, fade: 0.14, dur: ( 2 * amp ) / duty / speed, look: 0.8 };

}

// ---- the set -------------------------------------------------------------------------------------------------------

export function buildClips( style ) {

	const en = style === 'enma';
	const g = en ? ENMA : RAIKEN;
	const H = ( dx = 0, dy = 0, dz = 0 ) => [ g[ C.hips ] + dx, g[ C.hips + 1 ] + dy, g[ C.hips + 2 ] + dz ];
	const R0 = [ g[ C.FR ], g[ C.FR + 2 ] ], L0 = [ g[ C.FL ], g[ C.FL + 2 ] ];
	const fr = ( dz = 0, lift = 0, o ) => ( { p: [ R0[ 0 ], lift, R0[ 1 ] + dz ], ...o } );
	const fl = ( dz = 0, lift = 0, o ) => ( { p: [ L0[ 0 ], lift, L0[ 1 ] + dz ], ...o } );
	const hr0 = g[ C.hr ];
	const clips = {};
	const add = ( name, clip ) => { clips[ name ] = { loop: false, fade: 0.12, look: 1, plant: true, expr: en ? 'angry' : 'neutral', then: null, limb: null, ...clip }; };

	// ---- idle ----
	add( 'idle', en ? {
		loop: true, dur: 2.8, fade: 0.2,
		cyc: ( t, out ) => {

			out.set( g );
			const b = sin( TAU * t / 2.8 ), b2 = sin( TAU * t / 2.8 - 0.9 ), sway = sin( TAU * t / 5.6 );
			out[ C.hips + 1 ] += b * 0.016 - 0.005; out[ C.hips ] += sway * 0.022; out[ C.hips + 2 ] += sway * 0.018;
			out[ C.ch + 1 ] -= b2 * 4; out[ C.sp + 1 ] -= b2 * 1.5; out[ C.hd + 1 ] += b2 * 2; out[ C.hd ] += sway * 4;
			out[ C.HR + 1 ] += b2 * 0.04; out[ C.HL + 1 ] += sin( TAU * t / 2.8 - 1.6 ) * 0.045; out[ C.HR + 2 ] += sway * 0.03;
			const flex = 0.5 + 0.5 * sin( TAU * t / 1.4 );
			out[ C.HR + 11 ] += flex * 0.18; out[ C.HL + 11 ] -= flex * 0.15;

		}
	} : {
		loop: true, dur: 1.1, fade: 0.18,
		cyc: ( t, out ) => {

			out.set( g );
			// bouncing: quick rise off the balls of the feet, soft catch
			const u = frac( t / 0.55 ), b = sin( Math.PI * u ) ** 1.4 - 0.55, lag = sin( Math.PI * frac( u - 0.16 ) ) - 0.6, sway = sin( TAU * t / 2.2 );
			out[ C.hips + 1 ] += b * 0.034; out[ C.hips + 2 ] += sway * 0.035; out[ C.hips ] += sin( TAU * t / 4.4 ) * 0.012;
			out[ C.FR + 4 ] += 6 + b * 12; out[ C.FL + 4 ] += b * 12;
			out[ C.HR + 1 ] += lag * 0.055; out[ C.HL + 1 ] += lag * 0.035; out[ C.HR + 2 ] += sway * 0.045; out[ C.HL + 2 ] -= sway * 0.02;
			out[ C.hr ] += sway * 3; out[ C.sp + 1 ] -= b * 2; out[ C.hd + 1 ] += lag * 2;

		}
	} );

	// ---- movement ----
	const guardArms = ( amp ) => ( u, out ) => {

		out[ C.HR + 2 ] += amp * sin( TAU * u ); out[ C.HL + 2 ] -= amp * sin( TAU * u );
		out[ C.HR + 1 ] += amp * 0.5 * cos( TAU * 2 * u ); out[ C.HL + 1 ] += amp * 0.5 * cos( TAU * 2 * u );
		out[ C.hr ] += amp * 60 * sin( TAU * u );

	};
	const walkCommon = { center: en ? [ - 0.24, 0.36 ] : [ L0[ 1 ] + 0.02, R0[ 1 ] ], heel: g[ C.FR + 4 ], duty: 0.55, speed: en ? 2.2 : 3, bob: en ? 0.03 : 0.022 };
	const walkBase = pose( g, { hips: H( 0, en ? 0.01 : - 0.005 ) } );
	add( 'walkF', gait( walkBase, { ...walkCommon, amp: 0.2, lift: en ? 0.13 : 0.06, push: en ? 14 : 20, arms: guardArms( en ? 0.09 : 0.04 ), lean: en ? 7 : 4 } ) );
	add( 'walkB', gait( pose( walkBase, { sp: [ 3, - 1, 0 ], R: { p: en ? [ - 0.18, - 0.3, 0.6 ] : [ 0.14, 0.02, 0.6 ] } } ), { ...walkCommon, amp: 0.19, lift: en ? 0.1 : 0.05, push: 12, arms: guardArms( 0.03 ), lean: 4 } ) );

	const runBase = pose( g, en ? {
		hips: [ 0, 0.79, 0.04 ], hr: [ -4, 34, 0 ], sp: [ 0, 13, 0 ], ch: [ 0, 8, 0 ], hd: [ 0, 2, 0 ],
		R: { p: [ - 0.35, - 0.55, - 0.82 ], e: [ - 0.4, 1, 0 ], palm: [ 0, - 0.4, 1 ], flex: - 30 }, L: { p: [ 0.4, - 0.1, - 0.98 ], e: [ 0.4, 1, 0 ], palm: [ 0, - 0.4, 1 ], flex: - 30 },
		fr: { p: [ - 0.14, 0, 0 ], yaw: - 4 }, fl: { p: [ 0.14, 0, 0 ], yaw: 4 }
	} : {
		hips: [ 0, 0.85, 0.03 ], hr: [ -6, 29, 0 ], sp: [ 0, 11, 0 ], ch: [ 0, 8, 0 ], hd: [ 0, 4, 0 ],
		R: { p: [ 0.02, - 0.5, 0.2 ], e: [ - 0.3, - 0.4, - 1 ], palm: [ 1, 0, 0 ] }, L: { p: [ - 0.02, - 0.5, 0.2 ], e: [ 0.3, - 0.4, - 1 ], palm: [ - 1, 0, 0 ] },
		fr: { p: [ - 0.09, 0, 0 ], yaw: 0 }, fl: { p: [ 0.09, 0, 0 ], yaw: 0 }
	} );
	add( 'run', gait( runBase, {
		center: [ 0.1, 0.1 ], heel: 18, push: 50, duty: 0.27, amp: en ? 0.48 : 0.48, lift: 0.27, kick: en ? 0.14 : 0.22, speed: en ? 8 : 10, bob: en ? 0.05 : 0.045,
		arms: ( u, out ) => {

			const s = sin( TAU * ( u - 0.08 ) ), c = cos( TAU * ( u - 0.08 ) );
			out[ C.hr ] += s * ( en ? 14 : 10 ); out[ C.ch ] -= s * ( en ? 16 : 14 );
			if ( en ) { // claws trailing low, barely swinging: all the power is in the shoulders

				out[ C.HR + 1 ] += c * 0.1; out[ C.HL + 1 ] -= c * 0.1; out[ C.HR + 2 ] += s * 0.16; out[ C.HL + 2 ] -= s * 0.16;

			} else { // sprinter's pump

				out[ C.HR + 2 ] -= s * 0.56; out[ C.HL + 2 ] += s * 0.56;
				out[ C.HR + 1 ] += max( 0, - s ) * 0.45; out[ C.HL + 1 ] += max( 0, s ) * 0.45;

			}

		}
	} ) );

	add( 'backdash', timed( [
		K( 0, pose( g, { hips: H( 0, - 0.1, 0.05 ), sp: [ 0, 14, 0 ] } ) ),
		K( 0.07, pose( g, { hips: H( 0, 0.02, - 0.16 ), hr: [ hr0, - 14, 0 ], sp: [ 0, - 8, 0 ], fr: fr( - 0.05, 0.2, { pitch: - 10 } ), fl: fl( - 0.1, 0.1, { pitch: 30 } ), R: { p: [ 0.05, - 0.05, 0.85 ] }, L: { p: [ 0.1, - 0.1, 0.55 ] } } ), 'snap' ),
		K( 0.22, pose( g, { hips: H( 0, - 0.02, - 0.1 ), hr: [ hr0, - 6, 0 ], fr: fr( 0, 0.06 ), fl: fl( - 0.08, 0.02 ) } ), 'io' ),
		K( 0.34, pose( g, { hips: H( 0, - 0.1, 0 ), sp: [ 0, 12, 0 ] } ), 'io' ),
		K( 0.46, g )
	], { fade: 0.06, then: 'idle' } ) );

	const low = pose( g, { hips: [ 0, en ? 0.55 : 0.56, - 0.04 ], hr: [ hr0, 16, 0 ], sp: [ 0, 14, 0 ], ch: [ 0, 8, 0 ], hd: [ 0, 4, 0 ], R: { p: [ 0.1, - 0.02, 0.62 ] }, fl: fl( - 0.04, 0, { pitch: 40 } ) } );
	add( 'crouch', { loop: true, dur: 2, cyc: ( t, out ) => { out.set( low ); const b = sin( TAU * t / ( en ? 2.6 : 1.4 ) ); out[ C.hips + 1 ] += b * 0.008; out[ C.ch + 1 ] -= b * 1.5; out[ C.HR + 1 ] += b * 0.015; } } );

	// ---- air ----
	const air = pose( g, { hips: [ 0, 0.95, 0 ], fr: { k: [ - 0.06, - 0.6, 0.3 ], pitch: 25, knee: [ 0, 0, 1 ] }, fl: { k: [ 0.1, - 0.68, - 0.3 ], pitch: 45, knee: [ 0, 0, 1 ] } } );
	const tuck = pose( air, {
		hr: [ hr0 * 0.6, 8, 0 ], sp: [ 0, 8, 0 ],
		fr: { k: [ - 0.08, - 0.36, 0.42 ], pitch: 30 }, fl: { k: [ 0.12, - 0.52, - 0.22 ], pitch: 55 },
		R: { p: en ? [ - 0.6, - 0.1, 0.45 ] : [ - 0.15, - 0.25, 0.65 ] }, L: { p: en ? [ 0.65, 0.3, - 0.1 ] : [ 0.3, 0.05, 0.4 ] }
	} );
	add( 'jump', timed( [
		K( 0, pose( g, { hips: H( 0, - 0.2 ), sp: [ 0, 18, 0 ], R: { p: [ - 0.3, - 0.7, - 0.2 ] }, L: { p: [ 0.3, - 0.7, - 0.2 ] } } ) ),
		K( 0.13, pose( air, { hips: [ 0, 0.99, 0.02 ], sp: [ 0, - 5, 0 ], fr: { k: [ - 0.04, - 0.97, 0.05 ], pitch: 50 }, fl: { k: [ 0.06, - 0.95, - 0.18 ], pitch: 60 }, R: { p: [ - 0.3, 0.35, 0.55 ] }, L: { p: [ 0.3, 0.45, 0.3 ] } } ), 'snap' ),
		K( 0.36, tuck, 'io' ),
		K( 0.7, pose( tuck, { fr: { k: [ - 0.08, - 0.45, 0.38 ] } } ), 'io' )
	], { fade: 0.05, plant: false } ) );
	const falling = pose( air, {
		hr: [ hr0 * 0.6, 4, 0 ], sp: [ 0, 4, 0 ], hd: [ 0, 18, 0 ],
		R: { p: [ - 0.45, 0.05, - 0.72 ], e: [ - 1, - 0.5, - 0.3 ] }, L: { p: [ 0.4, 0.55, 0.45 ], e: [ 1, - 0.4, - 0.3 ] },
		fr: { k: [ - 0.06, - 0.84, 0.28 ], pitch: 20 }, fl: { k: [ 0.1, - 0.78, - 0.3 ], pitch: 35 }
	} );
	add( 'fall', { loop: true, dur: 0.6, plant: false, fade: 0.18, cyc: ( t, out ) => { out.set( falling ); const f = sin( TAU * t / 0.6 ); out[ C.HR + 1 ] += f * 0.05; out[ C.HL + 1 ] -= f * 0.05; out[ C.FR + 10 ] += f * 0.03; out[ C.FL + 10 ] -= f * 0.03; } } );
	const squash = pose( g, { hips: H( 0, - 0.27, 0.02 ), hr: [ hr0, 20, 0 ], sp: [ 0, 16, 0 ], hd: [ 0, 14, 0 ], R: { p: [ - 0.3, - 0.66, 0.4 ] }, L: { p: [ 0.45, - 0.55, 0.15 ] }, fr: fr( 0.03 ), fl: fl( - 0.04 ) } );
	add( 'land', timed( [ K( 0, mix( g, squash, 0.75 ) ), K( 0.06, squash, 'snap' ), K( 0.13, mix( squash, g, 0.12 ), 'io' ), K( 0.32, g, 'io' ) ], { fade: 0.045, then: 'idle' } ) );

	const dashAir = pose( air, {
		hips: [ 0, 0.95, 0.05 ], hr: [ 8, 46, 0 ], sp: [ 0, 8, 0 ], ch: [ 0, 2, 0 ], hd: [ 0, 8, 0 ],
		R: { p: en ? [ - 0.2, 0, 0.85 ] : [ - 0.3, - 0.55, - 0.75 ], e: [ - 1, 0.2, 0 ] }, L: { p: en ? [ 0.55, - 0.3, - 0.6 ] : [ 0.3, - 0.55, - 0.75 ], e: [ 1, 0.2, 0 ] },
		fr: { k: [ - 0.05, - 0.55, - 0.2 ], pitch: 50 }, fl: { k: [ 0.1, - 0.5, - 0.78 ], pitch: 65 }
	} );
	add( 'airdash', { loop: true, dur: 0.5, plant: false, fade: 0.06, cyc: ( t, out ) => { out.set( dashAir ); const f = sin( TAU * t * 9 ); out[ C.FL + 9 ] += f * 0.02; out[ C.HR + 1 ] += f * 0.015; } } );

	// ---- guard ----
	const guard = pose( g, en ? {
		hips: H( 0, - 0.04, - 0.05 ), hr: [ 18, 6, 0 ], sp: [ 0, 12, 0 ], ch: [ 0, 10, 0 ], hd: [ 0, 14, 0 ],
		R: { p: [ 0.4, 0.04, 0.46 ], e: [ - 0.7, - 1, 0.2 ], palm: [ 0, 0, - 1 ], flex: 0 }, L: { p: [ - 0.34, - 0.1, 0.5 ], e: [ 0.7, - 1, 0.2 ], palm: [ 0, 0, - 1 ], flex: 0 }
	} : {
		hips: H( 0, - 0.04, - 0.04 ), hr: [ 22, 4, 0 ], sp: [ 0, 8, 0 ], ch: [ 0, 8, 0 ], hd: [ 0, 16, 0 ],
		R: { p: [ 0.34, 0.14, 0.45 ], e: [ - 0.15, - 1, 0.15 ], palm: [ 0, 0, - 1 ] }, L: { p: [ - 0.36, 0.08, 0.47 ], e: [ 0.15, - 1, 0.15 ], palm: [ 0, 0, - 1 ] },
		fr: fr( 0, 0, { pitch: 4 } )
	} );
	add( 'block', timed( [ K( 0, guard ), K( 0.06, pose( guard, { hips: H( 0, - 0.06, - 0.06 ), ch: [ 0, 11, 0 ] } ), 'snap' ), K( 0.2, guard ) ], { fade: 0.06, look: 0.4 } ) );
	const lowGuard = pose( low, { sp: [ 0, 16, 0 ], hd: [ 0, 14, 0 ], R: { p: [ 0.34, 0.1, 0.46 ], e: [ - 0.2, - 1, 0.2 ], palm: [ 0, 0, - 1 ], flex: 0 }, L: { p: [ - 0.34, 0.06, 0.46 ], e: [ 0.2, - 1, 0.2 ], palm: [ 0, 0, - 1 ], flex: 0 } } );
	add( 'crouchBlock', timed( [ K( 0, lowGuard ), K( 0.2, lowGuard ) ], { fade: 0.07, look: 0.4 } ) );
	add( 'blockHit', timed( [
		K( 0, guard ),
		K( 0.045, pose( guard, { hips: H( 0, - 0.08, - 0.17 ), hr: [ hr0, - 6, 0 ], sp: [ 0, - 2, 0 ], ch: [ 4, 0, 0 ], hd: [ 0, 24, 0 ], R: { p: [ 0.3, 0.14, 0.34 ] }, L: { p: [ - 0.3, 0.1, 0.36 ] } } ), 'snap', 'hurt' ),
		K( 0.14, pose( guard, { hips: H( 0, - 0.07, - 0.13 ) } ), 'io' ),
		K( 0.36, guard, 'io', 'angry' )
	], { fade: 0.035, look: 0.4 } ) );
	add( 'guardBreak', timed( [
		K( 0, guard ),
		K( 0.07, pose( g, { hips: H( 0, - 0.02, - 0.18 ), hr: [ hr0 + 8, - 12, 0 ], sp: [ 0, - 14, 0 ], ch: [ 6, - 16, 0 ], hd: [ 12, - 24, 8 ], R: { p: [ - 0.5, 0.45, - 0.65 ], e: [ - 0.5, - 1, - 0.5 ], c: 0.2 }, L: { p: [ 0.45, 0.8, 0.3 ], e: [ 0.5, - 1, - 0.5 ], c: 0.2 }, fr: fr( - 0.08, 0.1, { pitch: - 8 } ) } ), 'snap', 'hurt' ),
		K( 0.3, pose( g, { hips: H( 0, - 0.1, - 0.3 ), hr: [ hr0, - 8, 4 ], sp: [ 0, - 6, 4 ], ch: [ 0, - 8, 0 ], hd: [ 6, - 10, 10 ], R: { p: [ - 0.45, - 0.45, - 0.6 ], c: 0.3 }, L: { p: [ 0.45, 0.2, 0.55 ], c: 0.3 }, fr: fr( - 0.22 ) } ), 'io' ),
		K( 0.62, pose( g, { hips: H( 0, - 0.14, - 0.18 ), sp: [ 0, 18, 0 ], hd: [ 0, 20, 0 ], R: { p: [ - 0.2, - 0.8, 0.3 ] }, L: { p: [ 0.25, - 0.8, 0.2 ] } } ), 'io', 'hurt' ),
		K( 0.95, g )
	], { fade: 0.035, look: 0.2, then: 'idle' } ) );

	// ---- normals ----
	add( 'jab', attack( g, [ 0.09, 0.08, 0.2 ], {
		limb: 'handR', over: 0.06, expr: 'angry',
		anti: { hips: H( 0, - 0.015, - 0.03 ), hr: [ hr0 - 8, 6, 0 ], ch: [ -12, 4, 0 ], R: { p: en ? [ - 0.45, - 0.2, 0.05 ] : [ - 0.04, - 0.16, 0.3 ] } },
		chamber: { hips: H( 0, - 0.025, - 0.01 ), R: { e: [ - 0.9, - 0.6, - 0.3 ] } },
		strike: {
			hips: H( 0.01, - 0.06, 0.19 ), hr: [ hr0 + 40, en ? 14 : 12, 0 ], sp: [ 9, 7, 0 ], ch: [ 14, 5, - 3 ], hd: [ 2, 9, 0 ],
			R: { p: [ 0.16, en ? 0.08 : 0.06, 1.02 ], e: [ - 1, - 0.35, 0 ], palm: [ 0, - 1, 0 ], flex: en ? - 35 : 0 },
			L: { p: [ - 0.18, 0.02, 0.36 ] }, fr: fr( 0.14 ), fl: fl( 0, 0, { pitch: g[ C.FL + 4 ] + 12, yaw: g[ C.FL + 3 ] - 12 } )
		}
	} ) );

	add( 'cross', attack( g, [ 0.13, 0.09, 0.27 ], {
		limb: 'handL', over: 0.07,
		anti: { hips: H( 0, - 0.04, - 0.04 ), hr: [ hr0 + 24, 8, 0 ], sp: [ 6, 4, 0 ], ch: [ 10, 4, 0 ], L: { p: en ? [ 0.5, 0.25, - 0.45 ] : [ 0.3, - 0.12, - 0.22 ], e: [ 1, - 0.4, - 0.6 ] }, R: { p: [ 0.15, - 0.05, 0.7 ] } },
		chamber: { hips: H( 0, - 0.055, 0.02 ) },
		strike: {
			hips: H( - 0.02, - 0.07, 0.22 ), hr: [ - 32, 11, 0 ], sp: [ - 14, 7, 0 ], ch: [ - 18, 7, 4 ], hd: [ - 2, 10, 0 ],
			L: { p: [ - 0.3, en ? 0.06 : 0.08, 0.96 ], e: [ 1, 0.1, - 0.1 ], palm: [ 0, - 1, 0 ], flex: en ? - 35 : 0 },
			R: { p: [ 0.06, - 0.12, 0.3 ], e: [ - 0.8, - 1, - 0.3 ], palm: [ 1, 0, 0 ] },
			fr: fr( 0.12, 0, { pitch: 0, yaw: - 8 } ), fl: fl( 0.1, 0, { pitch: 46, yaw: 8 } )
		}
	} ) );

	const kickArms = { R: { p: [ - 0.32, - 0.72, - 0.42 ], e: [ - 1, - 0.2, - 0.4 ] }, L: { p: en ? [ 0.3, 0.35, 0.45 ] : [ - 0.12, 0.14, 0.46 ], e: [ 1, - 0.8, 0 ] } };
	add( 'roundhouse', attack( g, [ 0.17, 0.09, 0.34 ], {
		limb: 'footR', over: 0.045,
		anti: { hips: [ 0.02, 0.89, - 0.1 ], hr: [ hr0 + 8, - 2, - 4 ], fl: fl( 0.02, 0, { yaw: 72, pitch: 18 } ), fr: { p: [ R0[ 0 ] - 0.06, 0.16, R0[ 1 ] - 0.14 ], pitch: 40 }, R: { p: [ - 0.25, - 0.2, 0.55 ] } },
		chamber: {
			hips: [ 0.02, 0.92, - 0.03 ], hr: [ 58, - 4, - 16 ], sp: [ - 6, - 2, - 4 ], fl: fl( 0.02, 0, { yaw: 95, pitch: 30 } ),
			fr: { k: [ - 0.34, - 0.14, 0.22 ], pitch: 45, knee: [ - 0.1, 0.5, 1 ] }, ...kickArms
		},
		strike: {
			hips: [ 0.01, 0.935, 0.1 ], hr: [ en ? 84 : 92, - 6, - 36 ], sp: [ - 14, - 4, - 8 ], ch: [ - 16, - 2, - 6 ], hd: [ 0, 8, - 8 ],
			fr: { k: [ 0.06, en ? 0.34 : 0.46, 0.9 ], pitch: 50, knee: [ - 0.6, 1, 0 ] }, fl: fl( 0.04, 0, { yaw: 118, pitch: 26 } )
		},
		back: {
			hips: [ 0.02, 0.91, - 0.02 ], hr: [ 60, - 2, - 12 ], sp: [ - 4, 2, - 2 ], ch: [ - 4, 2, 0 ], hd: [ 0, 8, 0 ],
			fr: { k: [ - 0.18, - 0.3, 0.3 ], pitch: 35, knee: [ 0, 0.4, 1 ] }, fl: fl( 0.02, 0, { yaw: 88, pitch: 24 } )
		}
	} ) );

	add( 'heavy', en ? attack( g, [ 0.24, 0.12, 0.4 ], {
		limb: 'handR', over: 0.08,
		anti: { hips: H( 0.02, - 0.02, - 0.12 ), hr: [ - 8, - 4, - 6 ], sp: [ - 10, - 6, - 6 ], ch: [ - 14, - 6, - 4 ], hd: [ 0, 8, 0 ], R: { p: [ - 0.55, 0.55, - 0.4 ], e: [ - 1, 0.1, - 0.3 ], palm: [ 0, - 0.3, 1 ], flex: - 25, c: [ 0.2, 0.8 ] }, L: { p: [ 0.15, 0.05, 0.75 ] }, fr: fr( 0, 0.07 ) },
		chamber: { hips: H( 0.02, 0.04, - 0.02 ), R: { p: [ - 0.4, 0.85, - 0.25 ] }, fr: fr( 0.18, 0.12 ) },
		strike: {
			hips: H( - 0.03, - 0.15, 0.26 ), hr: [ 52, 18, 8 ], sp: [ 14, 16, 8 ], ch: [ 18, 14, 6 ], hd: [ 0, 14, 0 ],
			R: { p: [ 0.42, - 0.04, 0.95 ], e: [ - 1, 0.3, 0 ], palm: [ 0.3, - 1, 0 ], flex: 20, c: [ 0.3, 0.9 ] },
			L: { p: [ 0.65, - 0.4, - 0.45 ], e: [ 0.6, 0.2, - 1 ] }, fr: fr( 0.28 ), fl: fl( 0, 0, { pitch: 30, yaw: 30 } )
		},
		follow: { R: { p: [ 0.55, - 0.7, 0.45 ] }, hips: H( - 0.03, - 0.19, 0.27 ), ch: [ 24, 18, 8 ] }
	} ) : attack( g, [ 0.22, 0.1, 0.36 ], {
		limb: 'handL', over: 0.08,
		anti: { hips: H( 0, - 0.06, - 0.08 ), hr: [ 52, 4, 0 ], sp: [ 8, 6, 0 ], ch: [ 14, 4, 0 ], L: { p: [ 0.4, - 0.3, - 0.3 ], e: [ 1, 0, - 0.5 ], palm: [ 0, - 1, 0 ] }, R: { p: [ 0.05, 0, 0.75 ] }, fr: fr( 0.02, 0.05 ) },
		chamber: { hips: H( 0, - 0.08, 0 ), L: { p: [ 0.72, 0.1, - 0.05 ], e: [ 1, 0.4, - 0.5 ] }, fr: fr( 0.2, 0.09 ) },
		strike: {
			hips: H( - 0.02, - 0.08, 0.3 ), hr: [ - 24, 14, - 4 ], sp: [ - 14, 9, 0 ], ch: [ - 20, 8, 6 ], hd: [ - 4, 12, 0 ],
			L: { p: [ - 0.48, 0.1, 0.86 ], e: [ 0.8, 0.8, 0 ], palm: [ 0, - 1, 0 ] },
			R: { p: [ - 0.25, - 0.45, - 0.2 ], e: [ - 0.6, - 0.4, - 1 ], palm: [ 1, 0, 0 ] },
			fr: fr( 0.3, 0, { pitch: 0, yaw: - 10 } ), fl: fl( 0.14, 0, { pitch: 52, yaw: - 4 } )
		},
		follow: { L: { p: [ - 0.66, 0, 0.7 ] }, ch: [ - 26, 10, 7 ] }
	} ) );

	add( 'sweep', attack( g, [ 0.19, 0.1, 0.34 ], {
		limb: 'footR', over: 0.04,
		anti: { hips: [ 0.02, 0.6, - 0.12 ], hr: [ 0, 14, 0 ], sp: [ 0, 14, 0 ], R: { p: [ - 0.3, - 0.3, 0.55 ] }, L: { p: [ 0.45, - 0.7, 0.3 ], c: 0.1 }, fr: fr( - 0.1 ), fl: fl( - 0.05, 0, { pitch: 45 } ) },
		chamber: { hips: [ 0.05, 0.44, - 0.18 ], hr: [ - 10, 18, 12 ], fr: { k: [ - 0.7, - 0.38, - 0.05 ], pitch: 20, knee: [ - 0.3, 1, 0.3 ] }, L: { p: [ 0.4, - 0.95, 0.25 ], e: [ 1, 0, - 0.6 ], palm: [ 0, - 1, 0 ], flex: - 60, c: 0.05 } },
		strike: {
			hips: [ 0.03, 0.44, - 0.12 ], hr: [ 66, 6, - 16 ], sp: [ 0, 12, - 10 ], ch: [ - 8, 8, - 8 ], hd: [ 0, 10, 0 ],
			fr: { k: [ - 0.04, - 0.38, 0.95 ], pitch: 55, yaw: 40, knee: [ 0, 1, 0 ] }, fl: fl( 0.02, 0, { yaw: 80, pitch: 55 } ),
			R: { p: [ - 0.75, - 0.2, - 0.45 ] }, L: { p: [ 0.35, - 0.95, - 0.1 ] }
		},
		follow: { hr: [ 92, 6, - 14 ], fr: { k: [ 0.5, - 0.4, 0.75 ] } },
		back: { hips: [ 0, 0.55, - 0.05 ], hr: [ 50, 10, 0 ], fr: { k: [ - 0.3, - 0.5, 0.4 ], pitch: 20 } }
	} ) );

	add( 'uppercut', attack( g, [ 0.17, 0.11, 0.4 ], {
		limb: 'handR', over: 0.09,
		anti: { hips: H( 0, - 0.17, 0 ), hr: [ hr0 - 14, 18, 4 ], sp: [ - 6, 14, 4 ], ch: [ - 8, 10, 4 ], hd: [ 0, 10, 0 ], R: { p: [ - 0.3, - 0.72, 0.12 ], e: [ - 0.8, 0, - 1 ], palm: [ 0, 1, 0 ], c: 1 }, L: { p: [ - 0.1, 0, 0.55 ] } },
		chamber: { hips: H( 0, - 0.2, 0.08 ), R: { p: [ - 0.2, - 0.9, 0.25 ] } },
		strike: {
			hips: [ - 0.01, 0.965, 0.22 ], hr: [ 54, - 8, - 4 ], sp: [ 10, - 10, - 4 ], ch: [ 14, - 14, - 6 ], hd: [ 2, - 12, 0 ],
			R: { p: [ 0.14, 0.36, 0.9 ], e: [ - 0.5, - 1, 0.3 ], palm: [ 0, 0, - 1 ] },
			L: { p: [ 0.28, - 0.66, - 0.3 ], e: [ 1, 0.2, - 0.7 ], palm: [ - 1, 0, 0 ] },
			fr: fr( 0.12, 0, { pitch: 48 } ), fl: fl( 0.08, 0, { pitch: 55 } )
		},
		through: true, follow: { hips: [ - 0.01, 1.0, 0.2 ], R: { p: [ 0.08, 0.92, 0.46 ] }, ch: [ 18, - 18, - 6 ], fr: fr( 0.12, 0.05, { pitch: 55 } ) }
	} ) );

	add( 'axekick', attack( g, [ 0.24, 0.12, 0.36 ], {
		limb: 'footR', over: 0.05,
		anti: { hips: [ 0, 0.9, - 0.1 ], hr: [ hr0 - 6, - 6, 0 ], fl: fl( 0, 0, { yaw: 60, pitch: 14 } ), fr: { k: [ - 0.12, - 0.35, 0.5 ], pitch: 30, knee: [ 0, 0.3, 1 ] } },
		chamber: {
			hips: [ 0, 0.945, - 0.02 ], hr: [ 30, - 20, - 8 ], sp: [ 0, - 6, 0 ], ch: [ 0, - 4, 0 ], hd: [ 0, 6, 0 ], fl: fl( 0, 0, { yaw: 66, pitch: 30 } ),
			fr: { k: [ - 0.12, 0.93, 0.34 ], pitch: 10, knee: [ 0, 0.4, - 1 ] }, ...kickArms
		},
		strike: {
			hips: [ 0, 0.9, 0.14 ], hr: [ 36, - 16, - 6 ], sp: [ 0, 4, 0 ], ch: [ 0, 8, 0 ],
			fr: { k: [ - 0.04, 0.16, 0.98 ], pitch: - 5, knee: [ 0, 1, 0 ] }, fl: fl( 0.04, 0, { yaw: 62, pitch: 20 } )
		},
		follow: { hips: [ 0, 0.78, 0.22 ], hr: [ 34, 14, 0 ], sp: [ 0, 14, 0 ], fr: { k: [ - 0.04, - 0.62, 0.74 ], pitch: 0 } },
		back: { hips: H( 0, - 0.04, 0.08 ), fr: fr( 0.1, 0.02 ) }
	} ) );

	// throw: reach, seize, heave round and hurl
	{

		const reach = pose( g, { hips: H( 0, - 0.05, 0.22 ), hr: [ 12, 14, 0 ], sp: [ 0, 10, 0 ], ch: [ 0, 8, 0 ], fr: fr( 0.2 ), R: { p: [ 0.06, 0, 0.95 ], e: [ - 1, - 0.4, 0 ], palm: [ 1, 0, 0 ], c: 0.15, flex: 0 }, L: { p: [ - 0.14, - 0.02, 0.93 ], e: [ 1, - 0.4, 0 ], palm: [ - 1, 0, 0 ], c: 0.15, flex: 0 } } );
		const seize = pose( reach, { R: { c: 0.9, p: [ 0.1, 0.02, 0.82 ] }, L: { c: 0.9, p: [ - 0.18, - 0.06, 0.8 ] } } );
		const heave = pose( seize, { hips: H( 0, - 0.02, - 0.06 ), hr: [ - 24, - 12, - 6 ], sp: [ - 12, - 10, - 6 ], ch: [ - 14, - 8, - 4 ], R: { p: [ - 0.3, 0.6, 0.4 ], e: [ - 1, - 0.3, - 0.3 ] }, L: { p: [ - 0.55, 0.45, 0.45 ] }, fr: fr( 0, 0.06 ) } );
		const slam = pose( seize, { hips: H( 0, - 0.2, 0.2 ), hr: [ 58, 34, 6 ], sp: [ 12, 22, 6 ], ch: [ 14, 16, 4 ], hd: [ 0, 20, 0 ], R: { p: [ 0.25, - 0.75, 0.6 ] }, L: { p: [ - 0.3, - 0.66, 0.65 ] }, fr: fr( 0.24 ), fl: fl( 0, 0, { pitch: 40, yaw: 70 } ) } );
		add( 'throw', {
			phases: { s: 0.12, a: 0.08, r: 0.6 }, limb: 'handR', fade: 0.07, look: 0.4,
			keys: [ K( 's0', g ), K( 's0.5', pose( g, { hips: H( 0, - 0.07, - 0.05 ), R: { p: [ - 0.3, - 0.1, 0.55 ], c: 0.1 }, L: { p: [ 0.3, - 0.1, 0.45 ], c: 0.1 } } ) ), K( 'h0', reach, 'acc', 'angry' ), K( 'A1', seize, 'out' ), K( 'r0.3', heave, 'io', 'shout' ), K( 'r0.46', slam, 'acc', 'shout' ), K( 'r0.66', pose( slam, { hips: H( 0, - 0.22, 0.2 ) } ), 'out' ), K( 'r1', g, 'io', 'neutral' ) ]
		} );

	}

	// ---- air normals ----
	add( 'airPunch', attack( tuck, [ 0.1, 0.1, 0.22 ], {
		limb: 'handR', over: 0.06, plant: false,
		anti: { hr: [ 8, 2, 0 ], R: { p: [ - 0.35, 0.05, 0.1 ], e: [ - 1, - 0.3, - 0.5 ], c: 1 } },
		chamber: { R: { p: [ - 0.4, 0.18, 0.15 ] } },
		strike: {
			hr: [ 50, 22, 0 ], sp: [ 8, 8, 0 ], ch: [ 14, 8, 0 ], hd: [ 0, 18, 0 ],
			R: { p: [ 0.18, - 0.34, 0.94 ], e: [ - 1, 0.2, 0 ], palm: [ 0, - 1, 0 ] }, L: { p: [ 0.45, - 0.1, - 0.5 ], e: [ 1, 0, - 0.5 ] },
			fr: { k: [ - 0.06, - 0.66, - 0.1 ] }, fl: { k: [ 0.12, - 0.3, - 0.5 ] }
		}
	} ) );
	add( 'airKick', attack( tuck, [ 0.13, 0.14, 0.24 ], {
		limb: 'footR', over: 0.05, plant: false,
		anti: { fr: { k: [ - 0.12, - 0.3, 0.3 ] }, hr: [ 30, - 4, 0 ] },
		chamber: { fr: { k: [ - 0.22, - 0.12, 0.32 ], knee: [ - 0.2, 0.6, 1 ] }, hr: [ 62, - 14, - 12 ] },
		strike: {
			hr: [ 78, - 16, - 26 ], sp: [ - 12, - 4, - 6 ], ch: [ - 14, - 2, - 4 ], hd: [ 0, 16, - 4 ],
			fr: { k: [ 0.02, - 0.28, 0.96 ], pitch: 30, knee: [ - 0.5, 1, 0 ] }, fl: { k: [ 0.2, - 0.34, - 0.16 ], pitch: 50 },
			R: { p: [ - 0.6, - 0.2, - 0.6 ], e: [ - 1, - 0.2, 0 ] }, L: { p: [ 0.1, 0.15, 0.5 ] }
		}
	} ) );
	add( 'airSpike', en ? attack( tuck, [ 0.2, 0.12, 0.3 ], {
		limb: 'handR', over: 0.08, plant: false,
		anti: { hr: [ 10, - 14, 0 ], sp: [ 0, - 14, 0 ], ch: [ 0, - 12, 0 ], R: { p: [ 0.22, 0.85, - 0.3 ], e: [ - 1, 0, 0 ], c: [ 0.8, 0.9 ] }, L: { p: [ - 0.22, 0.85, - 0.3 ], e: [ 1, 0, 0 ], c: [ 0.8, 0.9 ] } },
		chamber: { fr: { k: [ - 0.1, - 0.55, - 0.2 ] }, fl: { k: [ 0.14, - 0.45, - 0.55 ] } },
		strike: {
			hr: [ 8, 36, 0 ], sp: [ 0, 24, 0 ], ch: [ 0, 18, 0 ], hd: [ 0, 34, 0 ],
			R: { p: [ 0.3, - 0.66, 0.68 ], e: [ - 1, 0.2, 0.2 ] }, L: { p: [ - 0.3, - 0.66, 0.68 ], e: [ 1, 0.2, 0.2 ] },
			fr: { k: [ - 0.1, - 0.36, 0.35 ] }, fl: { k: [ 0.14, - 0.55, - 0.4 ] }
		}
	} ) : attack( tuck, [ 0.2, 0.12, 0.3 ], {
		limb: 'footR', over: 0.05, plant: false,
		anti: { hr: [ 30, 10, 0 ], fr: { k: [ - 0.15, 0.05, 0.55 ], knee: [ 0, 1, 0 ] } },
		chamber: { hr: [ 40, - 28, 0 ], fr: { k: [ - 0.08, 0.82, 0.5 ], knee: [ 0, 0.3, - 1 ] } },
		strike: {
			hr: [ 40, 26, 0 ], sp: [ 0, 14, 0 ], ch: [ 0, 8, 0 ], hd: [ 0, 30, 0 ],
			fr: { k: [ - 0.02, - 0.56, 0.82 ], pitch: - 10 }, fl: { k: [ 0.16, - 0.3, - 0.4 ] },
			R: { p: [ - 0.3, - 0.1, - 0.88 ] }, L: { p: [ 0.35, 0.55, 0.4 ] }
		},
		follow: { fr: { k: [ - 0.02, - 0.86, 0.45 ] } }
	} ) );

	// ---- hit reactions ----
	const react = ( name, keys, o ) => add( name, timed( keys, { fade: 0.03, look: 0, expr: 'hurt', then: 'idle', ...o } ) );
	const high = pose( g, {
		hips: H( 0, - 0.01, - 0.13 ), hr: [ hr0 - 8, - 10, 0 ], sp: [ - 6, - 14, - 4 ], ch: [ - 12, - 20, - 6 ], hd: [ - 18, - 38, - 12 ],
		R: { p: [ - 0.35, - 0.72, - 0.35 ], e: [ - 1, 0, - 0.6 ], c: 0.35 }, L: { p: [ 0.35, 0.3, 0.6 ], e: [ 1, - 0.8, 0 ], c: 0.35 },
		fr: fr( - 0.04, 0.05, { pitch: - 6 } )
	} );
	react( 'hitHigh', [ K( 0, mix( g, high, 0.8 ) ), K( 0.05, high, 'snap' ), K( 0.14, mix( high, g, 0.2 ), 'io' ), K( 0.3, mix( high, g, 0.72 ), 'io' ), K( 0.46, g, 'io' ) ] );
	const gut = pose( g, {
		hips: H( 0, - 0.08, - 0.19 ), hr: [ hr0 + 6, 26, 0 ], sp: [ 0, 24, 4 ], ch: [ - 4, 18, 4 ], hd: [ - 6, 18, 8 ],
		R: { p: [ 0.22, - 0.72, 0.42 ], e: [ - 1, 0, - 0.5 ], c: 0.4 }, L: { p: [ - 0.24, - 0.66, 0.42 ], e: [ 1, 0, - 0.5 ], c: 0.4 },
		fr: fr( - 0.04 )
	} );
	react( 'hitLow', [ K( 0, mix( g, gut, 0.8 ) ), K( 0.05, gut, 'snap' ), K( 0.16, mix( gut, g, 0.15 ), 'io' ), K( 0.32, mix( gut, g, 0.68 ), 'io' ), K( 0.48, g, 'io' ) ] );
	const heavyHit = pose( g, {
		hips: H( 0.02, - 0.04, - 0.3 ), hr: [ hr0 - 18, - 18, - 6 ], sp: [ - 8, - 20, - 8 ], ch: [ - 14, - 26, - 10 ], hd: [ - 24, - 46, - 16 ],
		R: { p: [ - 0.45, - 0.3, - 0.78 ], e: [ - 1, 0, 0 ], c: 0.3 }, L: { p: [ 0.35, 0.72, 0.45 ], e: [ 1, - 0.4, 0 ], c: 0.3 },
		fr: fr( - 0.1, 0.18, { pitch: - 15 } ), fl: fl( - 0.14 )
	} );
	react( 'hitHeavy', [
		K( 0, mix( g, heavyHit, 0.75 ) ), K( 0.06, heavyHit, 'snap' ),
		K( 0.2, pose( heavyHit, { hips: H( 0.02, - 0.1, - 0.36 ), ch: [ - 10, - 14, - 6 ], fr: fr( - 0.3, 0.02 ) } ), 'out' ),
		K( 0.45, pose( g, { hips: H( 0, - 0.17, - 0.22 ), sp: [ 0, 20, 0 ], ch: [ 0, 12, 0 ], hd: [ 0, 22, 6 ], R: { p: [ - 0.2, - 0.7, 0.45 ] }, L: { p: [ 0.35, - 0.6, 0.2 ] }, fr: fr( - 0.12 ), fl: fl( - 0.12 ) } ), 'io' ),
		K( 0.8, g, 'io', 'angry' )
	], {} );

	// launched: arched back, limbs dragging behind the motion, slowly turning over
	const arch = pose( air, {
		hips: [ 0, 0.95, - 0.05 ], hr: [ 22, - 22, - 6 ], sp: [ - 4, - 18, - 4 ], ch: [ - 8, - 22, - 4 ], hd: [ - 8, - 40, - 10 ],
		R: { p: [ - 0.3, - 0.25, 0.9 ], e: [ - 1, - 0.6, 0 ], c: 0.3 }, L: { p: [ 0.4, 0.5, 0.75 ], e: [ 1, - 0.5, 0 ], c: 0.3 },
		fr: { k: [ - 0.14, - 0.7, 0.55 ], pitch: 35, knee: [ 0, 0.3, 1 ] }, fl: { k: [ 0.2, - 0.86, 0.2 ], pitch: 50 }, spin: [ 0, 0, 0 ]
	} );
	react( 'launch', [
		K( 0, mix( g, arch, 0.7 ) ), K( 0.07, pose( arch, { ch: [ - 10, - 30, - 6 ], spin: [ - 8, 0, 0 ] } ), 'snap' ),
		K( 0.34, pose( arch, { spin: [ - 36, 0, 4 ], fr: { k: [ - 0.14, - 0.52, 0.68 ] } } ), 'lin' ),
		K( 0.75, pose( arch, { spin: [ - 70, 0, 8 ], R: { p: [ - 0.6, 0.35, 0.5 ] }, L: { p: [ 0.65, 0.55, 0.3 ] }, fl: { k: [ 0.2, - 0.7, 0.45 ] } } ), 'lin' ),
		K( 1.35, pose( arch, { spin: [ - 96, 0, 10 ], sp: [ 0, - 8, 0 ], ch: [ 0, - 10, 0 ], hd: [ 0, - 25, 0 ], R: { p: [ - 0.65, 0.45, 0.4 ] }, L: { p: [ 0.7, 0.55, 0.2 ] } } ), 'lin' )
	], { plant: false, then: null } );

	const splat = pose( air, {
		hips: [ 0, 0.95, - 0.1 ], hr: [ 34, - 6, 0 ], sp: [ 6, - 10, 0 ], ch: [ 12, - 12, 0 ], hd: [ 0, - 26, 0 ],
		R: { p: [ - 0.35, 0.6, - 0.72 ], e: [ 0, - 1, - 0.5 ], palm: [ 0, 0, 1 ], c: 0.2 }, L: { p: [ 0.4, - 0.45, - 0.75 ], e: [ 0, - 1, - 0.5 ], palm: [ 0, 0, 1 ], c: 0.2 },
		fr: { k: [ - 0.2, - 0.68, 0.62 ], pitch: 30 }, fl: { k: [ 0.25, - 0.8, - 0.52 ], pitch: 45 }
	} );
	react( 'wallSplat', [
		K( 0, pose( splat, { hips: [ 0, 0.95, - 0.2 ], ch: [ 12, - 26, 0 ], hd: [ 0, - 45, 0 ] } ) ),
		K( 0.05, pose( splat, { hips: [ 0, 0.95, - 0.16 ], sp: [ 6, - 2, 0 ], ch: [ 12, - 2, 0 ] } ), 'snap' ),
		K( 0.2, splat, 'out' ),
		K( 0.55, pose( splat, { hips: [ 0, 0.9, - 0.08 ], hd: [ 8, 20, 12 ], sp: [ 6, 4, 4 ], R: { p: [ - 0.35, - 0.5, - 0.7 ] }, L: { p: [ 0.4, - 0.7, - 0.55 ] } } ), 'io' )
	], { plant: false, then: null } );

	const lying = pose( air, {
		hips: [ 0, 0.165, - 0.1 ], hr: [ 0, - 88, 0 ], sp: [ 0, 1, 0 ], ch: [ 0, - 2, 0 ], hd: [ 12, - 78, 0 ],
		R: { p: [ - 0.82, - 0.12, - 0.2 ], e: [ 0, 0.2, 1 ], palm: [ 0, 1, 0 ], flex: 0, c: 0.3 }, L: { p: [ 0.72, - 0.13, 0.35 ], e: [ 0.3, 0.2, - 1 ], palm: [ 0, 1, 0 ], flex: 0, c: 0.4 },
		fr: { k: [ - 0.16, - 0.06, 0.98 ], pitch: 15, yaw: - 28, knee: [ 0, 1, 0 ] }, fl: { k: [ 0.3, - 0.04, 0.82 ], pitch: 10, yaw: 30, knee: [ 0.2, 1, 0 ] }, spin: [ 0, 0, 0 ]
	} );
	const slamDown = pose( lying, { hips: [ 0, 0.13, - 0.02 ], sp: [ 0, 10, 0 ], ch: [ 0, 8, 0 ], hd: [ 8, - 58, 0 ], R: { p: [ - 0.7, 0.3, - 0.1 ] }, L: { p: [ 0.6, 0.35, 0.3 ] }, fr: { k: [ - 0.14, 0.42, 0.86 ] }, fl: { k: [ 0.24, 0.28, 0.8 ] } } );
	const bounce = ( h ) => [
		K( 0, pose( lying, { hips: [ 0, 0.5, 0.02 ], hr: [ 8, - 58, 0 ], ch: [ 0, - 14, 0 ], hd: [ 0, - 40, 0 ], R: { p: [ - 0.6, 0.2, 0.55 ] }, L: { p: [ 0.6, 0.3, 0.5 ] }, fr: { k: [ - 0.14, - 0.3, 0.85 ] }, fl: { k: [ 0.2, - 0.5, 0.65 ] } } ) ),
		K( 0.08, slamDown, 'in' ),
		K( 0.22, pose( lying, { hips: [ 0, 0.165 + h, - 0.14 ], sp: [ 0, - 6, 0 ], ch: [ 0, - 10, 0 ], hd: [ 12, - 88, 0 ], R: { p: [ - 0.75, 0.12, - 0.2 ] }, L: { p: [ 0.68, 0.14, 0.3 ] }, fr: { k: [ - 0.14, 0.3, 0.9 ] }, fl: { k: [ 0.25, 0.12, 0.85 ] } } ), 'out' ),
		K( 0.38, pose( lying, { hips: [ 0, 0.15, - 0.12 ], fr: { k: [ - 0.16, - 0.1, 0.95 ] } } ), 'in' ),
		K( 0.47, pose( lying, { hips: [ 0, 0.2, - 0.11 ], fr: { k: [ - 0.16, 0.04, 0.96 ] } } ), 'out' ),
		K( 0.62, lying, 'io', 'closed' )
	];
	react( 'knockdown', bounce( 0.17 ), { plant: false, then: null, fade: 0.05 } );
	react( 'groundbounce', bounce( 0.62 ), { plant: false, then: null, fade: 0.04 } );
	react( 'getup', [
		K( 0, lying ),
		K( 0.24, pose( lying, { hips: [ 0, 0.19, - 0.12 ], hr: [ 0, - 70, 0 ], sp: [ 0, 16, 0 ], ch: [ 0, 14, 0 ], hd: [ 0, - 20, 0 ], fr: { k: [ - 0.12, 0.55, 0.45 ], knee: [ 0, 0.3, 1 ] }, fl: { k: [ 0.18, 0.4, 0.55 ], knee: [ 0, 0.3, 1 ] }, R: { p: [ - 0.5, - 0.5, - 0.3 ] }, L: { p: [ 0.5, - 0.5, - 0.3 ] } } ), 'io', 'hurt' ),
		K( 0.5, pose( g, { hips: [ 0.02, 0.5, - 0.15 ], hr: [ hr0, 16, - 6 ], sp: [ 0, 18, 0 ], hd: [ 0, 14, 0 ], R: { p: [ - 0.1, - 0.55, 0.5 ] }, L: { p: [ 0.45, - 0.9, 0.2 ], palm: [ 0, - 1, 0 ], flex: - 60, c: 0.1 }, fr: fr( - 0.04 ), fl: fl( - 0.12, 0, { pitch: 62 } ) } ), 'io', 'angry' ),
		K( 0.72, pose( g, { hips: H( 0, - 0.14, - 0.05 ), sp: [ 0, 12, 0 ] } ), 'io' ),
		K( 0.95, g, 'io' )
	], { fade: 0.08, expr: 'angry' } );

	// ---- specials ----
	add( 'fireball', en ? attack( g, [ 0.3, 0.12, 0.38 ], { // javelin
		limb: 'handR', over: 0.06,
		anti: { hips: H( 0, - 0.02, - 0.14 ), hr: [ - 18, - 6, - 4 ], sp: [ - 8, - 6, - 4 ], ch: [ - 10, - 6, - 4 ], R: { p: [ - 0.5, 0.3, - 0.6 ], e: [ - 0.8, - 0.6, 0 ], palm: [ 0, 1, 0 ], c: [ 0.8, 0.85 ] }, L: { p: [ - 0.1, 0.12, 0.92 ], palm: [ 0, - 1, 0 ], flex: - 10 }, fr: fr( 0, 0.1 ) },
		chamber: { hips: H( 0, 0.02, - 0.05 ), R: { p: [ - 0.45, 0.56, - 0.5 ] }, fr: fr( 0.2, 0.2 ), ch: [ - 14, - 10, - 4 ] },
		strike: {
			hips: H( - 0.02, - 0.1, 0.28 ), hr: [ 56, 14, 6 ], sp: [ 12, 12, 6 ], ch: [ 16, 10, 4 ], hd: [ 0, 10, 0 ],
			R: { p: [ 0.24, 0.22, 0.95 ], e: [ - 1, 0.2, 0 ], palm: [ 0, - 1, 0 ], c: [ 0.1, 0.3 ] }, L: { p: [ 0.6, - 0.45, - 0.45 ], e: [ 1, 0, - 0.6 ] },
			fr: fr( 0.34 ), fl: fl( 0.06, 0, { pitch: 42, yaw: 24 } )
		},
		follow: { R: { p: [ 0.5, - 0.4, 0.75 ] }, ch: [ 22, 18, 6 ], hips: H( - 0.02, - 0.14, 0.3 ) }
	} ) : attack( g, [ 0.26, 0.12, 0.34 ], { // rear palm thrust
		limb: 'handL', over: 0.06,
		anti: { hips: H( 0, - 0.08, - 0.08 ), hr: [ 48, 6, 0 ], ch: [ 14, 4, 0 ], L: { p: [ 0.14, - 0.72, - 0.28 ], e: [ 0.6, 0, - 1 ], palm: [ 0, 1, 0 ], c: 0.25 }, R: { p: [ 0.55, - 0.4, 0.35 ], e: [ - 1, - 0.5, 0 ], palm: [ 0, - 1, 0 ], c: 0.25 } },
		chamber: { hips: H( 0, - 0.1, - 0.02 ), L: { p: [ 0.2, - 0.68, - 0.4 ] } },
		strike: {
			hips: H( - 0.01, - 0.09, 0.22 ), hr: [ - 14, 10, 0 ], sp: [ - 10, 6, 0 ], ch: [ - 14, 6, 0 ], hd: [ - 2, 10, 0 ],
			L: { p: [ - 0.3, - 0.08, 0.96 ], e: [ 1, - 0.4, 0 ], palm: [ 0, - 1, 0 ], flex: - 72, c: [ 0.05, 0.3 ] },
			R: { p: [ - 0.12, - 0.55, - 0.05 ], e: [ - 0.6, - 0.2, - 1 ], palm: [ 0, 1, 0 ], c: 0.9 },
			fr: fr( 0.16, 0, { pitch: 0 } ), fl: fl( 0.04, 0, { pitch: 36, yaw: 14 } )
		}
	} ) );

	// charge: braced and trembling while the aura builds
	const chargeP = pose( g, en ? {
		hips: [ 0, 0.71, 0 ], hr: [ -10, - 4, 0 ], sp: [ 0, - 8, 0 ], ch: [ 0, - 12, 0 ], hd: [ 0, - 14, 0 ],
		R: { p: [ - 0.55, - 0.5, - 0.66 ], e: [ - 0.6, 0.2, - 1 ], palm: [ 0.3, 0.2, 1 ], flex: - 25, c: [ 0.3, 0.85 ] }, L: { p: [ 0.42, - 0.05, 0.86 ], e: [ 0.6, 0.2, - 1 ], palm: [ - 0.3, 0.2, 1 ], flex: - 25, c: [ 0.3, 0.85 ] },
		fr: { p: [ - 0.4, 0, 0.55 ], yaw: - 30 }, fl: { p: [ 0.42, 0, - 0.46 ], yaw: 46, pitch: 0 }
	} : {
		hips: [ 0, 0.72, - 0.01 ], hr: [ -8, 14, 0 ], sp: [ 0, 10, 0 ], ch: [ 0, 2, 0 ], hd: [ 0, 14, 0 ],
		R: { p: [ - 0.3, - 0.56, - 0.24 ], e: [ - 0.5, 0.1, - 1 ], palm: [ 0, 1, 0 ], c: 1 }, L: { p: [ 0.12, - 0.46, 0.5 ], e: [ 0.7, 0, - 1 ], palm: [ 0, 1, 0 ], c: 1 },
		fr: { p: [ - 0.28, 0, 0.48 ], yaw: - 20, pitch: 0 }, fl: { p: [ 0.3, 0, - 0.36 ], yaw: 45, pitch: 4 }
	} );
	add( 'charge', {
		loop: true, dur: 1.2, fade: 0.14, look: 0.3, expr: 'shout',
		cyc: ( t, out ) => {

			out.set( chargeP );
			const j = sin( t * 71 ) * sin( t * 43 ), k = sin( t * 59 + 1.7 ), b = sin( TAU * t / 0.8 );
			out[ C.hips + 1 ] += b * 0.014 + j * 0.006; out[ C.ch + 1 ] += k * 1.4 - b * 3; out[ C.hd + 1 ] += j * 2 - b * 2;
			out[ C.HR + 1 ] += j * 0.018 + b * 0.02; out[ C.HL + 1 ] += k * 0.018 + b * 0.02;

		}
	} );
	const coil = pose( g, { hips: H( 0, - 0.2, 0 ), hr: [ 14, 20, 0 ], sp: [ 0, 20, 0 ], ch: [ 0, 14, 0 ], hd: [ 0, 24, 0 ], R: { p: [ 0.55, - 0.1, 0.4 ], e: [ - 1, - 0.6, 0 ], c: 1 }, L: { p: [ - 0.55, - 0.16, 0.4 ], e: [ 1, - 0.6, 0 ], c: 1 } } );
	const burst = pose( chargeP, { hips: [ 0, en ? 0.86 : 0.91, 0 ], hr: [ 10, - 8, 0 ], sp: [ 0, - 14, 0 ], ch: [ 0, - 20, 0 ], hd: [ 0, - 26, 0 ], R: { p: [ - 0.52, - 0.62, - 0.55 ] }, L: { p: [ 0.52, - 0.5, 0.62 ] } } );
	add( 'powerup', timed( [ K( 0, coil ), K( 0.16, pose( coil, { hips: H( 0, - 0.24, 0 ) } ), 'out', 'angry' ), K( 0.23, mix( coil, burst, 1.08 ), 'acc', 'shout' ), K( 0.33, burst, 'io' ), K( 0.65, pose( burst, { ch: [ 0, - 17, 0 ] } ) ), K( 0.95, g, 'io', 'angry' ) ], { fade: 0.07, look: 0.2, then: 'idle' } ) );

	// ---- beam ----
	const gather = pose( g, en ? { // a sun held over the head
		hips: [ 0, 0.77, - 0.08 ], hr: [ 8, - 6, 0 ], sp: [ 0, - 10, 0 ], ch: [ 0, - 14, 0 ], hd: [ 0, - 6, 0 ],
		R: { p: [ 0.06, 0.9, - 0.18 ], e: [ - 1, - 0.2, - 0.2 ], palm: [ 0.8, 0.4, 0 ], flex: - 30, c: [ 0.2, 0.7 ] }, L: { p: [ - 0.06, 0.9, - 0.18 ], e: [ 1, - 0.2, - 0.2 ], palm: [ - 0.8, 0.4, 0 ], flex: - 30, c: [ 0.2, 0.7 ] },
		fr: { p: [ - 0.3, 0, 0.42 ], yaw: - 18 }, fl: { p: [ 0.34, 0, - 0.3 ], yaw: 50 }
	} : { // cupped at the hip nearest the camera, coiled away from the target
		hips: [ - 0.02, 0.77, - 0.12 ], hr: [ - 34, 8, 0 ], sp: [ - 8, 8, 0 ], ch: [ - 10, 6, 0 ], hd: [ 0, 10, 0 ],
		R: { p: [ - 0.14, - 0.6, - 0.3 ], e: [ - 0.6, 0.1, - 1 ], palm: [ 0.2, - 1, 0 ], flex: 5, c: [ 0.15, 0.45 ] }, L: { p: [ - 0.56, - 0.74, - 0.24 ], e: [ 0.2, - 0.8, 0.6 ], palm: [ - 0.2, 1, 0 ], flex: 5, c: [ 0.15, 0.45 ] },
		fr: { p: [ - 0.16, 0, 0.44 ], yaw: - 8, pitch: 0 }, fl: { p: [ 0.24, 0, - 0.3 ], yaw: 40, pitch: 8 }
	} );
	add( 'beamCharge', {
		loop: true, dur: 1, fade: 0.2, look: 0.4, expr: 'angry',
		cyc: ( t, out ) => {

			out.set( gather );
			const j = sin( t * 67 ) * sin( t * 39 ), b = sm( t / 1.1 );
			out[ C.hips + 1 ] += j * 0.004 - b * 0.03; out[ C.ch + 1 ] += j * 0.8; out[ C.ch ] -= b * ( en ? 0 : 7 ); out[ C.hr ] -= b * ( en ? 0 : 6 );
			out[ C.HR + 1 ] += j * 0.012; out[ C.HL + 1 ] -= j * 0.012; out[ C.hd + 1 ] += b * 5;

		}
	} );
	const thrust = pose( g, en ? {
		hips: [ 0, 0.71, 0.14 ], hr: [ 6, 14, 0 ], sp: [ 0, 8, 0 ], ch: [ 0, 8, 0 ], hd: [ 0, 8, 0 ],
		R: { p: [ 0.22, - 0.06, 0.96 ], e: [ - 1, - 0.1, 0 ], palm: [ 0, - 1, 0 ], flex: - 62, c: [ 0.12, 0.7 ] }, L: { p: [ - 0.22, - 0.44, 0.88 ], e: [ 1, - 0.5, 0 ], palm: [ 0, 1, 0 ], flex: - 62, c: [ 0.12, 0.7 ] },
		fr: { p: [ - 0.3, 0, 0.56 ], yaw: - 16 }, fl: { p: [ 0.34, 0, - 0.42 ], yaw: 48, pitch: 10 }
	} : {
		hips: [ 0, 0.77, 0.1 ], hr: [ 10, 13, 0 ], sp: [ 0, 6, 0 ], ch: [ 0, 6, 0 ], hd: [ 0, 8, 0 ],
		R: { p: [ 0.3, - 0.16, 0.96 ], e: [ - 1, - 0.5, 0 ], palm: [ 0.15, - 1, 0 ], flex: - 74, c: [ 0.05, 0.3 ] }, L: { p: [ - 0.3, - 0.34, 0.92 ], e: [ 1, - 0.6, 0 ], palm: [ - 0.15, 1, 0 ], flex: - 74, c: [ 0.05, 0.3 ] },
		fr: { p: [ - 0.14, 0, 0.55 ], yaw: - 4, pitch: 0 }, fl: { p: [ 0.24, 0, - 0.42 ], yaw: 45, pitch: 26 }
	} );
	const kickback = pose( thrust, { hips: [ 0, thrust[ C.hips + 1 ] - 0.015, thrust[ C.hips + 2 ] - 0.07 ], sp: [ 0, 2, 0 ], ch: [ 0, 1, 0 ], R: { p: en ? [ 0.22, - 0.06, 0.9 ] : [ 0.3, - 0.16, 0.89 ] }, L: { p: en ? [ - 0.22, - 0.44, 0.82 ] : [ - 0.3, - 0.34, 0.85 ] } } );
	add( 'beamFire', {
		phases: { s: 0.12, a: 1.3, r: 0.42 }, limb: 'handR', fade: 0.07, look: 0.2, shake: true,
		keys: [
			K( 's0', gather ), K( 's0.4', mix( gather, thrust, - 0.08 ), 'io', 'angry' ), K( 'h0', thrust, 'acc', 'shout' ),
			K( 'h0.05', mix( gather, thrust, 1.07 ), 'out' ), K( 'h0.14', kickback, 'io' ), K( 'h0.34', thrust, 'io' ), K( 'A1', mix( thrust, kickback, 0.8 ), 'lin', 'shout' ),
			K( 'r0.35', pose( thrust, { hips: H( 0, - 0.06, - 0.06 ), ch: [ 0, - 8, 0 ], R: { p: [ - 0.15, - 0.4, 0.75 ] }, L: { p: [ 0.15, - 0.45, 0.7 ] } } ), 'out', 'angry' ),
			K( 'r1', g, 'io', 'neutral' )
		]
	} );

	add( 'teleport', timed( [
		K( 0, g ), K( 0.07, pose( coil, { hips: H( 0, - 0.34, 0 ), R: { p: [ 0.65, 0.05, 0.35 ], c: en ? 0.6 : 0.1 }, L: { p: [ - 0.65, - 0.05, 0.3 ] } } ), 'snap' ),
		K( 0.2, pose( g, { hips: H( 0, - 0.18, 0 ), sp: [ 0, 12, 0 ] } ), 'out' ), K( 0.36, g )
	], { fade: 0.04, then: 'idle' } ) );

	// ---- super choreography ----
	const rush = pose( g, {
		hips: [ 0, 0.8, 0.1 ], hr: [ 22, 34, 0 ], sp: [ 6, 10, 0 ], ch: [ 8, 6, 0 ], hd: [ 0, 8, 0 ],
		R: { p: en ? [ - 0.45, - 0.3, 0.75 ] : [ 0.3, - 0.12, 0.5 ], e: [ - 1, - 0.2, 0.3 ] }, L: { p: en ? [ 0.6, - 0.25, - 0.6 ] : [ 0.35, - 0.2, - 0.85 ], e: [ 1, 0, - 0.3 ] },
		fr: { k: [ - 0.08, - 0.66, 0.56 ], pitch: 0, knee: [ 0, 0, 1 ] }, fl: { k: [ 0.1, - 0.52, - 0.74 ], pitch: 62, knee: [ 0, 0, 1 ] }
	} );
	add( 'rushDash', { loop: true, dur: 0.4, plant: false, fade: 0.05, expr: 'shout', cyc: ( t, out ) => { out.set( rush ); const f = sin( t * 46 ); out[ C.hips + 1 ] += f * 0.008; out[ C.HL + 1 ] += f * 0.02; out[ C.FL + 9 ] += f * 0.025; } } );

	// flurry: alternating strikes, each one snapping out in a frame or two
	const flurryBase = pose( g, { hips: H( 0, - 0.06, 0.14 ), hr: [ 14, 14, 0 ], sp: [ 0, 8, 0 ], ch: [ 0, 8, 0 ], hd: [ 0, 10, 0 ], fr: fr( 0.18 ), fl: fl( - 0.05, 0, { pitch: 36 } ) } );
	const pulse = ( x ) => ( x < 0.14 ? sm( x / 0.14 ) : x < 0.34 ? 1 : x < 0.72 ? 1 - sm( ( x - 0.34 ) / 0.38 ) : 0 );
	add( 'flurry', {
		loop: true, dur: 0.26, fade: 0.06, look: 0.5, expr: 'shout', limb: 'handR',
		cyc: ( t, out ) => {

			out.set( flurryBase );
			const u = t / 0.26, pr = pulse( frac( u ) ), pl = pulse( frac( u + 0.5 ) ), n = Math.floor( u );
			const high = frac( n * 0.618 ) - 0.5, high2 = frac( ( n + 0.5 ) * 0.382 ) - 0.5;
			for ( let i = 0; i < 2; i ++ ) {

				const o = i ? C.HR : C.HL, p = i ? pr : pl, side = i ? - 1 : 1, h = i ? high : high2;
				const bx = out[ o ], by = out[ o + 1 ], bz = out[ o + 2 ];
				const tx = en ? - side * 0.45 : - side * 0.22, ty = en ? - 0.35 + h * 0.5 : 0.02 + h * 0.4, tz = 0.95;
				const sx = en ? side * 0.6 : bx, sy = en ? 0.45 : by, sz = en ? 0.1 : bz * 0.5;
				out[ o ] = sx + ( tx - sx ) * p; out[ o + 1 ] = sy + ( ty - sy ) * p; out[ o + 2 ] = sz + ( tz - sz ) * p;
				out[ o + 3 ] = side; out[ o + 4 ] = - 0.4;
				out[ o + 6 ] = out[ o + 6 ] * ( 1 - p ); out[ o + 7 ] += ( - 1 - out[ o + 7 ] ) * p; out[ o + 8 ] *= 1 - p;

			}
			const tw = pr - pl;
			out[ C.hr ] += tw * 16; out[ C.ch ] += tw * 18; out[ C.hips + 1 ] += sin( TAU * u * 2 ) * 0.012;

		}
	} );

	add( 'finisher', en ? attack( g, [ 0.38, 0.18, 0.55 ], { // double-handed obliteration
		limb: 'handR', over: 0.06, plant: true,
		anti: { hips: H( 0, - 0.2, - 0.14 ), hr: [ 6, 22, 0 ], sp: [ 0, 18, 0 ], ch: [ 0, 14, 0 ], R: { p: [ - 0.4, - 0.75, - 0.3 ], c: [ 0.8, 0.9 ] }, L: { p: [ 0.4, - 0.75, - 0.3 ], c: [ 0.8, 0.9 ] } },
		chamber: { hips: H( 0, 0.14, - 0.04 ), hr: [ 10, - 18, 0 ], sp: [ 0, - 18, 0 ], ch: [ 0, - 20, 0 ], hd: [ 0, - 4, 0 ], R: { p: [ 0.2, 0.92, - 0.3 ], e: [ - 1, 0, 0 ] }, L: { p: [ - 0.2, 0.92, - 0.3 ], e: [ 1, 0, 0 ] }, fr: fr( 0.1, 0.22 ), fl: fl( 0, 0, { pitch: 34 } ) },
		strike: {
			hips: [ 0, 0.62, 0.3 ], hr: [ 8, 34, 0 ], sp: [ 0, 22, 0 ], ch: [ 0, 16, 0 ], hd: [ 0, 18, 0 ],
			R: { p: [ 0.26, - 0.5, 0.84 ], e: [ - 1, 0.3, 0 ], palm: [ 1, - 0.3, 0 ] }, L: { p: [ - 0.26, - 0.5, 0.84 ], e: [ 1, 0.3, 0 ], palm: [ - 1, - 0.3, 0 ] },
			fr: fr( 0.3 ), fl: fl( - 0.08, 0, { pitch: 40 } )
		},
		follow: { hips: [ 0, 0.57, 0.32 ], ch: [ 0, 22, 0 ], R: { p: [ 0.26, - 0.72, 0.68 ] }, L: { p: [ - 0.26, - 0.72, 0.68 ] } }
	} ) : attack( g, [ 0.34, 0.18, 0.5 ], { // thunder lance: the whole body behind one straight fist
		limb: 'handL', over: 0.05,
		anti: { hips: [ 0.04, 0.68, - 0.2 ], hr: [ 58, 12, 0 ], sp: [ 10, 10, 0 ], ch: [ 16, 8, 0 ], hd: [ 0, 8, 0 ], L: { p: [ 0.35, - 0.4, - 0.5 ], e: [ 1, - 0.2, - 0.4 ], palm: [ 0, 1, 0 ] }, R: { p: [ 0.1, 0.02, 0.85 ], c: 0.2, palm: [ 0, - 1, 0 ] } },
		chamber: { hips: [ 0.04, 0.66, - 0.14 ], L: { p: [ 0.5, - 0.3, - 0.55 ] } },
		strike: {
			hips: [ - 0.02, 0.72, 0.44 ], hr: [ - 30, 24, 0 ], sp: [ - 16, 12, 0 ], ch: [ - 22, 10, 0 ], hd: [ - 2, 14, 0 ],
			L: { p: [ - 0.28, 0.02, 0.98 ], e: [ 1, 0.3, 0 ], palm: [ 0, - 1, 0 ] }, R: { p: [ - 0.4, - 0.4, - 0.75 ], e: [ - 1, 0.2, - 0.3 ], c: 1 },
			fr: { p: [ - 0.12, 0, 0.95 ], yaw: - 8, pitch: 0 }, fl: { p: [ 0.2, 0, - 0.36 ], yaw: 20, pitch: 55 }
		},
		back: { hips: H( 0, - 0.08, 0.14 ), fr: fr( 0.22, 0.04 ) }
	} ) );

	add( 'ultCharge', timed( en ? [
		K( 0, g ),
		K( 0.4, pose( coil, { hips: [ 0, 0.62, - 0.05 ], R: { p: [ 0.65, - 0.15, 0.4 ], c: [ 0.3, 0.9 ] }, L: { p: [ - 0.65, - 0.25, 0.4 ], c: [ 0.3, 0.9 ] } } ), 'io', 'angry' ),
		K( 0.72, pose( coil, { hips: [ 0, 0.6, - 0.05 ], sp: [ 0, 24, 0 ] } ), 'io' ),
		K( 0.84, pose( burst, { hips: [ 0, 0.84, 0 ], sp: [ 0, - 18, 0 ], ch: [ 0, - 24, 0 ], hd: [ 0, - 34, 0 ], R: { p: [ - 0.45, 0.22, - 0.8 ], e: [ - 0.3, - 1, - 0.3 ], palm: [ 0, 1, 0.3 ] }, L: { p: [ 0.45, 0.5, 0.64 ], e: [ 0.3, - 1, - 0.3 ], palm: [ 0, 1, 0.3 ] } } ), 'acc', 'shout' ),
		K( 2.2, pose( burst, { hips: [ 0, 0.86, 0 ], sp: [ 0, - 14, 0 ], ch: [ 0, - 18, 0 ], hd: [ 0, - 26, 0 ], R: { p: [ - 0.5, 0.16, - 0.82 ], palm: [ 0, 1, 0.3 ] }, L: { p: [ 0.48, 0.44, 0.68 ], palm: [ 0, 1, 0.3 ] } } ), 'lin' )
	] : [
		K( 0, g ),
		K( 0.32, pose( coil, { R: { p: [ 0.5, - 0.45, 0.4 ] } } ), 'io', 'closed' ),
		K( 0.62, pose( coil, { hips: H( 0, - 0.23, 0 ) } ), 'io' ),
		K( 0.74, pose( g, { hips: [ 0, 0.91, - 0.02 ], hr: [ 34, - 6, 0 ], sp: [ 0, - 6, 0 ], ch: [ 4, - 8, 0 ], hd: [ 0, 4, 0 ], R: { p: [ - 0.14, 1.02, 0.1 ], e: [ - 1, 0, 0.2 ], palm: [ 0, 0, 1 ], c: [ 0, 0.05 ] }, L: { p: [ 0.3, - 0.72, 0.05 ], e: [ 1, - 0.2, - 0.5 ], c: 1 }, fr: fr( - 0.08, 0, { pitch: 0 } ), fl: fl( 0, 0, { pitch: 8 } ) } ), 'acc', 'shout' ),
		K( 2.2, pose( g, { hips: [ 0, 0.9, - 0.02 ], hr: [ 34, - 5, 0 ], sp: [ 0, - 5, 0 ], ch: [ 4, - 6, 0 ], hd: [ 0, 6, 0 ], R: { p: [ - 0.12, 1.02, 0.14 ], e: [ - 1, 0, 0.2 ], palm: [ 0, 0, 1 ], c: [ 0, 0.05 ] }, L: { p: [ 0.3, - 0.72, 0.05 ], e: [ 1, - 0.2, - 0.5 ], c: 1 }, fr: fr( - 0.08, 0, { pitch: 0 } ), fl: fl( 0, 0, { pitch: 8 } ) } ), 'lin', 'angry' )
	], { fade: 0.14, look: 0.3 } ) );

	// ultSlam: hang at the top of the leap, then come down like a meteor into a three-point crouch
	{

		const hang = pose( air, {
			hips: [ 0, 1.0, - 0.06 ], hr: [ en ? 10 : 58, - 22, 0 ], sp: [ 0, - 16, 0 ], ch: [ 0, - 18, 0 ], hd: [ 0, 16, 0 ],
			R: en ? { p: [ 0.18, 0.9, - 0.34 ], e: [ - 1, 0, 0 ], c: [ 0.3, 0.8 ] } : { p: [ - 0.5, 0.35, - 0.55 ], e: [ - 1, - 0.4, 0 ], c: 1 },
			L: en ? { p: [ - 0.18, 0.9, - 0.34 ], e: [ 1, 0, 0 ], c: [ 0.3, 0.8 ] } : { p: [ - 0.1, - 0.05, 0.9 ], e: [ 1, - 0.5, 0 ], c: 0.2 },
			fr: { k: [ - 0.12, - 0.45, 0.4 ], pitch: 30 }, fl: { k: [ 0.14, - 0.4, - 0.6 ], pitch: 55 }
		} );
		const impact = pose( g, {
			hips: [ 0, 0.5, 0.12 ], hr: [ en ? 10 : 34, 36, 0 ], sp: [ 0, 22, 0 ], ch: [ 6, 12, 0 ], hd: [ 0, 8, 0 ],
			R: { p: [ en ? 0.3 : 0.1, - 0.85, 0.5 ], e: [ - 1, 0.3, 0 ], palm: en ? [ 0.3, - 1, 0 ] : [ 1, 0, 0 ], flex: en ? - 40 : 0 },
			L: en ? { p: [ - 0.3, - 0.85, 0.5 ], e: [ 1, 0.3, 0 ], palm: [ - 0.3, - 1, 0 ], flex: - 40 } : { p: [ 0.6, - 0.1, - 0.7 ], e: [ 1, 0, - 0.3 ], c: 0.2 },
			fr: { p: [ - 0.3, 0, 0.5 ], yaw: - 20, pitch: 0 }, fl: { p: [ 0.28, 0, - 0.55 ], yaw: 30, pitch: 62 }
		} );
		add( 'ultSlam', {
			phases: { s: 0.42, a: 0.3, r: 0.6 }, limb: en ? 'body' : 'handR', fade: 0.09, look: 0.2, plant: true,
			keys: [
				K( 's0', pose( tuck, { hr: [ 20, 4, 0 ] } ) ), K( 's0.5', hang, 'out', 'angry' ), K( 'h-0.06', pose( hang, { hr: [ en ? 10 : 62, - 26, 0 ], ch: [ 0, - 22, 0 ] } ), 'io', 'shout' ),
				K( 'h0', impact, 'acc', 'shout' ), K( 'h0.05', mix( hang, impact, 1.05 ), 'out' ), K( 'h0.16', impact, 'io' ),
				K( 'A1', mix( impact, g, 0.04 ), 'lin', 'angry' ), K( 'r0.55', mix( impact, g, 0.55 ), 'io' ), K( 'r1', g, 'io', 'neutral' )
			]
		} );

	}

	// ---- character moments ----
	if ( en ) {

		const folded = pose( g, {
			hips: [ 0, 0.91, - 0.02 ], hr: [ 20, - 2, 0 ], sp: [ 0, - 4, 0 ], ch: [ 0, - 8, 0 ], hd: [ 0, - 8, 0 ],
			R: { p: [ 0.62, - 0.42, 0.34 ], e: [ - 1, - 0.5, 0 ], palm: [ 0, 0, - 1 ], flex: 0, c: [ 0.3, 0.4 ] }, L: { p: [ - 0.62, - 0.52, 0.3 ], e: [ 1, - 0.6, 0 ], palm: [ 0, 0, - 1 ], flex: 0, c: [ 0.3, 0.4 ] },
			fr: { p: [ - 0.3, 0, 0.25 ], yaw: - 24 }, fl: { p: [ 0.33, 0, - 0.05 ], yaw: 38, pitch: 0 }
		} );
		const roar = pose( chargeP, { hips: [ 0, 0.73, 0 ], sp: [ 0, - 12, 0 ], ch: [ 0, - 18, 0 ], hd: [ 0, - 30, 0 ], R: { p: [ - 0.5, - 0.05, - 0.72 ] }, L: { p: [ 0.45, 0.3, 0.8 ] } } );
		add( 'intro', timed( [
			K( 0, folded, 'io', 'closed' ), K( 0.7, pose( folded, { hd: [ 0, - 14, 0 ] } ), 'io', 'smirk' ),
			K( 1.15, pose( coil, { hips: [ 0, 0.68, 0 ] } ), 'io', 'angry' ),
			K( 1.3, mix( coil, roar, 1.08 ), 'acc', 'shout' ), K( 1.45, roar, 'io' ), K( 1.95, pose( roar, { ch: [ 0, - 12, 0 ] } ), 'lin' ),
			K( 2.45, g, 'io', 'angry' )
		], { fade: 0.14, then: 'idle' } ) );
		const point = pose( g, { hips: H( 0, 0.08, 0 ), hr: [ 30, - 2, 0 ], sp: [ 0, - 4, 0 ], ch: [ 6, - 4, 0 ], hd: [ 0, - 6, 8 ], R: { p: [ 0.14, 0.08, 0.96 ], e: [ - 1, - 0.6, 0 ], palm: [ 0, 1, 0 ], flex: - 10, c: [ 0.2, 0.3 ] }, L: { p: [ 0.34, - 0.78, - 0.02 ], e: [ 1, 0, - 0.5 ], c: 0.6 } } );
		add( 'taunt', timed( [
			K( 0, g ), K( 0.3, point, 'snap', 'smirk' ), K( 0.55, pose( point, { R: { c: [ 0.8, 0.9 ] } } ), 'io' ), K( 0.72, point, 'io' ), K( 0.9, pose( point, { R: { c: [ 0.8, 0.9 ] } } ), 'io' ), K( 1.1, point, 'io' ), K( 1.55, g, 'io', 'angry' )
		], { then: 'idle' } ) );
		add( 'win', timed( [
			K( 0, g ), K( 0.35, pose( coil, {} ), 'io', 'smirk' ),
			K( 0.85, pose( folded, { hd: [ 0, - 20, 6 ] } ), 'io', 'smirk' ), K( 1.15, pose( folded, { ch: [ 0, - 13, 0 ], hd: [ 0, - 24, 6 ] } ), 'io', 'shout' ),
			K( 1.35, pose( folded, { ch: [ 0, - 6, 0 ], hd: [ 0, - 16, 6 ] } ), 'io' ), K( 1.55, pose( folded, { ch: [ 0, - 13, 0 ], hd: [ 0, - 22, 6 ] } ), 'io' ),
			K( 2.1, pose( folded, { hd: [ 6, - 10, 6 ] } ), 'io', 'smirk' )
		], { fade: 0.18, look: 0.2 } ) );

	} else {

		const relaxed = pose( g, {
			hips: [ 0, 0.945, - 0.02 ], hr: [ 34, 0, 0 ], sp: [ 0, 2, 0 ], ch: [ 0, 4, 0 ], hd: [ - 6, 22, 0 ],
			R: { p: [ - 0.16, - 0.96, 0.08 ], e: [ - 0.5, 0, - 1 ], palm: [ 1, 0, 0 ], c: 0.4 }, L: { p: [ 0.16, - 0.96, 0 ], e: [ 0.5, 0, - 1 ], palm: [ - 1, 0, 0 ], c: 0.4 },
			fr: { p: [ - 0.16, 0, 0.2 ], yaw: - 14, pitch: 0 }, fl: { p: [ 0.18, 0, - 0.04 ], yaw: 40, pitch: 0 }
		} );
		const knuckles = pose( relaxed, { hd: [ 8, 2, - 12 ], R: { p: [ 0.4, - 0.38, 0.45 ], e: [ - 1, - 0.4, 0 ], palm: [ 1, 0, 0 ], c: 1 }, L: { p: [ - 0.45, - 0.34, 0.45 ], e: [ 1, - 0.4, 0 ], palm: [ - 1, 0, 0 ], c: [ 0.3, 0.5 ] } } );
		const snapJab = pose( g, { hips: H( 0, - 0.04, 0.1 ), hr: [ 48, 8, 0 ], ch: [ 10, 4, 0 ], R: { p: [ 0.15, 0.08, 1.0 ], palm: [ 0, - 1, 0 ] }, fr: fr( 0.1 ) } );
		add( 'intro', timed( [
			K( 0, relaxed, 'io', 'closed' ), K( 0.5, pose( relaxed, { hd: [ 0, 4, 0 ] } ), 'io', 'smirk' ),
			K( 0.85, knuckles, 'io' ), K( 1.05, pose( knuckles, { hd: [ - 8, 2, 12 ] } ), 'io' ),
			K( 1.3, pose( g, { hips: H( 0, - 0.14, 0 ), R: { p: [ 0, - 0.2, 0.3 ] } } ), 'io', 'angry' ),
			K( 1.42, snapJab, 'acc', 'shout' ), K( 1.62, snapJab, 'lin' ),
			K( 2.1, g, 'io', 'neutral' )
		], { fade: 0.14, then: 'idle' } ) );
		const beckon = pose( g, { hips: H( 0, 0.04, - 0.04 ), hr: [ 36, - 4, 0 ], sp: [ 0, - 4, 0 ], hd: [ 0, - 2, 10 ], R: { p: [ 0.12, - 0.2, 0.92 ], e: [ - 0.4, - 1, 0 ], palm: [ 0, 1, 0 ], flex: - 8, c: [ 0.05, 0.1 ] }, L: { p: [ 0.3, - 0.8, - 0.05 ], e: [ 1, 0, - 0.6 ], c: 0.9 } } );
		add( 'taunt', timed( [
			K( 0, g ), K( 0.24, beckon, 'snap', 'smirk' ), K( 0.42, pose( beckon, { R: { c: [ 0.9, 1 ], flex: 24 } } ), 'io' ), K( 0.56, beckon, 'io' ), K( 0.72, pose( beckon, { R: { c: [ 0.9, 1 ], flex: 24 } } ), 'io' ), K( 0.88, beckon, 'io' ), K( 1.35, g, 'io', 'neutral' )
		], { then: 'idle' } ) );
		const victory = pose( g, {
			hips: [ 0.02, 0.94, - 0.02 ], hr: [ 52, - 4, - 3 ], sp: [ 6, - 4, 0 ], ch: [ 6, - 8, 3 ], hd: [ 22, - 4, - 6 ],
			R: { p: [ - 0.22, 0.95, 0.24 ], e: [ - 1, - 0.1, 0.4 ], palm: [ 0, 0, - 1 ], c: 1 }, L: { p: [ 0.2, - 0.72, - 0.08 ], e: [ 1, 0, - 0.4 ], palm: [ - 1, 0, 0 ], flex: 20, c: 0.8 },
			fr: { p: [ - 0.1, 0, 0.24 ], yaw: 0, pitch: 0 }, fl: { p: [ 0.2, 0, - 0.14 ], yaw: 62, pitch: 4 }
		} );
		add( 'win', timed( [
			K( 0, g ), K( 0.3, pose( coil, { R: { p: [ 0.2, - 0.5, 0.3 ] } } ), 'io', 'angry' ),
			K( 0.46, mix( coil, victory, 1.07 ), 'acc', 'shout' ), K( 0.62, victory, 'io' ),
			K( 1.3, pose( victory, { ch: [ 6, - 11, 3 ] } ), 'io', 'smirk' ), K( 2, victory, 'io', 'smirk' )
		], { fade: 0.15, look: 0.2 } ) );

	}

	const kneel = pose( g, {
		hips: [ 0.02, 0.5, - 0.08 ], hr: [ hr0, 14, - 4 ], sp: [ 0, 16, 0 ], ch: [ 0, 14, 0 ], hd: [ 0, 34, 6 ],
		R: { p: [ - 0.1, - 0.82, 0.45 ], e: [ - 1, - 0.2, - 0.5 ], palm: [ 0, - 1, 0 ], flex: - 30, c: 0.3 }, L: { p: [ 0.3, - 0.94, 0.05 ], e: [ 1, 0, - 0.5 ], palm: [ - 1, 0, 0 ], c: 0.3 },
		fr: fr( - 0.04 ), fl: fl( - 0.2, 0, { pitch: 68 } )
	} );
	add( 'lose', timed( [
		K( 0, g ), K( 0.35, pose( gut, { hips: H( 0, - 0.14, - 0.12 ) } ), 'out', 'hurt' ), K( 0.9, kneel, 'in', 'hurt' ),
		K( 1.05, pose( kneel, { hips: [ 0.02, 0.47, - 0.08 ], hd: [ 0, 42, 8 ] } ), 'out' ), K( 1.8, pose( kneel, { sp: [ 0, 20, 0 ], hd: [ 0, 46, 8 ] } ), 'io', 'closed' )
	], { fade: 0.1, look: 0 } ) );

	clips._base = g;
	return clips;

}
