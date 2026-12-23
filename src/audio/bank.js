// The sound bank: every one-shot and loop as a layered recipe. A recipe gets (r = seeded random, sr, variation)
// and returns one channel or [left, right]. `rms` is the target loudest-50 ms level in dBFS before the mix buses:
// that column is the loudness balance of the whole game in one place.
import { rng, buf, add, noise, perc, shape, sweep, osc, filter, sat, metal, grains, reverb, reversed, loopify, periodic, finish } from './dsp.js';

const SR = 48000, LOW_SR = 24000;
const bell = ( peak, sharp = 1 ) => ( t, x ) => Math.pow( x < peak ? x / peak : ( 1 - x ) / ( 1 - peak ), sharp );
const stereo = ( fn ) => [ fn( 0 ), fn( 1 ) ];

// ---- building blocks -------------------------------------------------------------------------

/** Pitched-down body blow: the weight of an impact. */
function thump( sr, len, f0, f1, glide, tau, drive = 1.6 ) {

	return sat( perc( sweep( sr, len, f0, f1, glide ), 0.0015, tau ), drive );

}

/** Upper harmonics of a low layer, so that its weight is still there on speakers that cannot play 60 Hz. */
function grit( b, hz = 190 ) {

	const c = b.slice(); c.sr = b.sr;
	return filter( filter( sat( c, 7 ), 'hp', hz ), 'lp', 1400 );

}

/** Short filtered noise burst: slaps, cracks, clicks. */
function burst( r, sr, len, mode, freq, q, tau, attack = 0.0006 ) {

	return perc( filter( noise( sr, len, r ), mode, freq, q ), attack, tau );

}

/** Broken-up mid noise, the "bone and cloth" crunch: noise with a random stepped amplitude, then distorted. */
function crunch( r, sr, len, freq, tau, step = 0.0035 ) {

	const b = noise( sr, len, r ), s = Math.round( step * sr );
	let a = 1;
	for ( let i = 0; i < b.length; i ++ ) { if ( i % s === 0 ) a = r() < 0.55 ? r.range( 0.6, 1.4 ) : r() * 0.25; b[ i ] *= a; }
	return sat( perc( filter( b, 'bp', freq, 0.8 ), 0.0008, tau ), 2.5 );

}

function whoosh( r, sr, len, lo, hi, peak = 0.4, q = 1.6 ) {

	const b = noise( sr, len, r ), at = len * peak;
	filter( b, 'bp', ( t ) => lo + ( hi - lo ) * Math.pow( Math.max( 0, t < at ? t / at : 1 - ( t - at ) / ( len - at ) * 0.8 ), 1.5 ), q );
	return shape( b, bell( peak, 1.8 ) );

}

function clothSnap( r, sr ) {

	const b = buf( sr, 0.09 );
	add( b, burst( r, sr, 0.03, 'bp', r.range( 2200, 3200 ), 1.2, 0.006 ), 1, 0 );
	add( b, burst( r, sr, 0.05, 'bp', r.range( 1300, 1900 ), 1.4, 0.012 ), 0.7, r.range( 0.016, 0.028 ) );
	return b;

}

/** Loose stones falling: resonant ticks that thin out and get quieter. */
const rubble = ( r, sr, len, count, from, to, f = [ 350, 2600 ] ) => grains( sr, len, r, { count, from, to, f, dur: [ 0.008, 0.035 ], q: 6, curve: 1.7, fall: 2.2 } );

/** Electric arcs: very short bright bursts in clumps. */
function arcs( r, sr, len, count, to = len ) {

	const b = grains( sr, len, r, { count, to, f: [ 1800, 9000 ], dur: [ 0.002, 0.018 ], q: 2.5, fall: 0.6 } );
	add( b, grains( sr, len, r, { count: count >> 2, to, f: [ 250, 900 ], dur: [ 0.012, 0.04 ], q: 7, fall: 0.6 } ), 0.8 );
	return sat( b, 2 );

}

/** Fire: low turbulent roar with pops on top. */
function flames( r, sr, len, roar = 700, pops = 30 ) {

	const b = noise( sr, len, r ), flick = filter( noise( sr, len, r ), 'lp', 14 );
	filter( b, 'lp', roar, 0.8 );
	for ( let i = 0; i < b.length; i ++ ) b[ i ] *= Math.max( 0.15, 1 + flick[ i ] * 14 );
	add( b, grains( sr, len, r, { count: Math.round( pops * len ), f: [ 900, 4500 ], dur: [ 0.002, 0.012 ], q: 3, fall: 0 } ), 0.9 );
	return b;

}

/** Big cymbal / crash: bright noise plus a dense cluster of inharmonic partials. */
function cymbal( r, sr, len, tau ) {

	const parts = [];
	for ( let i = 0; i < 9; i ++ ) parts.push( [ r.range( 2600, 11000 ), r.range( 0.04, 0.1 ), tau * r.range( 0.4, 1 ) ] );
	const b = metal( sr, len, parts, r );
	add( b, burst( r, sr, len, 'hp', 4500, 0.7, tau, 0.002 ), 0.7 );
	return b;

}

function gong( r, sr, len, f0, tau ) {

	const parts = [ 1, 1.48, 2.02, 2.55, 3.21, 4.17, 5.43 ].map( ( m, i ) => [ f0 * m * r.range( 0.99, 1.01 ), 1 / ( 1 + i * 0.6 ), tau / ( 1 + i * 0.35 ) ] );
	const b = perc( metal( sr, len, parts, r ), 0.004, len );
	add( b, burst( r, sr, 0.25, 'bp', f0 * 6, 0.7, 0.05 ), 0.5 );
	return b;

}

function taikoHit( r, sr, len, f, tau ) {

	const b = buf( sr, len );
	add( b, thump( sr, len, f * 2.1, f, 0.022, tau, 1.8 ), 1 );
	add( b, perc( sweep( sr, len, f * 3.4, f * 1.62, 0.03 ), 0.001, tau * 0.45 ), 0.3 );
	add( b, burst( r, sr, 0.09, 'bp', f * 11, 0.9, 0.012 ), 0.7 );
	add( b, burst( r, sr, len, 'lp', f * 5, 0.7, tau * 0.6 ), 0.25 );
	return b;

}

/** Karplus-Strong pluck, hard-picked like a shamisen. */
function pluck( r, sr, len, f, tau, bright = 0.55 ) {

	const b = buf( sr, len ), N = sr / f, n = Math.floor( N ), frac = N - n, line = new Float32Array( n + 2 );
	for ( let i = 0; i < line.length; i ++ ) line[ i ] = r() * 2 - 1;
	const g = Math.pow( 0.001, 1 / ( f * tau * 3 ) );
	let p = 0, prev = 0;
	for ( let i = 0; i < b.length; i ++ ) {

		const q = ( p + 1 ) % n, y = line[ p ] * ( 1 - frac ) + line[ q ] * frac;
		b[ i ] = y;
		line[ p ] = ( y * bright + prev * ( 1 - bright ) ) * g;
		prev = y;
		p = q;

	}

	add( b, burst( r, sr, 0.02, 'hp', 2500, 0.7, 0.004 ), 0.5 );
	return sat( b, 1.6 );

}

/** A short lick of the attacker's element over a blow: electric snap or fire cough. */
function zap( r, sr, f ) {

	if ( f === 0 ) return perc( arcs( r, sr, 0.3, 30 ), 0.001, 0.08 );
	return add( perc( flames( r, sr, 0.4, 1600, 40 ), 0.004, 0.11 ), whoosh( r, sr, 0.25, 250, 1300, 0.2 ), 0.6 );

}

// ---- impacts ---------------------------------------------------------------------------------

function hitLight( r, sr ) {

	const b = buf( sr, 0.2 );
	add( b, burst( r, sr, 0.09, 'bp', r.range( 1700, 2600 ), 0.9, 0.016 ), 1.7 );
	add( b, burst( r, sr, 0.02, 'hp', 4200, 0.7, 0.003, 0.0002 ), 0.95 );
	add( b, thump( sr, 0.16, r.range( 210, 250 ), r.range( 95, 115 ), 0.014, 0.032 ), 0.65 );
	return b;

}

function hitMedium( r, sr ) {

	const b = buf( sr, 0.36 );
	add( b, burst( r, sr, 0.14, 'bp', r.range( 1200, 1800 ), 0.8, 0.027 ), 1.9 );
	add( b, burst( r, sr, 0.02, 'hp', 3500, 0.7, 0.003, 0.0002 ), 1.0 );
	const body = thump( sr, 0.34, r.range( 180, 210 ), r.range( 68, 80 ), 0.022, 0.07, 2.2 );
	add( b, body, 0.9 );
	add( b, grit( body ), 0.3 );
	add( b, crunch( r, sr, 0.16, r.range( 800, 1200 ), 0.035 ), 1.2, 0.004 );
	add( b, burst( r, sr, 0.3, 'lp', 700, 0.7, 0.07, 0.01 ), 0.3, 0.015 );
	return b;

}

function hitHeavy( r, sr ) {

	const b = buf( sr, 0.95 );
	const body = thump( sr, 0.9, r.range( 90, 96 ), r.range( 56, 62 ), 0.09, 0.2, 3 );
	add( b, body, 1.0 );
	add( b, grit( body ), 0.45 );
	add( b, thump( sr, 0.2, 330, 90, 0.018, 0.04, 2 ), 0.7 );
	add( b, crunch( r, sr, 0.22, r.range( 1500, 2200 ), 0.042, 0.0025 ), 1.8 );
	add( b, burst( r, sr, 0.05, 'hp', 2800, 0.7, 0.008, 0.0002 ), 1.25 );
	add( b, crunch( r, sr, 0.3, r.range( 450, 650 ), 0.07, 0.007 ), 1.5, 0.008 );
	add( b, burst( r, sr, 0.8, 'lp', ( t ) => 180 + 900 * Math.exp( - t / 0.12 ), 0.8, 0.22, 0.02 ), 0.7, 0.02 );
	add( b, rubble( r, sr, 0.8, 14, 0.05, 0.5 ), 0.22 );
	add( b, reverb( b, { decay: 0.8, damp: 0.6 } ), 0.28 );
	return b;

}

function hitSuper( r, sr ) {

	const core = hitHeavy( r, sr ), extra = rubble( r, sr, 2.6, 60, 0.08, 1.7 );
	return stereo( ( side ) => {

		const b = buf( sr, 2.6 );
		add( b, core, 0.9 );
		const sub = thump( sr, 2.0, 120, 31, 0.3, 0.55, 2 );
		add( b, sub, 0.85 );
		add( b, grit( sub, 140 ), 0.22 );
		add( b, crunch( r, sr, 0.3, 2600, 0.06, 0.002 ), 1.3 );
		add( b, burst( r, sr, 1.6, 'lp', ( t ) => 160 + 4200 * Math.exp( - t / 0.2 ), 0.7, 0.4, 0.006 ), 0.9 );
		add( b, extra, side ? 0.28 : 0.2, side * 0.011 );
		add( b, reverb( b, { decay: 2.4, damp: 0.5, spread: side * 2.3, predelay: 0.04 } ), 0.6 );
		return b;

	} );

}

/** Extra metallic crack layered on a counter hit. */
function counterCrack( r, sr ) {

	const b = metal( sr, 0.4, [ [ 2150, 0.5, 0.06 ], [ 3340, 0.45, 0.09 ], [ 4870, 0.35, 0.05 ], [ 6900, 0.25, 0.04 ], [ 1390, 0.3, 0.08 ] ].map( ( [ f, g, d ] ) => [ f * r.range( 0.96, 1.05 ), g, d ] ), r );
	add( b, burst( r, sr, 0.04, 'hp', 3800, 0.7, 0.007, 0.0002 ), 1 );
	return b;

}

function block( r, sr, v, heavy ) {

	const len = heavy ? 0.75 : 0.45, k = ( heavy ? 0.72 : 1 ) * r.range( 0.95, 1.05 );
	const b = metal( sr, len, [ [ 640, 0.5, 0.09 ], [ 1180, 0.55, 0.13 ], [ 1855, 0.45, 0.11 ], [ 2720, 0.4, 0.075 ], [ 3960, 0.3, 0.05 ], [ 5480, 0.2, 0.035 ] ].map( ( [ f, g, d ] ) => [ f * k * r.range( 0.985, 1.015 ), g, d * ( heavy ? 1.6 : 1 ) ] ), r );
	add( b, burst( r, sr, 0.04, 'hp', 2600, 0.7, 0.007, 0.0002 ), 1.3 );
	add( b, thump( sr, 0.2, 240, heavy ? 70 : 120, 0.02, heavy ? 0.07 : 0.035, 2 ), heavy ? 1.0 : 0.6 );
	// energy fizz: the barrier crackling after the strike
	const fizz = burst( r, sr, len, 'hp', 6000, 0.7, heavy ? 0.16 : 0.1, 0.004 ), am = filter( noise( sr, len, r ), 'lp', 70 );
	for ( let i = 0; i < fizz.length; i ++ ) fizz[ i ] *= Math.max( 0, am[ i ] * 9 );
	add( b, fizz, 0.55, 0.012 );
	add( b, reverb( b, { decay: 0.7, damp: 0.25 } ), 0.18 );
	return b;

}

function clash( r, sr ) {

	const ring = [ [ 870, 0.5, 0.5 ], [ 1325, 0.45, 0.62 ], [ 2094, 0.4, 0.45 ], [ 2985, 0.35, 0.36 ], [ 4110, 0.25, 0.26 ], [ 5630, 0.18, 0.16 ] ];
	return stereo( ( side ) => {

		const b = metal( sr, 1.8, ring.map( ( [ f, g, d ] ) => [ f * ( side ? 1.004 : 1 ) * r.range( 0.99, 1.01 ), g, d ] ), r );
		for ( let i = 0; i < b.length; i ++ ) b[ i ] *= 2.4;
		add( b, burst( r, sr, 0.07, 'hp', 2200, 0.7, 0.012, 0.0002 ), 2.6 );
		add( b, thump( sr, 1.1, 130, 42, 0.07, 0.3, 2.6 ), 0.9 );
		add( b, burst( r, sr, 0.8, 'lp', ( t ) => 200 + 3000 * Math.exp( - t / 0.09 ), 0.7, 0.18, 0.003 ), 0.9 );
		add( b, reverb( b, { decay: 1.7, damp: 0.3, spread: side * 2.1 } ), 0.45 );
		return b;

	} );

}

// ---- movement --------------------------------------------------------------------------------

function swing( r, sr, size ) {

	if ( size === 0 ) return add( whoosh( r, sr, 0.15, 700, r.range( 3000, 3900 ), 0.38 ), clothSnap( r, sr ), 0.3, 0.035 );
	if ( size === 1 ) {

		const b = whoosh( r, sr, 0.23, 420, r.range( 2100, 2700 ), 0.4 );
		add( b, clothSnap( r, sr ), 0.45, 0.06 );
		return add( b, whoosh( r, sr, 0.2, 150, 600, 0.45 ), 0.6 );

	}

	const b = whoosh( r, sr, 0.36, 240, r.range( 1400, 1900 ), 0.42 );
	add( b, whoosh( r, sr, 0.36, 70, 330, 0.45, 2 ), 1.1 );
	add( b, clothSnap( r, sr ), 0.5, 0.11 );
	return b;

}

function dash( r, sr ) {

	const b = buf( sr, 0.38 );
	add( b, perc( filter( noise( sr, 0.36, r ), 'lp', ( t ) => 350 + 5200 * Math.exp( - t / 0.07 ), 0.9 ), 0.006, 0.085 ), 1 );
	add( b, thump( sr, 0.16, 170, 65, 0.025, 0.045, 1.8 ), 0.7 );
	add( b, clothSnap( r, sr ), 0.35, 0.012 );
	add( b, grains( sr, 0.3, r, { count: 16, to: 0.16, f: [ 900, 4000 ], q: 2 } ), 0.35 );
	return b;

}

function airdash( r, sr ) {

	const b = whoosh( r, sr, 0.32, 600, r.range( 3600, 4600 ), 0.18, 2.2 );
	add( b, shape( osc( sr, 0.22, ( t ) => 900 + 1500 * Math.exp( - t / 0.06 ) ), bell( 0.1, 2.5 ) ), 0.12 );
	add( b, burst( r, sr, 0.1, 'lp', 1500, 0.8, 0.02 ), 0.6 );
	return b;

}

/** Reverse suck into a point, then a zip out of it. */
function teleport( r, sr ) {

	const b = buf( sr, 0.5 ), suck = shape( filter( noise( sr, 0.14, r ), 'bp', ( t ) => 250 * Math.pow( 18, t / 0.14 ), 2.5 ), ( t, x ) => x * x * x );
	add( b, suck, 1.4 );
	add( b, shape( osc( sr, 0.14, ( t ) => 140 + 900 * Math.pow( t / 0.14, 2 ) ), ( t, x ) => x * x ), 0.3 );
	add( b, shape( osc( sr, 0.1, ( t ) => 500 * Math.pow( 9, t / 0.1 ), 'saw' ), bell( 0.05, 1.5 ) ), 0.28, 0.145 );
	add( b, burst( r, sr, 0.04, 'hp', 3000, 0.7, 0.008, 0.0002 ), 0.8, 0.145 );
	add( b, whoosh( r, sr, 0.22, 800, 5000, 0.15, 2 ), 0.9, 0.155 );
	add( b, reverb( b, { decay: 0.6, damp: 0.3 } ), 0.2 );
	return b;

}

function jump( r, sr ) {

	const b = whoosh( r, sr, 0.24, 300, r.range( 1500, 2000 ), 0.45 );
	add( b, clothSnap( r, sr ), 0.5, 0.01 );
	add( b, thump( sr, 0.1, 150, 75, 0.02, 0.028 ), 0.8 );
	add( b, grains( sr, 0.2, r, { count: 14, to: 0.12, f: [ 800, 3500 ], q: 2 } ), 0.4 );
	return b;

}

function land( r, sr, v, hard ) {

	const len = hard ? 0.55 : 0.28, b = buf( sr, len );
	add( b, thump( sr, len, hard ? 130 : 160, hard ? 46 : 75, 0.035, hard ? 0.11 : 0.045, 2 ), 1 );
	add( b, burst( r, sr, len, 'lp', hard ? 1500 : 2200, 0.7, hard ? 0.07 : 0.035, 0.002 ), 0.55 );
	add( b, grains( sr, len, r, { count: hard ? 55 : 22, to: len * 0.6, f: [ 600, 4200 ], q: 2.5, curve: 1.5 } ), hard ? 0.55 : 0.4 );
	if ( hard ) add( b, rubble( r, sr, len, 12, 0.07, 0.42 ), 0.3 );
	return b;

}

function footstep( r, sr ) {

	const b = buf( sr, 0.13 );
	add( b, thump( sr, 0.07, r.range( 120, 160 ), 70, 0.012, 0.017 ), 0.6 );
	add( b, grains( sr, 0.13, r, { count: 24, to: 0.075, f: [ 900, 5200 ], dur: [ 0.002, 0.01 ], q: 2, curve: 1.3 } ), 0.9 );
	add( b, burst( r, sr, 0.06, 'lp', 1100, 0.8, 0.012 ), 0.4 );
	return b;

}

function slide( r, sr ) {

	const b = shape( filter( noise( sr, 0.5, r ), 'bp', ( t ) => 2200 - 2600 * t, 0.9 ), bell( 0.12, 1.3 ) );
	add( b, grains( sr, 0.5, r, { count: 50, to: 0.4, f: [ 700, 3500 ], q: 3 } ), 0.7 );
	return b;

}

// ---- ground ----------------------------------------------------------------------------------

function groundSlam( r, sr, v, { f0, f1, tau, len, debris } ) {

	const b = buf( sr, len );
	const body = thump( sr, len, f0, f1, 0.06, tau, 2.6 );
	add( b, body, 1.0 );
	add( b, grit( body ), 0.3 );
	add( b, crunch( r, sr, 0.2, r.range( 900, 1400 ), 0.045, 0.005 ), 1.8 );
	add( b, burst( r, sr, len, 'lp', ( t ) => 200 + 2200 * Math.exp( - t / 0.08 ), 0.7, tau * 0.8, 0.002 ), 1.1 );
	add( b, rubble( r, sr, len, debris, 0.06, len * 0.8 ), 1.2 );
	add( b, reverb( b, { decay: len * 0.9, damp: 0.55 } ), 0.3 );
	return b;

}

function wallBounce( r, sr ) {

	const rocks = rubble( r, sr, 1.5, 55, 0.08, 1.2, [ 300, 3200 ] );
	return stereo( ( side ) => {

		const b = groundSlam( r, sr, 0, { f0: 110, f1: 48, tau: 0.18, len: 1.5, debris: 10 } );
		add( b, burst( r, sr, 0.06, 'hp', 2000, 0.7, 0.012 ), 0.8 );
		add( b, rocks, side ? 0.62 : 0.45, side * 0.017 );
		return b;

	} );

}

// ---- energy (f = 0 electric, 1 fire) ---------------------------------------------------------

function chargeLoop( r, sr, f ) {

	const L = 2.4, X = 0.25, total = L + X;
	let body;
	if ( f === 0 ) {

		body = arcs( r, sr, total, 190 );
		add( body, filter( noise( sr, total, r ), 'hp', 5000 ), 0.08 );

	} else {

		body = flames( r, sr, total, 750, 34 );
		add( body, filter( noise( sr, total, r ), 'bp', 1600, 0.6 ), 0.12 );

	}

	const b = loopify( body, X );
	const tone = ( hz, wave, g, trem ) => {

		const o = osc( sr, L, periodic( hz, L ), wave ), w = periodic( trem, L ) * Math.PI * 2;
		add( b, shape( o, ( t ) => 0.7 + 0.3 * Math.sin( w * t ) ), g );

	};
	if ( f === 0 ) { tone( 100, 'saw', 0.12, 13 ); tone( 151, 'saw', 0.08, 7 ); tone( 602, 'sine', 0.08, 9 ); tone( 903, 'sine', 0.05, 11 ); }
	else { tone( 55, 'saw', 0.3, 5 ); tone( 82.5, 'tri', 0.3, 3 ); tone( 41, 'sine', 0.35, 2 ); }

	return b;

}

function powerup( r, sr, f ) {

	return stereo( ( side ) => {

		const b = buf( sr, 1.6 );
		add( b, thump( sr, 1.2, 150, 40, 0.08, 0.3, 2.4 ), 0.75 );
		add( b, perc( filter( noise( sr, 1.4, r ), 'bp', ( t ) => 500 + 5000 * ( 1 - Math.exp( - t / 0.14 ) ), 1.2 ), 0.004, 0.26 ), 1.7 );
		add( b, f ? perc( flames( r, sr, 1.3, 1500, 45 ), 0.01, 0.4 ) : perc( arcs( r, sr, 1.1, 90 ), 0.001, 0.35 ), f ? 0.75 : 0.9 );
		const parts = ( f ? [ 220, 330, 440 ] : [ 587, 880, 1175 ] ).map( ( hz ) => [ hz * ( side ? 1.006 : 0.995 ), 0.16, 0.45 ] );
		add( b, metal( sr, 1.6, parts, r ), 1 );
		add( b, reverb( b, { decay: 1.3, damp: 0.35, spread: side * 2 } ), 0.3 );
		return b;

	} );

}

function shot( r, sr, f ) {

	const b = buf( sr, 0.6 );
	add( b, thump( sr, 0.3, f ? 150 : 260, f ? 50 : 80, 0.04, 0.08, 2.4 ), 1 );
	if ( f ) {

		add( b, perc( flames( r, sr, 0.55, 2000, 40 ), 0.008, 0.15 ), 0.9 );
		add( b, whoosh( r, sr, 0.35, 250, 1700, 0.25 ), 0.9 );

	} else {

		add( b, perc( arcs( r, sr, 0.45, 40 ), 0.001, 0.12 ), 0.9 );
		add( b, perc( osc( sr, 0.3, ( t ) => 350 + 2200 * Math.exp( - t / 0.05 ), 'square' ), 0.001, 0.06 ), 0.18 );
		add( b, whoosh( r, sr, 0.35, 700, 4200, 0.2 ), 0.7 );

	}

	return b;

}

function humLoop( r, sr, f ) {

	const L = 1.2, X = 0.2;
	const b = loopify( f ? flames( r, sr, L + X, 1100, 22 ) : arcs( r, sr, L + X, 40 ), X );
	for ( let i = 0; i < b.length; i ++ ) b[ i ] *= f ? 0.5 : 0.35;
	const am = periodic( f ? 17 : 31, L ) * Math.PI * 2;
	for ( const [ hz, g, wave ] of f ? [ [ 90, 0.4, 'saw' ], [ 135, 0.25, 'tri' ] ] : [ [ 221, 0.3, 'tri' ], [ 332, 0.22, 'sine' ], [ 110, 0.3, 'saw' ] ] ) {

		add( b, shape( osc( sr, L, periodic( hz, L ), wave ), ( t ) => 0.65 + 0.35 * Math.sin( am * t ) ), g );

	}

	return filter2( b, f ? 2400 : 5000 );

}

/** Low-pass for loops: run twice around so the filter state is continuous at the seam. */
function filter2( b, hz ) {

	const t = new Float32Array( b.length * 2 ); t.sr = b.sr; t.set( b ); t.set( b, b.length );
	filter( t, 'lp', hz );
	b.set( t.subarray( b.length ) );
	return b;

}

function explosion( r, sr, f ) {

	return stereo( ( side ) => {

		const b = buf( sr, 1.5 );
		const body = thump( sr, 1.2, 120, 37, 0.1, 0.27, 3 );
		add( b, body, 1.0 );
		add( b, grit( body, 160 ), 0.3 );
		add( b, burst( r, sr, 1.2, 'lp', ( t ) => 250 + 5500 * Math.exp( - t / 0.11 ), 0.8, 0.22, 0.001 ), 2.0 );
		add( b, crunch( r, sr, 0.14, 2400, 0.03 ), 1.6 );
		add( b, f ? perc( flames( r, sr, 1.1, 1200, 50 ), 0.02, 0.3 ) : perc( arcs( r, sr, 0.9, 80 ), 0.001, 0.25 ), 1.3 );
		add( b, rubble( r, sr, 1.3, 16, 0.1, 0.9 ), 0.25 );
		add( b, reverb( b, { decay: 1.4, damp: 0.5, spread: side * 2.4 } ), 0.35 );
		return b;

	} );

}

/** Rising tension under a beam charge: climbing tone cluster, accelerating tremolo, air being pulled in. */
function beamCharge( r, sr, f ) {

	const L = 2.6, b = buf( sr, L ), base = f ? 55 : 82;
	for ( const [ m, g ] of [ [ 1, 0.5 ], [ 1.503, 0.35 ], [ 2.01, 0.3 ], [ 4.02, 0.12 ] ] ) add( b, osc( sr, L, ( t ) => base * m * Math.pow( 6, t / L ), 'saw' ), g * 0.5 );
	filter( b, 'lp', ( t ) => 300 + 5000 * Math.pow( t / L, 2 ), 2 );
	add( b, filter( noise( sr, L, r ), 'bp', ( t ) => 300 * Math.pow( 18, t / L ), 3 ), 0.8 );
	add( b, f ? flames( r, sr, L, 1000, 40 ) : arcs( r, sr, L, 150 ), 0.35 );
	let ph = 0;
	for ( let i = 0; i < b.length; i ++ ) {

		const t = i / sr;
		ph += ( 7 + 22 * t / L ) / sr * Math.PI * 2;
		b[ i ] *= ( 0.35 + 0.65 * Math.min( 1, t / 0.9 ) ) * ( 0.72 + 0.28 * Math.sin( ph ) ) * Math.min( 1, t / 0.02 ) * Math.min( 1, ( L - t ) / 0.08 );

	}

	return b;

}

function beamBlast( r, sr, f ) {

	const L = 3.0;
	return stereo( ( side ) => {

		const b = buf( sr, L );
		const body = thump( sr, 2.4, 140, 29, 0.22, 0.6, 2.6 );
		add( b, body, 1.05 );
		add( b, grit( body, 140 ), 0.3 );
		add( b, burst( r, sr, 0.09, 'hp', 1800, 0.7, 0.018, 0.0002 ), 2.2 );
		add( b, crunch( r, sr, 0.35, 1800, 0.08, 0.002 ), 1.7 );
		add( b, burst( r, sr, L, 'lp', ( t ) => 900 + 8000 * Math.exp( - t / 0.25 ), 0.7, 0.75, 0.002 ), 1.5 );
		const saws = buf( sr, L );
		for ( const hz of f ? [ 55, 58.3, 82.4, 110.9 ] : [ 82.4, 87.3, 123.5, 165.6 ] ) add( saws, osc( sr, L, hz * ( side ? 1.007 : 0.994 ), 'saw' ), 0.3 );
		add( b, sat( perc( filter( saws, 'lp', f ? 1800 : 3400 ), 0.004, 0.8 ), 2.5 ), 1.0 );
		add( b, f ? perc( flames( r, sr, L, 1500, 60 ), 0.004, 0.8 ) : perc( arcs( r, sr, L, 200, 2 ), 0.001, 0.8 ), 1.2 );
		add( b, reverb( b, { decay: 2.6, damp: 0.45, spread: side * 2.6, predelay: 0.05 } ), 0.45 );
		return b;

	} );

}

function beamLoop( r, sr, f ) {

	const L = 2.4, X = 0.25;
	return stereo( ( side ) => {

		const n = noise( sr, L + X, r ), turb = filter( noise( sr, L + X, r ), 'lp', 22 );
		filter( n, 'lp', f ? 1900 : 3600, 0.9 );
		for ( let i = 0; i < n.length; i ++ ) n[ i ] *= Math.max( 0.25, 0.8 + turb[ i ] * 8 );
		add( n, f ? flames( r, sr, L + X, 600, 45 ) : arcs( r, sr, L + X, 220 ), f ? 0.7 : 0.6 );
		const b = loopify( n, X );
		const tones = buf( sr, L );
		for ( const hz of f ? [ 55, 57.5, 82.5 ] : [ 82.5, 85, 124 ] ) add( tones, osc( sr, L, periodic( hz + side * 0.42, L ), 'saw' ), 0.5 );
		add( b, filter2( sat( tones, 2.2 ), f ? 700 : 1500 ), 0.75 );
		return b;

	} );

}

function beamEnd( r, sr ) {

	const b = buf( sr, 1.4 );
	add( b, burst( r, sr, 1.3, 'lp', ( t ) => 200 + 4000 * Math.exp( - t / 0.3 ), 0.8, 0.32, 0.01 ), 1 );
	add( b, perc( osc( sr, 1.0, ( t ) => 45 + 260 * Math.exp( - t / 0.25 ), 'saw' ), 0.01, 0.25 ), 0.3 );
	add( b, grains( sr, 1.3, r, { count: 45, to: 1, f: [ 1200, 6000 ], q: 3, fall: 2 } ), 0.3 );
	add( b, reverb( b, { decay: 1.6, damp: 0.4 } ), 0.4 );
	return b;

}

/** Cut-in sting. RAIKEN: thunder crack and a bright ringing blade. ENMA: a deep gong, a growl and a gust of fire. */
function superSting( r, sr, f ) {

	return stereo( ( side ) => {

		const b = buf( sr, 2.0 );
		add( b, taikoHit( r, sr, 0.9, f ? 52 : 68, 0.22 ), f ? 0.9 : 0.6 );
		if ( f === 0 ) {

			add( b, metal( sr, 1.6, [ [ 1760, 0.35, 0.45 ], [ 2637, 0.28, 0.4 ], [ 3520, 0.2, 0.3 ], [ 5274, 0.12, 0.2 ] ].map( ( [ hz, g, d ] ) => [ hz * ( side ? 1.005 : 1 ), g, d ] ), r ), 2.4, 0.02 );
			add( b, perc( arcs( r, sr, 0.8, 80 ), 0.001, 0.22 ), 2.2 );
			add( b, perc( osc( sr, 0.4, ( t ) => 300 + 2600 * ( 1 - Math.exp( - t / 0.07 ) ), 'saw' ), 0.002, 0.1 ), 0.2 );

		} else {

			add( b, gong( r, sr, 1.9, 98 * ( side ? 1.006 : 1 ), 0.9 ), 1.3, 0.01 );
			const growl = sat( add( osc( sr, 1.1, ( t ) => 73 - 18 * t + 4 * Math.sin( t * 190 ), 'saw' ), osc( sr, 1.1, 36.7, 'square' ), 0.6 ), 3 );
			add( b, shape( filter( growl, 'lp', 900, 1.4 ), bell( 0.12, 1.4 ) ), 1.0 );
			add( b, shape( flames( r, sr, 1.2, 1300, 40 ), bell( 0.15, 1.5 ) ), 1.2, 0.03 );

		}

		add( b, reverb( b, { decay: 1.8, damp: 0.3, spread: side * 2.2 } ), 0.4 );
		return b;

	} );

}

// ---- match and UI ----------------------------------------------------------------------------

function roundStart( r, sr ) {

	return stereo( ( side ) => {

		const b = buf( sr, 1.8 );
		add( b, taikoHit( r, sr, 0.8, 62, 0.2 ), 1 );
		add( b, taikoHit( r, sr, 1.0, 55, 0.3 ), 1.2, 0.27 );
		add( b, gong( r, sr, 1.5, 147 * ( side ? 1.005 : 1 ), 0.55 ), 0.9, 0.27 );
		add( b, reverb( b, { decay: 1.5, damp: 0.4, spread: side * 2.2 } ), 0.35 );
		return b;

	} );

}

function fightCall( r, sr ) {

	return stereo( ( side ) => {

		const b = buf( sr, 1.7 );
		add( b, taikoHit( r, sr, 1.2, 48, 0.36 ), 1.0 );
		add( b, taikoHit( r, sr, 0.6, 96, 0.12 ), 0.8 );
		add( b, cymbal( r, sr, 1.5, 0.35 ), 1.5 );
		add( b, metal( sr, 1.0, [ [ 1175 * ( side ? 1.004 : 1 ), 0.25, 0.3 ], [ 1760, 0.2, 0.25 ], [ 2349, 0.16, 0.2 ] ], r ), 2.2 );
		add( b, reverb( b, { decay: 1.4, damp: 0.35, spread: side * 2 } ), 0.3 );
		return b;

	} );

}

/** K.O.: a huge hit, a reverse cymbal drawing breath, then a second boom with a long tail. */
function ko( r, sr ) {

	const swell = reversed( cymbal( r, sr, 0.75, 0.3 ) );
	return stereo( ( side ) => {

		const b = buf( sr, 3.8 );
		const body = thump( sr, 1.4, 170, 38, 0.12, 0.34, 3 );
		add( b, body, 1.1 );
		add( b, grit( body ), 0.35 );
		add( b, crunch( r, sr, 0.25, 2000, 0.05, 0.0025 ), 2.4 );
		add( b, burst( r, sr, 0.05, 'hp', 2500, 0.7, 0.01, 0.0002 ), 2.4 );
		add( b, swell, side ? 1.5 : 1.3, 0.2 );
		add( b, taikoHit( r, sr, 1.4, 43, 0.45 ), 1.1, 0.95 );
		add( b, thump( sr, 2.6, 90, 30, 0.5, 0.75, 2 ), 1.0, 0.95 );
		add( b, gong( r, sr, 2.6, 73.4 * ( side ? 1.004 : 1 ), 1.3 ), 1.1, 0.95 );
		add( b, reverb( b, { decay: 3.2, damp: 0.5, spread: side * 2.8, predelay: 0.06 } ), 0.5 );
		return b;

	} );

}

function winSting( r, sr ) {

	// hirajoshi on D, rising, landing on the octave
	const notes = [ [ 293.66, 0 ], [ 349.23, 0.13 ], [ 440, 0.26 ], [ 466.16, 0.39 ], [ 587.33, 0.58 ] ];
	const plucks = notes.map( ( [ f, at ], i ) => [ pluck( r, sr, 1.8, f, i === 4 ? 1.1 : 0.45 ), at ] );
	return stereo( ( side ) => {

		const b = buf( sr, 2.8 );
		for ( const [ p, at ] of plucks ) add( b, p, 1.5, at + side * 0.006 );
		add( b, taikoHit( r, sr, 1.0, 55, 0.3 ), 0.55 );
		add( b, taikoHit( r, sr, 1.3, 49, 0.4 ), 0.65, 0.58 );
		add( b, gong( r, sr, 2.2, 146.8 * ( side ? 1.005 : 1 ), 0.9 ), 0.4, 0.58 );
		add( b, reverb( b, { decay: 2.0, damp: 0.3, spread: side * 2.4 } ), 0.4 );
		return b;

	} );

}

function timeUp( r, sr ) {

	const b = gong( r, sr, 2.4, 130, 1.0 );
	add( b, taikoHit( r, sr, 0.8, 60, 0.2 ), 0.8 );
	add( b, reverb( b, { decay: 1.8, damp: 0.35 } ), 0.35 );
	return b;

}

function uiMove( r, sr ) {

	const b = perc( sweep( sr, 0.05, 2300, 1750, 0.006 ), 0.0008, 0.009 );
	add( b, burst( r, sr, 0.012, 'hp', 5000, 0.7, 0.002 ), 0.3 );
	return b;

}

function uiConfirm( r, sr ) {

	const b = buf( sr, 0.3 );
	add( b, metal( sr, 0.1, [ [ 880, 0.7, 0.025 ], [ 2640, 0.2, 0.015 ] ], r ), 1 );
	add( b, metal( sr, 0.24, [ [ 1318.5, 0.7, 0.06 ], [ 3955, 0.15, 0.025 ] ], r ), 1, 0.055 );
	add( b, burst( r, sr, 0.01, 'hp', 4000, 0.7, 0.002 ), 0.4 );
	return b;

}

// ---- ambience (long loops at half rate) --------------------------------------------------------

function windLoop( r, sr ) {

	const L = 11, X = 1.0;
	return stereo( ( side ) => {

		const body = filter( noise( sr, L + X, r ), 'bp', ( t ) => 420 + 180 * Math.sin( t / L * Math.PI * 4 + side ) + 90 * Math.sin( t / L * Math.PI * 10 ), 0.8 );
		add( body, filter( noise( sr, L + X, r ), 'bp', ( t ) => 1500 + 500 * Math.sin( t / L * Math.PI * 6 + side * 2 ), 2.5 ), 0.14 );
		const b = loopify( body, X );
		return shape( b, ( t ) => 0.6 + 0.25 * Math.sin( t / L * Math.PI * 4 + 1 + side * 0.7 ) + 0.15 * Math.sin( t / L * Math.PI * 14 + side ) );

	} );

}

function rumbleLoop( r, sr ) {

	const L = 17, X = 1.5, n = noise( sr, L + X, r );
	filter( n, 'lp', 75, 0.8 ); filter( n, 'lp', 140 );
	const b = loopify( n, X );
	// two distant eruptions per cycle over a quiet floor
	const swell = ( t, at, w ) => Math.exp( - Math.pow( ( t - at ) / w, 2 ) );
	return shape( b, ( t ) => 0.25 + swell( t, 4.5, 1.1 ) + 0.7 * swell( t, 12.5, 1.8 ) );

}

// ---- table -----------------------------------------------------------------------------------

const def = ( name, rms, variations, make, o = {} ) => ( { name, rms, variations, make, sr: o.sr ?? SR, loop: !! o.loop } );

// Listed in the order they are rendered: what the first seconds of play need comes first.
export const DEFS = [
	def( 'uiMove', - 25, 3, uiMove ),
	def( 'uiConfirm', - 20, 2, uiConfirm ),
	def( 'hitLight', - 12, 4, hitLight ),
	def( 'hitMedium', - 10.5, 4, hitMedium ),
	def( 'hitHeavy', - 9, 4, hitHeavy ),
	def( 'blockLight', - 14, 3, ( r, sr ) => block( r, sr, 0, false ) ),
	def( 'blockHeavy', - 11.5, 3, ( r, sr ) => block( r, sr, 0, true ) ),
	def( 'counter', - 15, 3, counterCrack ),
	def( 'zap0', - 19, 3, ( r, sr ) => zap( r, sr, 0 ) ),
	def( 'zap1', - 18, 3, ( r, sr ) => zap( r, sr, 1 ) ),
	def( 'swingLight',- 24, 4, ( r, sr ) => swing( r, sr, 0 ) ),
	def( 'swingMedium', - 21, 4, ( r, sr ) => swing( r, sr, 1 ) ),
	def( 'swingHeavy', - 18, 4, ( r, sr ) => swing( r, sr, 2 ) ),
	def( 'footstep', - 29, 6, footstep ),
	def( 'jump', - 22, 3, jump ),
	def( 'landSoft', - 21, 3, ( r, sr ) => land( r, sr, 0, false ) ),
	def( 'landHard', - 15, 3, ( r, sr ) => land( r, sr, 0, true ) ),
	def( 'dash', - 18, 3, dash ),
	def( 'airdash', - 19, 3, airdash ),
	def( 'teleport', - 17, 2, teleport ),
	def( 'slide', - 22, 2, slide ),
	def( 'knockdown', - 12.5, 3, ( r, sr ) => groundSlam( r, sr, 0, { f0: 120, f1: 52, tau: 0.14, len: 0.8, debris: 14 } ) ),
	def( 'groundbounce', - 10.5, 3, ( r, sr ) => groundSlam( r, sr, 0, { f0: 100, f1: 40, tau: 0.22, len: 1.2, debris: 26 } ) ),
	def( 'shot0', - 15, 3, ( r, sr ) => shot( r, sr, 0 ) ),
	def( 'shot1', - 14, 3, ( r, sr ) => shot( r, sr, 1 ) ),
	def( 'hum0', - 23, 1, ( r, sr ) => humLoop( r, sr, 0 ), { loop: true } ),
	def( 'hum1', - 23, 1, ( r, sr ) => humLoop( r, sr, 1 ), { loop: true } ),
	def( 'charge0', - 18, 1, ( r, sr ) => chargeLoop( r, sr, 0 ), { loop: true } ),
	def( 'charge1', - 18, 1, ( r, sr ) => chargeLoop( r, sr, 1 ), { loop: true } ),
	def( 'explosion0', - 10, 2, ( r, sr ) => explosion( r, sr, 0 ) ),
	def( 'explosion1', - 10, 2, ( r, sr ) => explosion( r, sr, 1 ) ),
	def( 'wallbounce', - 10, 2, wallBounce ),
	def( 'clash', - 10, 2, clash ),
	def( 'hitSuper', - 7.5, 3, hitSuper ),
	def( 'roundStart', - 12, 1, roundStart ),
	def( 'fight', - 10, 1, fightCall ),
	def( 'powerup0', - 12, 1, ( r, sr ) => powerup( r, sr, 0 ) ),
	def( 'powerup1', - 12, 1, ( r, sr ) => powerup( r, sr, 1 ) ),
	def( 'super0', - 9.5, 1, ( r, sr ) => superSting( r, sr, 0 ) ),
	def( 'super1', - 9.5, 1, ( r, sr ) => superSting( r, sr, 1 ) ),
	def( 'beamCharge0', - 14, 1, ( r, sr ) => beamCharge( r, sr, 0 ) ),
	def( 'beamCharge1', - 14, 1, ( r, sr ) => beamCharge( r, sr, 1 ) ),
	def( 'beamBlast0', - 7.5, 1, ( r, sr ) => beamBlast( r, sr, 0 ) ),
	def( 'beamBlast1', - 7.5, 1, ( r, sr ) => beamBlast( r, sr, 1 ) ),
	def( 'beamLoop0', - 14.5, 1, ( r, sr ) => beamLoop( r, sr, 0 ), { loop: true } ),
	def( 'beamLoop1', - 14.5, 1, ( r, sr ) => beamLoop( r, sr, 1 ), { loop: true } ),
	def( 'beamEnd', - 15, 2, beamEnd ),
	def( 'ko', - 7.5, 1, ko ),
	def( 'win', - 12, 1, winSting ),
	def( 'timeUp', - 14, 1, timeUp ),
	def( 'wind', - 24, 1, windLoop, { loop: true, sr: LOW_SR } ),
	def( 'rumble', - 22, 1, rumbleLoop, { loop: true, sr: LOW_SR } )
];

export { pluck, taikoHit, gong, cymbal, burst, thump };

/** One variation as raw channels, normalised to its target level. */
export function renderSound( d, v ) {

	let seed = 2166136261;
	for ( const c of d.name ) seed = Math.imul( seed ^ c.charCodeAt( 0 ), 16777619 );
	const out = d.make( rng( seed + v * 7919 ), d.sr, v );
	return finish( Array.isArray( out ) ? out : [ out ], d.rms, { loop: d.loop, fade: 0.012 } );

}

export function toAudioBuffer( chans ) {

	const b = new AudioBuffer( { numberOfChannels: chans.length, length: chans[ 0 ].length, sampleRate: chans[ 0 ].sr } );
	chans.forEach( ( c, i ) => b.copyToChannel( c, i ) );
	return b;

}
