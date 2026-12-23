// Bakes every sound and music layer of the Godot version into audio/bank/, with the synthesis of the web version
// (../src/audio) plus the recipes for the eight new fighters below.
//   node audio/tools/bake.mjs            render and encode (from godot/; needs ffmpeg in ~/.local/bin)
//   node audio/tools/levels.mjs          measure what came out
import { writeFileSync, mkdirSync, readdirSync, unlinkSync, rmSync, mkdtempSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { homedir, tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { rng, buf, add, noise, perc, shape, sweep, osc, filter, sat, metal, grains, reverb, reversed, loopify, periodic, finish } from '../../../src/audio/dsp.js';
import { DEFS, renderSound, pluck, taikoHit, gong, cymbal, burst, thump } from '../../../src/audio/bank.js';
import { renderInstrument, INSTRUMENT_COUNT, STEP } from '../../../src/audio/music.js';

const here = dirname( fileURLToPath( import.meta.url ) );
const OUT = join( here, '..', 'bank' );
const FFMPEG = join( homedir(), '.local/bin/ffmpeg' );
const SR = 48000, LOW_SR = 24000;
const crunchy = ( r, sr, len ) => { const b = noise( sr, len, r ), s = Math.round( 0.004 * sr ); let a = 1; for ( let i = 0; i < b.length; i ++ ) { if ( i % s === 0 ) a = r() < 0.55 ? r.range( 0.6, 1.4 ) : r() * 0.25; b[ i ] *= a; } return sat( perc( filter( b, 'bp', 1200, 0.8 ), 0.0008, len * 0.25 ), 2.5 ); };
const IDS = [ 'raiken', 'enma', 'gozan', 'kuroha', 'seiran', 'hisame', 'wukong', 'lingyu', 'hitman', 'jackpot' ];

// ---- building blocks -------------------------------------------------------------------------

const stereo = ( fn ) => [ fn( 0 ), fn( 1 ) ];
const bell = ( peak, sharp = 1 ) => ( t, x ) => Math.pow( x < peak ? x / peak : ( 1 - x ) / ( 1 - peak ), sharp );

function whoosh( r, sr, len, lo, hi, peak = 0.4, q = 1.6 ) {

	const b = noise( sr, len, r ), at = len * peak;
	filter( b, 'bp', ( t ) => lo + ( hi - lo ) * Math.pow( Math.max( 0, t < at ? t / at : 1 - ( t - at ) / ( len - at ) * 0.8 ), 1.5 ), q );
	return shape( b, bell( peak, 1.8 ) );

}

/** Wing beats, silk, paper: soft noise chopped into quick flaps. */
function flutter( r, sr, len, rate, freq, q = 1.2 ) {

	const b = filter( noise( sr, len, r ), 'bp', freq, q );
	return shape( b, ( t, x ) => Math.pow( 0.5 + 0.5 * Math.sin( t * rate * Math.PI * 2 ), 3 ) * Math.sin( Math.PI * Math.min( 1, x * 1.05 ) ) );

}

/** Jade and bells: nearly pure partials on the pentatonic, long soft tails. */
function chime( r, sr, len, notes, tau = 0.35 ) {

	const b = buf( sr, len );
	for ( const [ f, at, g = 1 ] of notes ) add( b, metal( sr, len - at, [ [ f, 0.6 * g, tau ], [ f * 2.76, 0.16 * g, tau * 0.45 ], [ f * 5.4, 0.06 * g, tau * 0.2 ] ], r ), 1, at );
	return perc( b, 0.001, len );

}

/** A struck coin: two short inharmonic partials high up. */
function coins( r, sr, len, count, to = len ) {

	const b = buf( sr, len );
	for ( let i = 0; i < count; i ++ ) {

		const f = r.range( 2700, 5200 ), at = count === 1 ? 0 : r() * to;
		add( b, metal( sr, Math.min( 0.22, len - at ), [ [ f, 0.5, 0.05 ], [ f * 1.51, 0.35, 0.035 ], [ f * 2.33, 0.2, 0.02 ] ], r ), r.range( 0.4, 1 ), at );

	}

	return b;

}

/** Hollow wood: low resonant modes that die fast. */
function wood( r, sr, f, len = 0.25 ) {

	const b = metal( sr, len, [ [ f, 0.8, 0.045 ], [ f * 2.4, 0.4, 0.025 ], [ f * 4.1, 0.2, 0.012 ] ], r );
	add( b, burst( r, sr, 0.03, 'bp', f * 7, 1, 0.005 ), 0.8 );
	return b;

}

function stones( r, sr, len, count, from = 0, to = len ) { return grains( sr, len, r, { count, from, to, f: [ 180, 1800 ], dur: [ 0.01, 0.05 ], q: 5, curve: 1.5, fall: 1.6 } ); }
function iceGrains( r, sr, len, count, to = len ) { return grains( sr, len, r, { count, to, f: [ 3200, 11000 ], dur: [ 0.003, 0.014 ], q: 9, fall: 0.8 } ); }
function arcs( r, sr, len, count, to = len ) { return sat( grains( sr, len, r, { count, to, f: [ 1800, 9000 ], dur: [ 0.002, 0.018 ], q: 2.5, fall: 0.6 } ), 2 ); }

function flames( r, sr, len, roar = 700, pops = 30 ) {

	const b = noise( sr, len, r ), flick = filter( noise( sr, len, r ), 'lp', 14 );
	filter( b, 'lp', roar, 0.8 );
	for ( let i = 0; i < b.length; i ++ ) b[ i ] *= Math.max( 0.15, 1 + flick[ i ] * 14 );
	add( b, grains( sr, len, r, { count: Math.round( pops * len ), f: [ 900, 4500 ], dur: [ 0.002, 0.012 ], q: 3, fall: 0 } ), 0.9 );
	return b;

}

function gunshot( r, sr, len, weight = 1 ) {

	const b = buf( sr, len );
	add( b, burst( r, sr, 0.04, 'hp', 1500, 0.7, 0.008, 0.0001 ), 2.6 );
	add( b, burst( r, sr, len, 'lp', ( t ) => 300 + 7000 * Math.exp( - t / 0.025 ), 0.8, 0.07 * weight, 0.0002 ), 2.2 );
	add( b, thump( sr, Math.min( len, 0.3 ), 180, 55, 0.02, 0.06 * weight, 3 ), 1 );
	add( b, reverb( b, { decay: 1.1 * weight, damp: 0.35, predelay: 0.05 } ), 0.5 );
	return b;

}

/** The element of each fighter as a short textured burst: the colour of his big blows, charges and stings. */
function element( r, sr, id, len ) {

	const tau = len * 0.3;
	switch ( id ) {

		case 'raiken': return perc( arcs( r, sr, len, Math.round( 100 * len ) ), 0.001, tau );
		case 'enma': return perc( flames( r, sr, len, 1600, 40 ), 0.004, tau );
		case 'gozan': return add( perc( stones( r, sr, len, Math.round( 46 * len ) ), 0.001, len ), burst( r, sr, len, 'lp', 260, 0.8, tau ), 1.2 );
		case 'kuroha': return add( flutter( r, sr, len, 17, 1500 ), flutter( r, sr, len, 23, 3800, 2 ), 0.5 );
		case 'seiran': return add( whoosh( r, sr, len, 350, 3200, 0.3, 2.2 ), whoosh( r, sr, len, 900, 5200, 0.45, 3 ), 0.6 );
		case 'hisame': return add( perc( iceGrains( r, sr, len, Math.round( 90 * len ) ), 0.001, len ), chime( r, sr, len, [ [ 3520, 0 ], [ 4699, len * 0.08 ], [ 6272, len * 0.16 ] ], tau ), 0.55 );
		case 'wukong': return add( chime( r, sr, len, [ [ 587, 0 ], [ 880, 0.01 ] ], tau ), wood( r, sr, 210, Math.min( len, 0.3 ) ), 1.4 );
		case 'lingyu': return add( chime( r, sr, len, [ [ 1175, 0 ], [ 1568, len * 0.07 ], [ 1760, len * 0.14 ] ], tau ), flutter( r, sr, len, 9, 2600 ), 0.25 );
		case 'hitman': return gunshot( r, sr, len, 0.7 );
		default: return add( perc( coins( r, sr, len, Math.round( 22 * len ), len * 0.7 ), 0.001, len ), chime( r, sr, len, [ [ 2093, 0 ], [ 2637, len * 0.1 ] ], tau ), 0.4 );

	}

}

// ---- new sounds -------------------------------------------------------------------------------

const extra = [];
const def = ( name, rms, variations, make, o = {} ) => extra.push( { name, rms, variations, make, sr: o.sr ?? SR, loop: !! o.loop } );

def( 'uiBack', - 22, 1, ( r, sr ) => add( metal( sr, 0.2, [ [ 660, 0.7, 0.04 ], [ 1320, 0.2, 0.02 ] ], r ), metal( sr, 0.15, [ [ 440, 0.6, 0.05 ] ], r ), 1, 0.05 ) );
def( 'whiff', - 27, 4, ( r, sr ) => whoosh( r, sr, 0.19, 1400, r.range( 5200, 6800 ), 0.5, 3.2 ) );

// swings of the armed and the unusual
def( 'swing_staff', - 19, 3, ( r, sr ) => add( add( whoosh( r, sr, 0.34, 110, r.range( 700, 900 ), 0.5, 2.4 ), flutter( r, sr, 0.3, 14, 500 ), 0.5 ), wood( r, sr, r.range( 170, 210 ) ), 0.35, 0.05 ) );
def( 'swing_naginata', - 19, 3, ( r, sr ) => add( whoosh( r, sr, 0.27, 900, r.range( 6200, 7600 ), 0.45, 3.5 ), metal( sr, 0.35, [ [ r.range( 3900, 4400 ), 0.2, 0.12 ], [ 6100, 0.1, 0.08 ] ], r ), 0.8, 0.09 ) );
def( 'swing_fan', - 20, 3, ( r, sr ) => add( add( whoosh( r, sr, 0.2, 250, 2400, 0.35, 1.2 ), whoosh( r, sr, 0.18, 400, 3200, 0.4, 1.4 ), 0.8, 0.06 ), burst( r, sr, 0.03, 'bp', 2400, 1.5, 0.006 ), 0.9, 0.07 ) );
def( 'swing_ribbon', - 21, 3, ( r, sr ) => add( add( flutter( r, sr, 0.3, 24, r.range( 2400, 3200 ) ), whoosh( r, sr, 0.3, 500, 2600, 0.5, 2 ), 0.7 ), chime( r, sr, 0.3, [ [ 2349, 0.08, 0.3 ] ], 0.12 ), 0.4 ) );
def( 'swing_wing', - 20, 3, ( r, sr ) => add( flutter( r, sr, 0.3, 15, r.range( 1100, 1600 ) ), whoosh( r, sr, 0.25, 200, 1600, 0.45 ), 0.8 ) );
def( 'swing_stone', - 18, 3, ( r, sr ) => add( add( whoosh( r, sr, 0.42, 60, r.range( 380, 460 ), 0.45, 2 ), stones( r, sr, 0.35, 14 ), 0.5 ), whoosh( r, sr, 0.3, 200, 900, 0.5 ), 0.6 ) );

// an element trace over a big blow, the sting of a super, the burst of a power-up, the loop of a charge
for ( const id of IDS ) {

	def( 'zap_' + id, - 19, 3, ( r, sr ) => element( r, sr, id, id === 'hitman' ? 0.45 : 0.32 ) );
	if ( id === 'raiken' || id === 'enma' ) continue; // the web version's own, copied below
	def( 'super_' + id, - 9.5, 1, ( r, sr ) => stereo( ( side ) => {

		const b = buf( sr, 2.0 );
		add( b, taikoHit( r, sr, 0.9, id === 'gozan' ? 46 : 62, 0.22 ), 0.8 );
		add( b, element( r, sr, id, 1.5 ), id === 'hitman' ? 0.9 : 1.8, 0.02 );
		add( b, gong( r, sr, 1.8, ( { gozan: 73, kuroha: 92, seiran: 196, hisame: 247, wukong: 147, lingyu: 220, hitman: 82, jackpot: 262 } )[ id ] * ( side ? 1.006 : 1 ), 0.8 ), 0.55, 0.01 );
		add( b, reverb( b, { decay: 1.8, damp: 0.3, spread: side * 2.2 } ), 0.4 );
		return b;

	} ) );
	def( 'powerup_' + id, - 12, 1, ( r, sr ) => stereo( ( side ) => {

		const b = buf( sr, 1.6 );
		add( b, thump( sr, 1.2, 150, 40, 0.08, 0.3, 2.4 ), 0.75 );
		add( b, perc( filter( noise( sr, 1.4, r ), 'bp', ( t ) => 500 + 5000 * ( 1 - Math.exp( - t / 0.14 ) ), 1.2 ), 0.004, 0.26 ), 1.3 );
		add( b, element( r, sr, id, 1.2 ), 1.1 );
		add( b, reverb( b, { decay: 1.3, damp: 0.35, spread: side * 2 } ), 0.3 );
		return b;

	} ) );
	def( 'charge_' + id, - 18, 1, ( r, sr ) => {

		const L = 2.4, X = 0.25, total = L + X;
		const body = filter( noise( sr, total, r ), 'bp', ( { gozan: 180, kuroha: 1300, seiran: 900, hisame: 5200, wukong: 700, lingyu: 2400, hitman: 420, jackpot: 1700 } )[ id ], 1.3 );
		if ( id === 'gozan' ) add( body, stones( r, sr, total, 80 ), 1.4 );
		if ( id === 'kuroha' ) add( body, flutter( r, sr, total, 13, 1900 ), 2 );
		if ( id === 'hisame' ) add( body, iceGrains( r, sr, total, 130 ), 1.2 );
		if ( id === 'jackpot' ) add( body, coins( r, sr, total, 40 ), 0.5 );
		const b = loopify( body, X );
		const root = ( { gozan: 41, kuroha: 92, seiran: 131, hisame: 196, wukong: 73, lingyu: 147, hitman: 55, jackpot: 110 } )[ id ];
		for ( const [ m, g, trem ] of [ [ 1, 0.3, 5 ], [ 1.5, 0.2, 9 ], [ 4, 0.06, 13 ] ] ) {

			const w = periodic( trem, L ) * Math.PI * 2;
			add( b, shape( osc( sr, L, periodic( root * m, L ), id === 'lingyu' || id === 'hisame' ? 'sine' : 'saw' ), ( t ) => 0.7 + 0.3 * Math.sin( w * t ) ), g );

		}

		return b;

	}, { loop: true } );

}

// ---- shots and what they do when they arrive (orb and spear are the web version's) ------------

def( 'shot_boulder', - 13, 2, ( r, sr ) => add( add( thump( sr, 0.6, 120, 40, 0.05, 0.14, 2.6 ), stones( r, sr, 0.5, 22 ), 1 ), whoosh( r, sr, 0.45, 80, 600, 0.35 ), 1 ) );
def( 'shot_feather', - 17, 3, ( r, sr ) => add( flutter( r, sr, 0.25, 26, r.range( 2000, 2800 ) ), whoosh( r, sr, 0.22, 900, 4800, 0.2, 2.5 ), 0.9 ) );
def( 'shot_tornado', - 15, 2, ( r, sr ) => add( whoosh( r, sr, 0.9, 200, 2200, 0.35, 2 ), whoosh( r, sr, 0.8, 500, 3600, 0.5, 3 ), 0.5 ) );
def( 'shot_ice', - 16, 3, ( r, sr ) => add( add( iceGrains( r, sr, 0.4, 40, 0.2 ), whoosh( r, sr, 0.3, 1800, 7000, 0.25, 2.5 ), 0.8 ), chime( r, sr, 0.4, [ [ 3136, 0 ] ], 0.14 ), 0.5 ) );
def( 'shot_staff', - 16, 3, ( r, sr ) => add( add( whoosh( r, sr, 0.4, 150, 1100, 0.3, 2.6 ), flutter( r, sr, 0.4, 18, 800 ), 0.7 ), wood( r, sr, 240 ), 0.7 ) );
def( 'shot_jade', - 17, 3, ( r, sr ) => add( chime( r, sr, 0.8, [ [ r.range( 1150, 1200 ), 0 ], [ 1760, 0.04 ] ], 0.26 ), whoosh( r, sr, 0.3, 700, 3000, 0.3, 2 ), 0.5 ) );
def( 'shot_bullet', - 11, 4, ( r, sr ) => gunshot( r, sr, 0.6, 0.8 ) );
def( 'shot_rocket', - 10.5, 2, ( r, sr ) => add( add( gunshot( r, sr, 1.0, 1.6 ), perc( flames( r, sr, 0.9, 2600, 30 ), 0.01, 0.25 ), 1.6 ), thump( sr, 0.6, 110, 36, 0.06, 0.18, 3 ), 1 ) );
def( 'shot_coin', - 18, 4, ( r, sr ) => add( add( coins( r, sr, 0.3, 1 ), coins( r, sr, 0.3, 1 ), 0.7, 0.035 ), whoosh( r, sr, 0.18, 900, 4000, 0.3 ), 0.3 ) );

const boom = ( name, rms, len, parts ) => def( 'boom_' + name, rms, 2, ( r, sr ) => stereo( ( side ) => {

	const b = buf( sr, len );
	parts( b, r, sr, side );
	add( b, reverb( b, { decay: len * 0.8, damp: 0.45, spread: side * 2.3 } ), 0.3 );
	return b;

} ) );
boom( 'boulder', - 10, 1.2, ( b, r, sr ) => { add( b, thump( sr, 0.9, 110, 38, 0.08, 0.2, 2.6 ), 1 ); add( b, stones( r, sr, 1.1, 70 ), 1.5 ); add( b, burst( r, sr, 0.9, 'lp', 900, 0.7, 0.18 ), 1 ); } );
boom( 'feather', - 14, 0.7, ( b, r, sr ) => { add( b, burst( r, sr, 0.2, 'lp', 2500, 0.8, 0.04 ), 1.6 ); add( b, flutter( r, sr, 0.6, 21, 2400 ), 1.2 ); add( b, thump( sr, 0.25, 190, 80, 0.02, 0.05 ), 0.6 ); } );
boom( 'tornado', - 12, 1.1, ( b, r, sr ) => { add( b, whoosh( r, sr, 1.0, 150, 3200, 0.15, 1.5 ), 2 ); add( b, thump( sr, 0.4, 140, 55, 0.04, 0.09 ), 0.8 ); add( b, flutter( r, sr, 0.8, 12, 900 ), 0.8 ); } );
boom( 'ice', - 11.5, 1.0, ( b, r, sr ) => { add( b, burst( r, sr, 0.06, 'hp', 3500, 0.7, 0.012, 0.0002 ), 2 ); add( b, perc( iceGrains( r, sr, 0.9, 110, 0.5 ), 0.001, 0.35 ), 1.6 ); add( b, chime( r, sr, 0.9, [ [ 2637, 0 ], [ 3951, 0.01 ], [ 5588, 0.03 ] ], 0.18 ), 0.9 ); add( b, thump( sr, 0.3, 200, 70, 0.02, 0.06 ), 0.8 ); } );
boom( 'staff', - 11.5, 0.8, ( b, r, sr ) => { add( b, wood( r, sr, 190 ), 2 ); add( b, wood( r, sr, 310 ), 1, 0.012 ); add( b, burst( r, sr, 0.05, 'hp', 2500, 0.7, 0.008 ), 1.4 ); add( b, thump( sr, 0.4, 170, 55, 0.03, 0.09, 2.4 ), 1 ); } );
boom( 'jade', - 12.5, 1.3, ( b, r, sr, side ) => { add( b, chime( r, sr, 1.3, [ [ 1175 * ( side ? 1.003 : 1 ), 0 ], [ 1760, 0 ], [ 2349, 0.02 ], [ 3136, 0.05 ] ], 0.4 ), 1.2 ); add( b, burst( r, sr, 0.2, 'bp', 3000, 1, 0.04 ), 0.9 ); add( b, thump( sr, 0.3, 180, 80, 0.03, 0.07 ), 0.8 ); } );
boom( 'bullet', - 15, 0.45, ( b, r, sr ) => { add( b, burst( r, sr, 0.05, 'bp', 2600, 0.9, 0.009, 0.0002 ), 2.4 ); add( b, thump( sr, 0.2, 240, 90, 0.012, 0.03 ), 0.8 ); add( b, shape( osc( sr, 0.3, ( t ) => 3400 * Math.exp( - t / 0.5 ) ), ( t ) => Math.exp( - t / 0.07 ) ), 0.12, 0.02 ); } );
boom( 'rocket', - 8.5, 2.4, ( b, r, sr, side ) => { const body = thump( sr, 2.0, 130, 30, 0.14, 0.5, 3 ); add( b, body, 1.2 ); add( b, burst( r, sr, 1.8, 'lp', ( t ) => 200 + 6000 * Math.exp( - t / 0.14 ), 0.8, 0.42, 0.001 ), 2.2 ); add( b, perc( flames( r, sr, 1.6, 1100, 50 ), 0.02, 0.45 ), 1.3 ); add( b, stones( r, sr, 2.0, 36, 0.1 ), 0.4, side * 0.013 ); } );
boom( 'coin', - 15, 0.6, ( b, r, sr ) => { add( b, coins( r, sr, 0.55, 9, 0.22 ), 1.2 ); add( b, thump( sr, 0.2, 220, 100, 0.015, 0.035 ), 0.7 ); add( b, burst( r, sr, 0.04, 'hp', 3000, 0.7, 0.008 ), 0.8 ); } );

// what keeps sounding while a shot flies
def( 'hum_tornado', - 21, 1, ( r, sr ) => {

	const L = 1.6, X = 0.2, n = filter( noise( sr, L + X, r ), 'bp', ( t ) => 700 + 420 * Math.sin( t / L * Math.PI * 8 ), 2.4 );
	return loopify( n, X );

}, { loop: true } );
def( 'hum_jade', - 26, 1, ( r, sr ) => {

	const L = 1.6, b = buf( sr, L );
	for ( const [ f, g, t ] of [ [ 1175, 0.5, 3 ], [ 1760, 0.3, 5 ], [ 2637, 0.14, 7 ] ] ) { const w = periodic( t, L ) * Math.PI * 2; add( b, shape( osc( sr, L, periodic( f, L ) ), ( s ) => 0.55 + 0.45 * Math.sin( w * s ) ), g ); }
	return b;

}, { loop: true } );
def( 'hum_rocket', - 19, 1, ( r, sr ) => loopify( sat( add( flames( r, sr, 1.45, 2200, 40 ), filter( noise( sr, 1.45, r ), 'lp', 300 ), 2 ), 2 ), 0.25 ), { loop: true } );

// ---- signature mechanics ----------------------------------------------------------------------

def( 'cancel', - 13, 2, ( r, sr ) => add( add( chime( r, sr, 0.5, [ [ 1976, 0 ], [ 2960, 0.02 ] ], 0.12 ), whoosh( r, sr, 0.25, 900, 6000, 0.25, 2 ), 1.2 ), perc( arcs( r, sr, 0.25, 30 ), 0.001, 0.06 ), 0.8 ) );
def( 'escape', - 11, 2, ( r, sr ) => add( add( thump( sr, 0.7, 180, 46, 0.05, 0.14, 2.6 ), perc( filter( noise( sr, 0.7, r ), 'bp', ( t ) => 400 + 4200 * ( 1 - Math.exp( - t / 0.07 ) ), 1.1 ), 0.003, 0.16 ), 2 ), chime( r, sr, 0.7, [ [ 1318, 0 ], [ 1976, 0.01 ] ], 0.16 ), 0.6 ) );
def( 'substitute', - 14, 2, ( r, sr ) => add( add( wood( r, sr, 320, 0.6 ), flutter( r, sr, 0.55, 19, 1900 ), 1.3, 0.02 ), burst( r, sr, 0.3, 'lp', 1500, 0.8, 0.08, 0.008 ), 1 ) );
def( 'sidestep', - 23, 3, ( r, sr ) => add( whoosh( r, sr, 0.2, 300, r.range( 1500, 1900 ), 0.3 ), burst( r, sr, 0.05, 'bp', 1800, 1.3, 0.012 ), 0.6, 0.015 ) );
def( 'armor', - 13, 3, ( r, sr ) => add( add( metal( sr, 0.45, [ [ 190, 0.7, 0.12 ], [ 437, 0.5, 0.09 ], [ 903, 0.3, 0.05 ] ], r ), thump( sr, 0.3, 160, 60, 0.02, 0.07, 3 ), 1 ), burst( r, sr, 0.04, 'bp', 1200, 1, 0.01 ), 1.4 ) );
def( 'burn_start', - 14, 2, ( r, sr ) => add( perc( flames( r, sr, 1.0, 1700, 50 ), 0.02, 0.3 ), whoosh( r, sr, 0.5, 150, 1400, 0.2 ), 0.9 ) );
def( 'burn_loop', - 27, 1, ( r, sr ) => loopify( flames( r, sr, 2.3, 800, 36 ), 0.3 ), { loop: true } );
def( 'burn_tick', - 21, 3, ( r, sr ) => add( burst( r, sr, 0.3, 'hp', 3200, 0.7, 0.08, 0.004 ), grains( sr, 0.3, r, { count: 24, to: 0.2, f: [ 1200, 5000 ], dur: [ 0.002, 0.01 ], q: 3 } ), 1 ) );
def( 'wall_raise', - 12, 2, ( r, sr ) => add( add( add( burst( r, sr, 0.9, 'lp', ( t ) => 130 + 700 * t, 1, 0.3, 0.06 ), stones( r, sr, 0.9, 80, 0, 0.6 ), 1.2 ), thump( sr, 0.6, 90, 40, 0.1, 0.16, 2.4 ), 1 ), thump( sr, 0.3, 140, 60, 0.02, 0.06, 2.4 ), 1, 0.42 ) );
def( 'wall_hit', - 14, 3, ( r, sr ) => add( add( thump( sr, 0.35, 200, 70, 0.02, 0.06, 2.4 ), stones( r, sr, 0.35, 18, 0, 0.18 ), 1.3 ), burst( r, sr, 0.05, 'bp', 900, 0.8, 0.012 ), 1.4 ) );
def( 'wall_break', - 10.5, 2, ( r, sr ) => add( add( add( add( buf( sr, 1.3 ), thump( sr, 0.9, 110, 40, 0.07, 0.2, 2.8 ) ), stones( r, sr, 1.3, 110, 0, 0.9 ), 1.5 ), burst( r, sr, 0.7, 'lp', 1400, 0.7, 0.16 ), 1.3 ), burst( r, sr, 0.05, 'hp', 1800, 0.7, 0.01 ), 1.2 ) );
def( 'wall_crumble', - 18, 2, ( r, sr ) => add( stones( r, sr, 1.1, 60, 0, 0.8 ), burst( r, sr, 0.9, 'lp', 500, 0.7, 0.25, 0.05 ), 1 ) );
def( 'clone_spawn', - 18, 2, ( r, sr ) => add( add( burst( r, sr, 0.3, 'lp', 1800, 0.8, 0.07, 0.008 ), flutter( r, sr, 0.35, 22, 2600 ), 0.8 ), chime( r, sr, 0.35, [ [ 784, 0 ], [ 1175, 0.05 ] ], 0.1 ), 0.5 ) );
def( 'clone_strike', - 18, 2, ( r, sr ) => add( whoosh( r, sr, 0.35, 300, 2400, 0.35, 2.4 ), whoosh( r, sr, 0.3, 500, 3200, 0.4, 3 ), 0.6, 0.07 ) );
def( 'clone_pop', - 17, 2, ( r, sr ) => add( add( burst( r, sr, 0.3, 'bp', 1100, 0.8, 0.055 ), thump( sr, 0.15, 260, 120, 0.02, 0.03 ), 0.8 ), flutter( r, sr, 0.3, 25, 3000 ), 0.7 ) );
def( 'tornado_lift', - 13, 2, ( r, sr ) => add( whoosh( r, sr, 0.8, 200, 4200, 0.6, 2 ), flutter( r, sr, 0.8, 11, 1200 ), 0.6 ) );
def( 'tornado_return', - 13, 2, ( r, sr ) => add( add( chime( r, sr, 0.6, [ [ 1568, 0 ], [ 2349, 0.015 ] ], 0.2 ), whoosh( r, sr, 0.35, 700, 5000, 0.2, 2 ), 1.3 ), burst( r, sr, 0.03, 'bp', 2600, 1.4, 0.006 ), 1.5 ) );
def( 'ice_start', - 13, 2, ( r, sr ) => add( add( iceGrains( r, sr, 1.1, 150, 0.7 ), chime( r, sr, 1.1, [ [ 2093, 0 ], [ 2793, 0.12 ], [ 4186, 0.26 ] ], 0.3 ), 0.6 ), burst( r, sr, 1.0, 'hp', 5000, 0.7, 0.3, 0.08 ), 0.5 ) );
def( 'ice_end', - 20, 2, ( r, sr ) => add( perc( iceGrains( r, sr, 0.8, 60 ), 0.001, 0.3 ), whoosh( r, sr, 0.6, 1200, 4000, 0.3 ), 0.3 ) );
def( 'stance_start', - 17, 2, ( r, sr ) => add( shape( metal( sr, 0.9, [ [ 1480, 0.35, 0.7 ], [ 2222, 0.25, 0.6 ], [ 3330, 0.12, 0.45 ] ], r ), ( t ) => Math.min( 1, t / 0.18 ) ), whoosh( r, sr, 0.3, 1000, 4000, 0.6, 3 ), 0.4 ) );
def( 'stance_catch', - 9.5, 2, ( r, sr ) => add( add( metal( sr, 0.9, [ [ 2460, 0.6, 0.2 ], [ 3720, 0.45, 0.16 ], [ 5200, 0.3, 0.1 ] ], r ), burst( r, sr, 0.04, 'hp', 2500, 0.7, 0.007, 0.0002 ), 2 ), thump( sr, 0.3, 220, 80, 0.02, 0.06, 2.4 ), 1 ) );
def( 'extend', - 17, 2, ( r, sr ) => add( shape( osc( sr, 0.35, ( t ) => 160 + 900 * Math.pow( t / 0.35, 2 ), 'tri' ), bell( 0.6, 1.2 ) ), whoosh( r, sr, 0.35, 250, 2200, 0.7, 2 ), 0.8 ) );
def( 'orb_hang', - 20, 2, ( r, sr ) => chime( r, sr, 0.9, [ [ 1568, 0 ], [ 2093, 0.07 ] ], 0.3 ) );
def( 'orb_return', - 17, 2, ( r, sr ) => add( reversed( chime( r, sr, 0.45, [ [ 1175, 0 ], [ 1760, 0.04 ] ], 0.16 ) ), whoosh( r, sr, 0.45, 400, 3000, 0.75, 2 ), 0.8 ) );
def( 'orb_broken', - 14, 2, ( r, sr ) => add( add( chime( r, sr, 0.6, [ [ 1100, 0 ], [ 1490, 0 ], [ 2710, 0.01 ] ], 0.08 ), iceGrains( r, sr, 0.5, 40, 0.2 ), 0.9 ), burst( r, sr, 0.04, 'hp', 3000, 0.7, 0.007 ), 1.4 ) );
def( 'laser_aim', - 22, 1, ( r, sr ) => add( shape( osc( sr, 0.7, ( t ) => 2200 + 900 * t ), ( t, x ) => Math.min( 1, t / 0.01 ) * ( 0.55 + 0.45 * Math.sign( Math.sin( t * ( 10 + 40 * x ) * Math.PI * 2 ) ) ) * ( 1 - x ) ), wood( r, sr, 700, 0.1 ), 0.6 ) );
def( 'laser_fire', - 10, 2, ( r, sr ) => add( gunshot( r, sr, 0.8, 1.1 ), shape( osc( sr, 0.4, ( t ) => 2600 * Math.exp( - t / 0.12 ), 'saw' ), ( t ) => Math.exp( - t / 0.08 ) ), 0.14 ) );
def( 'reload', - 19, 2, ( r, sr ) => add( add( add( wood( r, sr, 900, 0.9 ), metal( sr, 0.1, [ [ 1700, 0.5, 0.02 ], [ 2900, 0.3, 0.012 ] ], r ), 1, 0.06 ), wood( r, sr, 600, 0.2 ), 1.1, 0.55 ), burst( r, sr, 0.14, 'bp', 2200, 1.2, 0.035, 0.02 ), 0.6, 0.34 ) );
def( 'reload_done', - 16, 2, ( r, sr ) => add( add( metal( sr, 0.3, [ [ 1300, 0.6, 0.035 ], [ 2500, 0.4, 0.022 ] ], r ), burst( r, sr, 0.03, 'hp', 3000, 0.7, 0.005 ), 1.4 ), metal( sr, 0.2, [ [ 980, 0.8, 0.05 ], [ 2050, 0.35, 0.03 ] ], r ), 1, 0.09 ) );
def( 'reel_spin', - 24, 1, ( r, sr ) => {

	const L = 0.8, b = buf( sr, L );
	for ( let i = 0; i < 16; i ++ ) add( b, metal( sr, 0.045, [ [ i & 1 ? 1650 : 1400, 0.7, 0.009 ], [ 3900, 0.3, 0.005 ] ], r ), 1, i * 0.05 );
	return b;

}, { loop: true } );
def( 'reel_stop', - 14, 3, ( r, sr ) => add( add( wood( r, sr, 260, 0.6 ), thump( sr, 0.15, 220, 100, 0.012, 0.03 ), 0.9 ), chime( r, sr, 0.6, [ [ 2093, 0.02 ] ], 0.16 ), 0.7 ) );
def( 'reel_win', - 11, 1, ( r, sr ) => add( add( chime( r, sr, 1.3, [ [ 1047, 0 ], [ 1319, 0.08 ], [ 1568, 0.16 ], [ 2093, 0.24 ], [ 2637, 0.32 ] ], 0.3 ), coins( r, sr, 1.3, 26, 0.9 ), 0.7 ), taikoHit( r, sr, 0.5, 90, 0.1 ), 0.5 ) );
def( 'reel_heal', - 15, 1, ( r, sr ) => add( chime( r, sr, 1.2, [ [ 784, 0 ], [ 988, 0.12 ], [ 1175, 0.24 ], [ 1568, 0.36 ] ], 0.35 ), whoosh( r, sr, 1.0, 600, 3000, 0.6, 1.5 ), 0.4 ) );
def( 'reel_dud', - 15, 1, ( r, sr ) => add( shape( filter( add( osc( sr, 0.9, ( t ) => t < 0.3 ? 196 : t < 0.55 ? 165 : 131 - 30 * ( t - 0.55 ), 'saw' ), osc( sr, 0.9, ( t ) => t < 0.3 ? 98 : 82, 'square' ), 0.5 ), 'lp', 1100, 1.4 ), ( t, x ) => Math.min( 1, t / 0.01 ) * Math.min( 1, ( 1 - x ) / 0.25 ) ), wood( r, sr, 150, 0.2 ), 0.8 ) );
def( 'desk_mark', - 20, 2, ( r, sr ) => shape( add( osc( sr, 0.6, ( t ) => 2300 - 1900 * t ), filter( noise( sr, 0.6, r ), 'bp', ( t ) => 2600 - 2600 * t, 4 ), 0.8 ), ( t, x ) => x * ( x < 0.95 ? 1 : ( 1 - x ) / 0.05 ) ) );
def( 'desk_slam', - 8.5, 2, ( r, sr ) => stereo( ( side ) => {

	const b = buf( sr, 1.4 );
	add( b, thump( sr, 1.0, 130, 40, 0.07, 0.24, 3 ), 1.1 );
	add( b, wood( r, sr, 120, 0.5 ), 1.8 );
	add( b, wood( r, sr, 210, 0.4 ), 1.3, 0.014 );
	add( b, burst( r, sr, 0.6, 'lp', 2400, 0.7, 0.12 ), 1.6 );
	add( b, grains( sr, 1.3, r, { count: 45, from: 0.05, to: 0.9, f: [ 400, 3000 ], dur: [ 0.01, 0.04 ], q: 7 } ), 0.6, side * 0.015 );
	add( b, reverb( b, { decay: 1.1, damp: 0.45, spread: side * 2 } ), 0.3 );
	return b;

} ) );
def( 'coins_mark', - 18, 2, ( r, sr ) => add( coins( r, sr, 0.7, 30, 0.55 ), reversed( chime( r, sr, 0.6, [ [ 2637, 0 ] ], 0.2 ) ), 0.5 ) );
def( 'grab', - 15, 2, ( r, sr ) => add( add( add( buf( sr, 0.25 ), burst( r, sr, 0.14, 'bp', 1500, 0.9, 0.03, 0.004 ) ), thump( sr, 0.25, 140, 70, 0.02, 0.06, 2 ), 1 ), stones( r, sr, 0.25, 8 ), 0.4 ) );
def( 'mark', - 25, 2, ( r, sr ) => add( chime( r, sr, 0.3, [ [ 1480, 0 ] ], 0.07 ), whoosh( r, sr, 0.2, 2000, 5000, 0.8, 3 ), 0.5 ) );
def( 'guardbreak', - 9.5, 2, ( r, sr ) => add( add( add( add( buf( sr, 0.9 ), burst( r, sr, 0.05, 'hp', 2200, 0.7, 0.01, 0.0002 ) ), iceGrains( r, sr, 0.9, 90, 0.4 ), 1.2 ), thump( sr, 0.6, 140, 42, 0.06, 0.16, 3 ), 1 ), metal( sr, 0.8, [ [ 420, 0.5, 0.16 ], [ 610, 0.4, 0.2 ], [ 1270, 0.3, 0.1 ] ], r ), 1 ) );

// ---- the ten ultimates, each in its own sound world ------------------------------------------

/** A swish of something long and supple: tail, sleeve, blade through air. */
const swish = ( r, sr, len, lo, hi, q = 3 ) => whoosh( r, sr, len, lo, hi, 0.55, q );
/** Lays sounds on one buffer: [ sound, gain, at seconds ]. */
function mix( sr, len, ...layers ) {

	const b = buf( sr, len );
	for ( const [ s, g = 1, at = 0 ] of layers ) add( b, s, g, at );
	return b;

}

function thunder( r, sr, len, crack = 1 ) {

	const roll = filter( noise( sr, len, r ), 'lp', ( t ) => 90 + 900 * Math.exp( - t / 0.35 ), 0.9 ), turb = filter( noise( sr, len, r ), 'lp', 9 );
	for ( let i = 0; i < roll.length; i ++ ) roll[ i ] *= Math.max( 0.15, 0.8 + turb[ i ] * 22 ) * Math.exp( - i / sr / ( len * 0.42 ) );
	return mix( sr, len, [ roll, 2.2 ], [ burst( r, sr, 0.08, 'hp', 1500, 0.7, 0.016, 0.0001 ), 2.6 * crack ], [ sat( arcs( r, sr, 0.35, 60 ), 3 ), 1.1 * crack ],
		[ thump( sr, Math.min( len, 1.4 ), 120, 28, 0.16, 0.4, 3 ), 1.3 ] );

}

function growlTone( r, sr, len, f ) {

	const g = add( osc( sr, len, ( t ) => f * ( 1 - 0.18 * t / len ) * ( 1 + 0.03 * Math.sin( t * 190 ) ), 'saw' ), osc( sr, len, f * 0.5, 'square' ), 0.6 );
	return shape( filter( sat( g, 3.5 ), 'lp', 620, 1.6 ), ( t, x ) => Math.sin( Math.PI * Math.pow( x, 0.6 ) ) );

}

const iron = ( r, sr, len, f, tau ) => metal( sr, len, [ [ f, 0.7, tau ], [ f * 1.73, 0.5, tau * 0.8 ], [ f * 2.91, 0.35, tau * 0.5 ], [ f * 4.6, 0.18, tau * 0.3 ] ], r );
const bowl = ( r, sr, len, f, tau ) => perc( metal( sr, len, [ [ f, 0.8, tau ], [ f * 2.71, 0.25, tau * 0.6 ], [ f * 5.12, 0.08, tau * 0.3 ] ], r ), 0.012, len );
const blade = ( r, sr, len, f ) => mix( sr, len, [ whoosh( r, sr, Math.min( len, 0.16 ), 2600, 9500, 0.5, 4 ), 1 ], [ metal( sr, len, [ [ f, 0.3, len * 0.3 ], [ f * 1.47, 0.18, len * 0.2 ] ], r ), 0.7, 0.04 ] );
const rock = ( r, sr, len, weight ) => mix( sr, len, [ thump( sr, len, 110 * weight, 34, 0.07, 0.16 / weight, 2.8 ), 1 ], [ stones( r, sr, len, Math.round( 50 * len ) ), 1.4 ],
	[ burst( r, sr, 0.05, 'bp', 700 * weight, 0.8, 0.012 ), 1.6 ], [ burst( r, sr, len, 'lp', 600, 0.7, len * 0.2 ), 0.9 ] );

// TENRAI: thunder and snaps
def( 'u_tenrai_charge', - 13, 1, ( r, sr ) => shape( mix( sr, 0.7, [ arcs( r, sr, 0.7, 110 ), 1.6 ], [ filter( noise( sr, 0.7, r ), 'bp', ( t ) => 800 + 6000 * t, 2 ), 0.7 ] ), ( t, x ) => x * ( x > 0.95 ? ( 1 - x ) / 0.05 : 1 ) ) );
def( 'u_tenrai_vanish', - 13, 1, ( r, sr ) => mix( sr, 0.45, [ burst( r, sr, 0.03, 'hp', 3000, 0.7, 0.005, 0.0001 ), 2.4 ], [ reversed( whoosh( r, sr, 0.25, 500, 6000, 0.2 ) ), 1 ], [ perc( arcs( r, sr, 0.3, 34 ), 0.001, 0.07 ), 1.4, 0.04 ] ) );
def( 'u_tenrai_snap', - 11, 4, ( r, sr ) => mix( sr, 0.22, [ burst( r, sr, 0.03, 'hp', r.range( 2500, 4200 ), 0.8, 0.004, 0.0001 ), 2.8 ], [ perc( arcs( r, sr, 0.2, 40 ), 0.001, 0.035 ), 1.6 ], [ thump( sr, 0.12, 300, 90, 0.012, 0.025, 2 ), 0.6 ] ) );
def( 'u_tenrai_rise', - 12, 1, ( r, sr ) => mix( sr, 0.7, [ whoosh( r, sr, 0.5, 300, 4800, 0.6, 2 ), 1 ], [ perc( arcs( r, sr, 0.6, 80 ), 0.001, 0.2 ), 1.4 ], [ chime( r, sr, 0.6, [ [ 880, 0 ], [ 1320, 0.02 ] ], 0.18 ), 0.6 ] ) );
def( 'u_tenrai_sky', - 14, 1, ( r, sr ) => shape( thunder( r, sr, 1.0, 0.12 ), ( t, x ) => 0.25 + 0.75 * x * x ) );
def( 'u_tenrai_bolt', - 7.5, 1, ( r, sr ) => stereo( ( side ) => { const b = thunder( r, sr, 2.8, 1 ); add( b, thunder( r, sr, 1.6, 0.5 ), 0.6, 0.09 + side * 0.03 ); add( b, reverb( b, { decay: 2.4, damp: 0.45, spread: side * 2.5, predelay: 0.07 } ), 0.4 ); return b; } ) );
def( 'u_tenrai_roll', - 17, 1, ( r, sr ) => mix( sr, 2.0, [ thunder( r, sr, 2.0, 0 ), 1 ], [ iron( r, sr, 0.3, 1500, 0.06 ), 0.25, 0.55 ] ) );

// JIGOKU: iron, fire, growl
def( 'u_jigoku_charge', - 11, 1, ( r, sr ) => mix( sr, 0.75, [ growlTone( r, sr, 0.75, 72 ), 1.3 ], [ iron( r, sr, 0.3, 310, 0.07 ), 0.7, 0.05 ], [ iron( r, sr, 0.3, 270, 0.08 ), 0.6, 0.19 ], [ flames( r, sr, 0.7, 700, 40 ), 0.35 ] ) );
def( 'u_jigoku_grip', - 12, 1, ( r, sr ) => mix( sr, 0.5, [ burst( r, sr, 0.14, 'bp', 900, 0.9, 0.03 ), 1.6 ], [ iron( r, sr, 0.45, 240, 0.08 ), 0.8, 0.02 ], [ growlTone( r, sr, 0.45, 90 ), 0.6 ] ) );
def( 'u_jigoku_butt', - 10, 2, ( r, sr ) => mix( sr, 0.5, [ thump( sr, 0.4, 150, 50, 0.025, 0.08, 3 ), 1 ], [ wood( r, sr, 120, 0.3 ), 1.2 ], [ iron( r, sr, 0.45, r.range( 190, 220 ), 0.1 ), 0.55 ], [ burst( r, sr, 0.05, 'hp', 2000, 0.7, 0.008 ), 1.1 ] ) );
def( 'u_jigoku_growl', - 14, 1, ( r, sr ) => mix( sr, 0.8, [ growlTone( r, sr, 0.3, 96 ), 1 ], [ growlTone( r, sr, 0.3, 84 ), 1, 0.22 ], [ growlTone( r, sr, 0.36, 68 ), 1, 0.44 ] ) );
def( 'u_jigoku_throw', - 13, 1, ( r, sr ) => mix( sr, 0.7, [ whoosh( r, sr, 0.5, 90, 900, 0.55, 2 ), 1.3 ], [ iron( r, sr, 0.3, 420, 0.06 ), 0.4 ], [ thump( sr, 0.25, 120, 45, 0.03, 0.06, 2.4 ), 0.9, 0.42 ] ) );
def( 'u_jigoku_swing', - 12, 1, ( r, sr ) => mix( sr, 0.55, [ whoosh( r, sr, 0.55, 60, 520, 0.7, 2 ), 1.6 ], [ whoosh( r, sr, 0.4, 400, 1800, 0.75, 2.5 ), 0.5, 0.1 ], [ iron( r, sr, 0.3, 160, 0.09 ), 0.15 ] ) );
def( 'u_jigoku_iron', - 8.5, 1, ( r, sr ) => stereo( ( side ) => mix( sr, 1.4, [ thump( sr, 1.0, 130, 34, 0.08, 0.24, 3 ), 1.1 ], [ iron( r, sr, 1.4, 196 * ( side ? 1.006 : 1 ), 0.42 ), 1.6 ], [ burst( r, sr, 0.06, 'hp', 2200, 0.7, 0.012, 0.0002 ), 2 ], [ crunchy( r, sr, 0.2 ), 1.2 ] ) ) );
def( 'u_jigoku_leap', - 14, 1, ( r, sr ) => mix( sr, 0.7, [ whoosh( r, sr, 0.6, 120, 2600, 0.8, 1.6 ), 1.2 ], [ perc( flames( r, sr, 0.6, 1400, 40 ), 0.02, 0.2 ), 1 ] ) );
def( 'u_jigoku_crash', - 7.5, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 2.6, [ thump( sr, 2.2, 120, 28, 0.2, 0.55, 3 ), 1.3 ], [ iron( r, sr, 1.6, 147 * ( side ? 1.007 : 1 ), 0.45 ), 1.0 ], [ stones( r, sr, 2.0, 90 ), 1.1 ], [ perc( flames( r, sr, 2.4, 1100, 50 ), 0.03, 0.7 ), 1.5, 0.03 ], [ growlTone( r, sr, 1.0, 55 ), 0.7, 0.05 ] ); add( b, reverb( b, { decay: 2.0, damp: 0.5, spread: side * 2.6 } ), 0.3 ); return b; } ) );
def( 'u_jigoku_fire', - 16, 1, ( r, sr ) => shape( flames( r, sr, 2.4, 900, 40 ), ( t, x ) => Math.min( 1, t / 0.15 ) * ( 1 - x ) ) );

// DAISANGO: rock only
def( 'u_dai_charge', - 12, 1, ( r, sr ) => shape( mix( sr, 0.75, [ burst( r, sr, 0.75, 'lp', ( t ) => 120 + 500 * t, 1, 0.6, 0.1 ), 1.4 ], [ stones( r, sr, 0.75, 60 ), 1 ] ), ( t, x ) => Math.min( 1, ( 1 - x ) / 0.08 ) ) );
def( 'u_dai_hands', - 11, 1, ( r, sr ) => mix( sr, 0.6, [ rock( r, sr, 0.3, 1.2 ), 1 ], [ rock( r, sr, 0.3, 1.0 ), 0.9, 0.09 ], [ stones( r, sr, 0.5, 30 ), 0.7, 0.1 ] ) );
def( 'u_dai_rise', - 11.5, 2, ( r, sr ) => mix( sr, 0.95, [ burst( r, sr, 0.9, 'lp', ( t ) => 110 + 800 * t, 1, 0.35, 0.08 ), 1.3 ], [ stones( r, sr, 0.9, 90, 0, 0.7 ), 1.2 ], [ rock( r, sr, 0.35, 1.0 ), 0.9, 0.55 ] ) );
def( 'u_dai_clap', - 8.5, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 1.5, [ rock( r, sr, 1.2, 1.0 ), 1.2 ], [ rock( r, sr, 1.0, 1.4 ), 0.9, 0.012 + side * 0.006 ], [ burst( r, sr, 0.05, 'hp', 1400, 0.7, 0.01, 0.0002 ), 2.4 ] ); add( b, reverb( b, { decay: 1.3, damp: 0.6, spread: side * 2 } ), 0.3 ); return b; } ) );
def( 'u_dai_swing', - 12, 1, ( r, sr ) => mix( sr, 0.7, [ whoosh( r, sr, 0.7, 45, 340, 0.7, 2 ), 2 ], [ stones( r, sr, 0.6, 36 ), 0.6 ] ) );
def( 'u_dai_hit', - 9, 3, ( r, sr ) => rock( r, sr, 0.6, r.range( 0.95, 1.2 ) ) );
def( 'u_dai_slab', - 7.5, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 2.4, [ thump( sr, 2.0, 100, 26, 0.18, 0.5, 3 ), 1.4 ], [ rock( r, sr, 1.6, 0.8 ), 1.3 ], [ stones( r, sr, 2.2, 90, 0.2 ), 0.9, side * 0.014 ] ); add( b, reverb( b, { decay: 2.0, damp: 0.6, spread: side * 2.4 } ), 0.3 ); return b; } ) );
def( 'u_dai_settle', - 22, 1, ( r, sr ) => mix( sr, 1.8, [ stones( r, sr, 1.8, 40, 0, 1.2 ), 1 ], [ burst( r, sr, 0.6, 'lp', 300, 0.7, 0.2, 0.1 ), 0.5 ] ) );

// YAMIYO: sudden silence, feathers, blades
def( 'u_yami_charge', - 16, 1, ( r, sr ) => shape( reversed( whoosh( r, sr, 0.5, 300, 3000, 0.15, 1.2 ) ), ( t, x ) => x < 0.9 ? 1 : ( 1 - x ) / 0.1 ) );
def( 'u_yami_blade', - 13, 4, ( r, sr ) => blade( r, sr, 0.35, r.range( 4300, 5600 ) ) );
def( 'u_yami_feather', - 21, 3, ( r, sr ) => flutter( r, sr, 0.35, r.range( 18, 27 ), r.range( 1600, 2600 ) ) );
def( 'u_yami_wings', - 14, 1, ( r, sr ) => mix( sr, 1.1, [ whoosh( r, sr, 0.3, 120, 1100, 0.45 ), 1.4 ], [ whoosh( r, sr, 0.3, 130, 1200, 0.45 ), 1.4, 0.3 ], [ whoosh( r, sr, 0.35, 140, 1300, 0.45 ), 1.5, 0.62 ], [ flutter( r, sr, 1.1, 11, 2200 ), 0.5 ] ) );
def( 'u_yami_dive', - 15, 1, ( r, sr ) => mix( sr, 0.5, [ whoosh( r, sr, 0.5, 600, 4200, 0.85, 4 ), 1 ], [ flutter( r, sr, 0.5, 34, 2800 ), 0.6 ] ) );
def( 'u_yami_strike', - 9, 1, ( r, sr ) => mix( sr, 1.0, [ thump( sr, 0.7, 110, 36, 0.06, 0.16, 3 ), 1 ], [ blade( r, sr, 0.9, 3900 ), 1.6 ], [ burst( r, sr, 0.04, 'hp', 3000, 0.7, 0.007 ), 1.6 ], [ flutter( r, sr, 0.8, 20, 2000 ), 0.5, 0.1 ] ) );
def( 'u_yami_settle', - 27, 1, ( r, sr ) => shape( flutter( r, sr, 1.6, 7, 2400 ), ( t, x ) => 1 - x ) );

// TENPU: wind that rises to a howl and stops with one clap
def( 'u_tenpu_snap', - 12, 2, ( r, sr ) => mix( sr, 0.3, [ burst( r, sr, 0.03, 'bp', 2400, 1.4, 0.006, 0.0001 ), 2.4 ], [ burst( r, sr, 0.05, 'bp', 1300, 1.2, 0.012 ), 1.2, 0.008 ], [ whoosh( r, sr, 0.25, 500, 3600, 0.2 ), 0.6 ] ) );
def( 'u_tenpu_gust', - 14, 1, ( r, sr ) => mix( sr, 0.8, [ whoosh( r, sr, 0.8, 200, 2600, 0.3, 1.8 ), 1.4 ], [ flutter( r, sr, 0.5, 14, 1100 ), 0.4 ] ) );
def( 'u_tenpu_howl', - 13, 1, ( r, sr ) => {

	const L = 2.4, X = 0.3, n = noise( sr, L + X, r ), w = periodic( 2 / L, L ) * Math.PI * 2;
	const copy = () => { const b = n.slice(); b.sr = sr; return b; };
	const a = filter( copy(), 'bp', ( t ) => 620 + 260 * Math.sin( w * t ), 7 ), c = filter( copy(), 'bp', ( t ) => 1350 + 420 * Math.sin( w * t * 1.5 + 1 ), 9 ), low = filter( copy(), 'lp', 380 );
	return loopify( add( add( a, c, 0.7 ), low, 0.5 ), X );

}, { loop: true } );
def( 'u_tenpu_fan', - 13, 3, ( r, sr ) => mix( sr, 0.3, [ blade( r, sr, 0.25, r.range( 2400, 3000 ) ), 0.8 ], [ burst( r, sr, 0.05, 'bp', 1800, 1.1, 0.012 ), 1.4, 0.04 ], [ whoosh( r, sr, 0.2, 400, 2600, 0.4 ), 1 ] ) );
def( 'u_tenpu_clap', - 8, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 1.2, [ burst( r, sr, 0.06, 'bp', 1500, 0.7, 0.012, 0.0001 ), 3 ], [ wood( r, sr, 420, 0.2 ), 1.4 ], [ thump( sr, 0.5, 160, 45, 0.04, 0.1, 3 ), 1.1 ] ); add( b, reverb( b, { decay: 1.1, damp: 0.35, spread: side * 2.2 } ), 0.35 ); return b; } ) );

// ZETTAI: almost nothing. A breath, one thin cut, then ice
const breath = ( r, sr, len, f ) => shape( filter( noise( sr, len, r ), 'bp', f, 1.4 ), ( t, x ) => Math.pow( Math.sin( Math.PI * x ), 1.6 ) );
def( 'u_zet_charge', - 27, 1, ( r, sr ) => breath( r, sr, 0.6, 1500 ) );
def( 'u_zet_breath', - 30, 2, ( r, sr ) => breath( r, sr, 0.8, 900 ) );
def( 'u_zet_snow', - 36, 1, ( r, sr ) => shape( iceGrains( r, sr, 1.3, 90 ), ( t, x ) => Math.sin( Math.PI * x ) ) );
def( 'u_zet_cut', - 16, 1, ( r, sr ) => shape( mix( sr, 0.4, [ osc( sr, 0.4, ( t ) => 7600 - 900 * t ), 0.5 ], [ filter( noise( sr, 0.4, r ), 'bp', 8200, 12 ), 1.4 ] ), ( t, x ) => Math.min( 1, t / 0.004 ) * Math.exp( - t / 0.07 ) ) );
def( 'u_zet_wipe', - 29, 1, ( r, sr ) => breath( r, sr, 0.3, 3400 ) );
def( 'u_zet_burst', - 7.5, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 2.2, [ burst( r, sr, 0.08, 'hp', 2800, 0.7, 0.016, 0.0001 ), 2.6 ], [ perc( iceGrains( r, sr, 2.0, 320, 1.4 ), 0.001, 0.7 ), 1.8 ], [ chime( r, sr, 2.0, [ [ 2093 * ( side ? 1.004 : 1 ), 0 ], [ 3136, 0.01 ], [ 4699, 0.04 ] ], 0.5 ), 0.9 ], [ thump( sr, 0.9, 130, 36, 0.08, 0.2, 3 ), 1.1 ] ); add( b, reverb( b, { decay: 2.2, damp: 0.2, spread: side * 2.5 } ), 0.35 ); return b; } ) );
def( 'u_zet_plant', - 20, 1, ( r, sr ) => mix( sr, 0.4, [ wood( r, sr, 190, 0.35 ), 1 ], [ iron( r, sr, 0.4, 2300, 0.09 ), 0.15 ] ) );

// SEITEN: wood, tail swishes, a growing staff
const creak = ( r, sr, len, f0, f1 ) => shape( filter( sat( osc( sr, len, ( t ) => f0 * Math.pow( f1 / f0, t / len ), 'saw' ), 3 ), 'bp', ( t ) => 300 + 1500 * t / len, 2.5 ), ( t, x ) => ( 0.55 + 0.45 * Math.sign( Math.sin( t * ( 34 + 40 * x ) * Math.PI * 2 ) ) ) * Math.min( 1, t / 0.03 ) * Math.min( 1, ( 1 - x ) / 0.1 ) );
def( 'u_sei_charge', - 14, 1, ( r, sr ) => mix( sr, 0.65, [ wood( r, sr, 330 ), 0.8 ], [ wood( r, sr, 390 ), 0.9, 0.18 ], [ wood( r, sr, 470 ), 1, 0.34 ], [ swish( r, sr, 0.3, 700, 3800 ), 0.8, 0.34 ] ) );
def( 'u_sei_tail', - 17, 3, ( r, sr ) => swish( r, sr, 0.24, r.range( 500, 700 ), r.range( 3400, 4400 ) ) );
def( 'u_sei_knock', - 10.5, 3, ( r, sr ) => mix( sr, 0.45, [ wood( r, sr, r.range( 200, 320 ), 0.35 ), 1.6 ], [ thump( sr, 0.3, 190, 70, 0.02, 0.05, 2.4 ), 0.9 ], [ burst( r, sr, 0.04, 'hp', 2400, 0.7, 0.006 ), 1 ] ) );
def( 'u_sei_grow', - 13, 1, ( r, sr ) => mix( sr, 0.8, [ creak( r, sr, 0.8, 70, 420 ), 1 ], [ whoosh( r, sr, 0.8, 200, 2400, 0.8, 1.5 ), 0.6 ] ) );
def( 'u_sei_pillar', - 13, 1, ( r, sr ) => mix( sr, 1.1, [ creak( r, sr, 1.0, 36, 150 ), 1.2 ], [ burst( r, sr, 1.0, 'lp', 220, 0.9, 0.4, 0.2 ), 1.2 ] ) );
def( 'u_sei_swing', - 11.5, 1, ( r, sr ) => mix( sr, 0.7, [ whoosh( r, sr, 0.7, 40, 460, 0.75, 1.8 ), 2 ], [ creak( r, sr, 0.5, 90, 60 ), 0.3 ] ) );
def( 'u_sei_slam', - 7.5, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 2.0, [ thump( sr, 1.6, 120, 30, 0.14, 0.4, 3 ), 1.3 ], [ wood( r, sr, 74, 0.8 ), 2 ], [ wood( r, sr, 131, 0.6 ), 1.4, 0.01 + side * 0.004 ], [ stones( r, sr, 1.6, 60 ), 0.7 ] ); add( b, reverb( b, { decay: 1.6, damp: 0.5, spread: side * 2.3 } ), 0.3 ); return b; } ) );
def( 'u_sei_bite', - 24, 1, ( r, sr ) => mix( sr, 0.45, [ burst( r, sr, 0.1, 'bp', 2100, 1.2, 0.03 ), 1.4 ], [ burst( r, sr, 0.1, 'bp', 1500, 1.2, 0.03 ), 0.8, 0.22 ] ) );

// HOUOU: bowls and sword rings
def( 'u_hou_charge', - 15, 1, ( r, sr ) => shape( bowl( r, sr, 1.6, 392, 0.9 ), ( t, x ) => Math.min( 1, t / 0.3 ) ) );
def( 'u_hou_bowl', - 13, 3, ( r, sr, v ) => bowl( r, sr, 1.5, [ 587, 659, 784 ][ v ], 0.55 ) );
def( 'u_hou_orbit', - 24, 1, ( r, sr ) => mix( sr, 1.8, [ bowl( r, sr, 1.8, 294, 0.8 ), 1 ], [ bowl( r, sr, 1.6, 440, 0.7 ), 0.6, 0.18 ] ) );
def( 'u_hou_ring', - 14, 1, ( r, sr ) => mix( sr, 1.3, ...Array.from( { length: 12 }, ( _, i ) => [ iron( r, sr, 0.7, 1800 + i * 190, 0.22 ), 0.45, i * 0.045 ] ) ) );
def( 'u_hou_sword', - 11, 4, ( r, sr ) => mix( sr, 0.8, [ whoosh( r, sr, 0.12, 2000, 8000, 0.8, 3 ), 0.7 ], [ iron( r, sr, 0.75, r.range( 1250, 1700 ), 0.26 ), 1.2, 0.07 ], [ burst( r, sr, 0.03, 'hp', 3200, 0.7, 0.006 ), 1.4, 0.07 ], [ thump( sr, 0.2, 180, 60, 0.02, 0.04, 2 ), 0.6, 0.07 ] ) );
def( 'u_hou_flick', - 12, 1, ( r, sr ) => stereo( ( side ) => mix( sr, 2.4, [ bowl( r, sr, 2.4, 523 * ( side ? 1.004 : 1 ), 1.1 ), 1.2 ], [ bowl( r, sr, 2.0, 1046, 0.6 ), 0.5 ], [ thump( sr, 0.5, 130, 45, 0.05, 0.12, 2 ), 0.9 ] ) ) );
def( 'u_hou_sheath', - 19, 1, ( r, sr ) => mix( sr, 1.0, [ shape( filter( noise( sr, 0.35, r ), 'bp', ( t ) => 5200 - 6000 * t, 6 ), bell( 0.7, 1.2 ) ), 1 ], [ iron( r, sr, 0.65, 1900, 0.2 ), 0.7, 0.32 ] ) );

// SHUEN: knife, pistol, rifle, bazooka, casings. No magic
const shell = ( r, sr, len, at, f ) => metal( sr, len - at, [ [ f, 0.6, 0.035 ], [ f * 1.62, 0.3, 0.02 ] ], r );
const action = ( r, sr, f ) => mix( sr, 0.09, [ burst( r, sr, 0.02, 'bp', f, 1.6, 0.004, 0.0001 ), 2 ], [ metal( sr, 0.08, [ [ f * 0.62, 0.5, 0.012 ], [ f * 1.3, 0.3, 0.008 ] ], r ), 1 ] );
def( 'u_shu_cock', - 17, 1, ( r, sr ) => mix( sr, 0.55, [ action( r, sr, 2600 ), 1 ], [ action( r, sr, 1900 ), 1.2, 0.24 ], [ action( r, sr, 3100 ), 0.9, 0.33 ] ) );
def( 'u_shu_draw', - 20, 1, ( r, sr ) => mix( sr, 0.35, [ shape( filter( noise( sr, 0.3, r ), 'bp', ( t ) => 2500 + 9000 * t, 5 ), bell( 0.6, 1.4 ) ), 1 ], [ iron( r, sr, 0.15, 3600, 0.04 ), 0.4, 0.18 ] ) );
def( 'u_shu_slash', - 14, 3, ( r, sr ) => mix( sr, 0.2, [ whoosh( r, sr, 0.14, 2200, r.range( 7000, 9000 ), 0.5, 4 ), 1 ], [ burst( r, sr, 0.08, 'bp', 1400, 0.9, 0.018 ), 1.2, 0.05 ] ) );
def( 'u_shu_pistol', - 9.5, 3, ( r, sr ) => gunshot( r, sr, 0.55, 0.65 ) );
def( 'u_shu_burst', - 9.5, 3, ( r, sr ) => { const s = gunshot( r, sr, 0.3, 0.55 ); return mix( sr, 0.55, [ s, 1 ], [ s, 0.95, 0.065 ], [ s, 0.9, 0.13 ], [ shell( r, sr, 0.55, 0.3, r.range( 3300, 3900 ) ), 0.16, 0.3 ] ); } );
def( 'u_shu_casings', - 24, 3, ( r, sr ) => mix( sr, 0.7, ...Array.from( { length: 6 }, ( _, i ) => { const at = 0.02 + i * 0.075 + r.range( 0, 0.03 ); return [ shell( r, sr, 0.7, at, r.range( 2900, 5200 ) ), r.range( 0.35, 1 ), at ]; } ) ) );
def( 'u_shu_bazooka', - 9, 1, ( r, sr ) => mix( sr, 1.3, [ gunshot( r, sr, 1.2, 1.7 ), 1 ], [ perc( flames( r, sr, 1.1, 2800, 30 ), 0.008, 0.28 ), 1.6, 0.02 ], [ thump( sr, 0.7, 100, 32, 0.07, 0.2, 3 ), 1.2 ] ) );
def( 'u_shu_tie', - 26, 1, ( r, sr ) => mix( sr, 0.4, [ breath( r, sr, 0.14, 2600 ), 1 ], [ breath( r, sr, 0.12, 1900 ), 0.8, 0.2 ] ) );

// ALLIN: chair wheels, keys, desk slams, reels, coins
const wheels = ( r, sr, len ) => shape( mix( sr, len, [ filter( noise( sr, len, r ), 'bp', 480, 1.8 ), 1 ], [ grains( sr, len, r, { count: Math.round( 60 * len ), f: [ 1400, 3200 ], dur: [ 0.004, 0.012 ], q: 6, fall: 0 } ), 0.8 ] ), ( t, x ) => Math.min( 1, t / 0.05 ) * Math.min( 1, ( 1 - x ) / 0.2 ) * ( 0.7 + 0.3 * Math.sin( t * 55 ) ) );
const keys = ( r, sr, len, count, to ) => mix( sr, len, ...Array.from( { length: count }, () => [ mix( sr, 0.03, [ burst( r, sr, 0.014, 'bp', r.range( 2200, 4800 ), 2, 0.0025, 0.0001 ), 2 ], [ wood( r, sr, r.range( 700, 1100 ), 0.03 ), 0.5 ] ), r.range( 0.4, 1 ), r() * to ] ) );
def( 'u_all_charge', - 14, 1, ( r, sr ) => mix( sr, 0.65, [ creak( r, sr, 0.4, 160, 240 ), 0.6 ], [ keys( r, sr, 0.65, 16, 0.5 ), 1 ] ) );
def( 'u_all_wheels', - 14, 2, ( r, sr ) => wheels( r, sr, 0.9 ) );
def( 'u_all_keyboard', - 10, 3, ( r, sr ) => mix( sr, 0.45, [ wood( r, sr, r.range( 380, 520 ), 0.25 ), 1.2 ], [ thump( sr, 0.2, 220, 90, 0.015, 0.035, 2 ), 0.8 ], [ keys( r, sr, 0.45, 14, 0.25 ), 1.2 ] ) );
def( 'u_all_keys', - 17, 1, ( r, sr ) => keys( r, sr, 1.0, 44, 0.8 ) );
def( 'u_all_machine', - 7.5, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 2.4, [ thump( sr, 1.8, 110, 30, 0.14, 0.42, 3 ), 1.3 ], [ iron( r, sr, 1.0, 230, 0.2 ), 0.9 ], [ iron( r, sr, 0.8, 540, 0.18 ), 0.6, 0.015 ], [ chime( r, sr, 2.0, [ [ 1047, 0.1 ], [ 1319, 0.2 ], [ 1568, 0.3 ], [ 2093 * ( side ? 1.004 : 1 ), 0.4 ] ], 0.4 ), 0.8 ], [ coins( r, sr, 2.2, 40, 1.4 ), 0.6 ], [ stones( r, sr, 0.8, 24 ), 0.7 ] ); add( b, reverb( b, { decay: 1.5, damp: 0.35, spread: side * 2.3 } ), 0.25 ); return b; } ) );
def( 'u_all_coins', - 13, 1, ( r, sr ) => shape( coins( r, sr, 2.0, 90, 1.7 ), ( t, x ) => Math.min( 1, ( 1 - x ) / 0.3 ) ) );

// ---- weapons: what each one sounds like through the air and on a body --------------------------

const wpnHit = ( name, rms, parts ) => def( 'hit_' + name, rms, 3, ( r, sr ) => mix( sr, 0.45, ...parts( r, sr ) ) );
const wpnSwing = ( name, rms, parts ) => def( 'swing_' + name, rms, 3, ( r, sr ) => mix( sr, 0.4, ...parts( r, sr ) ) );
wpnSwing( 'knife', - 24, ( r, sr ) => [ [ whoosh( r, sr, 0.11, 2600, r.range( 8000, 9500 ), 0.5, 4 ), 1 ] ] );
wpnHit( 'knife', - 13, ( r, sr ) => [ [ burst( r, sr, 0.1, 'bp', 2900, 1.1, 0.014 ), 1.4 ], [ metal( sr, 0.2, [ [ r.range( 5200, 6400 ), 0.3, 0.05 ] ], r ), 0.6 ], [ burst( r, sr, 0.1, 'lp', 900, 0.8, 0.02 ), 1, 0.01 ] ] );
wpnSwing( 'pistol', - 25, ( r, sr ) => [ [ whoosh( r, sr, 0.14, 500, 2200, 0.45 ), 1 ], [ metal( sr, 0.05, [ [ 2100, 0.5, 0.01 ] ], r ), 0.5 ] ] );
wpnHit( 'pistol', - 10, ( r, sr ) => [ [ gunshot( r, sr, 0.45, 0.6 ), 1 ] ] );
wpnSwing( 'butt', - 21, ( r, sr ) => [ [ whoosh( r, sr, 0.24, 160, 1300, 0.5 ), 1 ], [ metal( sr, 0.05, [ [ 900, 0.5, 0.012 ] ], r ), 0.4, 0.05 ] ] );
wpnHit( 'butt', - 11, ( r, sr ) => [ [ wood( r, sr, r.range( 170, 230 ), 0.25 ), 1.5 ], [ metal( sr, 0.2, [ [ 760, 0.5, 0.035 ], [ 1630, 0.3, 0.025 ] ], r ), 0.7 ], [ thump( sr, 0.25, 160, 60, 0.02, 0.05, 2.4 ), 0.8 ] ] );
wpnSwing( 'club', - 18, ( r, sr ) => [ [ whoosh( r, sr, 0.4, 70, r.range( 480, 620 ), 0.6, 2 ), 1.4 ] ] );
wpnHit( 'club', - 9.5, ( r, sr ) => [ [ thump( sr, 0.4, 120, 40, 0.035, 0.11, 3 ), 1.2 ], [ wood( r, sr, r.range( 90, 120 ), 0.3 ), 1.3 ], [ metal( sr, 0.35, [ [ 310, 0.5, 0.08 ], [ 780, 0.3, 0.05 ] ], r ), 0.6 ] ] );
wpnSwing( 'maul', - 18, ( r, sr ) => [ [ whoosh( r, sr, 0.4, 50, r.range( 320, 420 ), 0.6, 2 ), 1.6 ], [ stones( r, sr, 0.3, 10 ), 0.35 ] ] );
wpnHit( 'maul', - 9, ( r, sr ) => [ [ rock( r, sr, 0.45, r.range( 0.85, 1 ) ), 1 ] ] );
wpnHit( 'stone', - 12, ( r, sr ) => [ [ thump( sr, 0.25, 170, 60, 0.02, 0.05, 2.4 ), 1 ], [ stones( r, sr, 0.3, 16, 0, 0.12 ), 1.3 ], [ burst( r, sr, 0.04, 'bp', 1100, 0.9, 0.009 ), 1.4 ] ] );
wpnHit( 'staff', - 11, ( r, sr ) => [ [ wood( r, sr, r.range( 260, 340 ), 0.3 ), 1.7 ], [ metal( sr, 0.25, [ [ 1318, 0.25, 0.06 ] ], r ), 0.5 ], [ burst( r, sr, 0.03, 'hp', 2600, 0.7, 0.005 ), 1 ] ] );
wpnHit( 'naginata', - 11, ( r, sr ) => [ [ blade( r, sr, 0.4, r.range( 3000, 3600 ) ), 1.5 ], [ burst( r, sr, 0.14, 'bp', 1600, 0.8, 0.025 ), 1.4, 0.01 ], [ thump( sr, 0.2, 150, 60, 0.02, 0.04 ), 0.6 ] ] );
wpnHit( 'shaft', - 12, ( r, sr ) => [ [ wood( r, sr, r.range( 210, 270 ), 0.25 ), 1.5 ], [ thump( sr, 0.2, 170, 70, 0.015, 0.035 ), 0.8 ] ] );
wpnHit( 'fan', - 13, ( r, sr ) => [ [ burst( r, sr, 0.04, 'bp', 2300, 1.3, 0.008, 0.0001 ), 2.2 ], [ burst( r, sr, 0.09, 'bp', 1100, 1, 0.022 ), 1, 0.006 ], [ metal( sr, 0.2, [ [ r.range( 2600, 3200 ), 0.25, 0.04 ] ], r ), 0.5 ] ] );
wpnSwing( 'blade', - 22, ( r, sr ) => [ [ whoosh( r, sr, 0.16, 1500, r.range( 6500, 7800 ), 0.5, 3.5 ), 1 ], [ flutter( r, sr, 0.2, 26, 2400 ), 0.5 ] ] );
wpnHit( 'blade', - 12, ( r, sr ) => [ [ blade( r, sr, 0.3, r.range( 4200, 5200 ) ), 1.4 ], [ burst( r, sr, 0.09, 'bp', 2000, 0.9, 0.016 ), 1.2 ] ] );
wpnSwing( 'jian', - 23, ( r, sr ) => [ [ whoosh( r, sr, 0.24, 1200, 5200, 0.55, 5 ), 1 ], [ metal( sr, 0.35, [ [ r.range( 2349, 2500 ), 0.25, 0.14 ] ], r ), 0.5, 0.06 ] ] );
wpnHit( 'jian', - 12, ( r, sr ) => [ [ iron( r, sr, 0.45, r.range( 1760, 2090 ), 0.12 ), 1 ], [ chime( r, sr, 0.4, [ [ 3136, 0 ] ], 0.1 ), 0.4 ], [ burst( r, sr, 0.05, 'bp', 2400, 1, 0.01 ), 1.6 ] ] );
wpnSwing( 'vajra', - 21, ( r, sr ) => [ [ whoosh( r, sr, 0.25, 300, 2600, 0.5 ), 1 ], [ perc( arcs( r, sr, 0.3, 26 ), 0.001, 0.09 ), 0.8 ] ] );
wpnHit( 'vajra', - 10, ( r, sr ) => [ [ iron( r, sr, 0.45, r.range( 640, 720 ), 0.1 ), 1.1 ], [ perc( arcs( r, sr, 0.4, 50 ), 0.001, 0.08 ), 1.4 ], [ thump( sr, 0.3, 200, 60, 0.02, 0.06, 2.6 ), 1 ] ] );
wpnSwing( 'keyboard', - 22, ( r, sr ) => [ [ whoosh( r, sr, 0.22, 300, 2000, 0.45 ), 1 ], [ keys( r, sr, 0.25, 4, 0.18 ), 0.35 ] ] );
wpnHit( 'keyboard', - 11, ( r, sr ) => [ [ wood( r, sr, r.range( 420, 560 ), 0.2 ), 1.4 ], [ keys( r, sr, 0.4, 12, 0.22 ), 1.3 ], [ thump( sr, 0.15, 240, 100, 0.012, 0.03 ), 0.7 ] ] );
wpnSwing( 'chair', - 19, ( r, sr ) => [ [ whoosh( r, sr, 0.36, 110, 800, 0.55, 2 ), 1.2 ], [ wheels( r, sr, 0.3 ), 0.25 ] ] );
wpnHit( 'chair', - 9.5, ( r, sr ) => [ [ thump( sr, 0.4, 140, 50, 0.03, 0.09, 3 ), 1 ], [ wood( r, sr, r.range( 140, 180 ), 0.3 ), 1.4 ], [ metal( sr, 0.4, [ [ 520, 0.5, 0.09 ], [ 1240, 0.35, 0.05 ] ], r ), 0.8 ], [ grains( sr, 0.4, r, { count: 16, to: 0.2, f: [ 800, 3000 ], q: 5 } ), 0.6 ] ] );

// ---- the map that breaks ----------------------------------------------------------------------

const splinters = ( r, sr, len, count, to ) => grains( sr, len, r, { count, to, f: [ 500, 2600 ], dur: [ 0.006, 0.02 ], q: 4, curve: 1.6, fall: 1.4 } );
def( 'brk_stone', - 14, 4, ( r, sr ) => rock( r, sr, 0.6, r.range( 0.9, 1.3 ) ) );
def( 'brk_wood', - 14, 3, ( r, sr ) => mix( sr, 0.7, [ burst( r, sr, 0.04, 'bp', 1400, 0.8, 0.009, 0.0001 ), 2.4 ], [ wood( r, sr, r.range( 110, 180 ), 0.4 ), 1.4 ], [ splinters( r, sr, 0.6, 40, 0.35 ), 1.2, 0.01 ], [ thump( sr, 0.3, 130, 55, 0.03, 0.07 ), 0.8 ] ) );
def( 'brk_glass', - 15, 3, ( r, sr ) => mix( sr, 0.7, [ burst( r, sr, 0.04, 'hp', 3500, 0.7, 0.008, 0.0001 ), 2 ], [ perc( iceGrains( r, sr, 0.6, 70, 0.3 ), 0.001, 0.2 ), 1.6 ], [ chime( r, sr, 0.5, [ [ r.range( 2600, 3200 ), 0 ], [ r.range( 4200, 5200 ), 0.02 ] ], 0.08 ), 0.8 ], [ wood( r, sr, 260, 0.2 ), 0.6 ] ) );
def( 'brk_crystal', - 15, 3, ( r, sr ) => mix( sr, 1.2, [ burst( r, sr, 0.05, 'hp', 2600, 0.7, 0.01, 0.0001 ), 1.8 ], [ chime( r, sr, 1.2, [ [ r.range( 1300, 1500 ), 0 ], [ r.range( 1900, 2200 ), 0.02 ], [ r.range( 3100, 3600 ), 0.05 ] ], 0.35 ), 1.2 ], [ iceGrains( r, sr, 0.8, 40, 0.5 ), 0.8 ] ) );
def( 'lnd_stone', - 21, 4, ( r, sr ) => mix( sr, 0.3, [ thump( sr, 0.2, r.range( 120, 160 ), 55, 0.02, 0.045, 2 ), 1 ], [ stones( r, sr, 0.3, 10, 0, 0.12 ), 1 ] ) );
def( 'lnd_wood', - 22, 3, ( r, sr ) => mix( sr, 0.3, [ wood( r, sr, r.range( 160, 320 ), 0.25 ), 1.3 ], [ wood( r, sr, r.range( 200, 400 ), 0.15 ), 0.6, r.range( 0.05, 0.11 ) ] ) );
def( 'lnd_glass', - 24, 3, ( r, sr ) => mix( sr, 0.35, [ iceGrains( r, sr, 0.3, 22, 0.14 ), 1 ], [ chime( r, sr, 0.3, [ [ r.range( 3000, 4600 ), 0 ] ], 0.04 ), 0.6 ] ) );
def( 'lnd_crystal', - 23, 3, ( r, sr ) => mix( sr, 0.5, [ chime( r, sr, 0.5, [ [ r.range( 1500, 2600 ), 0 ] ], 0.12 ), 1 ], [ thump( sr, 0.1, 200, 90, 0.01, 0.02 ), 0.5 ] ) );
def( 'u_ember', - 34, 1, ( r, sr ) => loopify( mix( sr, 3.4, [ grains( sr, 3.4, r, { count: 46, f: [ 900, 5000 ], dur: [ 0.002, 0.01 ], q: 3, fall: 0 } ), 1 ], [ filter( noise( sr, 3.4, r ), 'lp', 240 ), 0.18 ] ), 0.4 ), { loop: true } );

// ---- the double ultimate and the second arena ---------------------------------------------------

def( 'dual_start', - 9, 1, ( r, sr ) => stereo( ( side ) => mix( sr, 1.6, [ taikoHit( r, sr, 1.2, 46, 0.34 ), 1.2 ], [ taikoHit( r, sr, 0.9, 61, 0.25 ), 1, 0.14 ], [ gong( r, sr, 1.5, 82 * ( side ? 1.006 : 1 ), 0.8 ), 0.8 ], [ whoosh( r, sr, 0.8, 100, 2400, 0.8, 1.4 ), 0.7 ] ) ) );
def( 'dual_meet', - 8, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 1.4, [ thump( sr, 1.1, 150, 34, 0.09, 0.25, 3 ), 1.2 ], [ burst( r, sr, 0.07, 'hp', 1600, 0.7, 0.014, 0.0001 ), 2.6 ], [ iron( r, sr, 1.0, 330 * ( side ? 1.007 : 1 ), 0.3 ), 0.8 ], [ perc( arcs( r, sr, 0.8, 80 ), 0.001, 0.2 ), 1 ], [ perc( flames( r, sr, 0.9, 1500, 40 ), 0.003, 0.25 ), 1 ] ); add( b, reverb( b, { decay: 1.4, damp: 0.4, spread: side * 2.4 } ), 0.3 ); return b; } ) );
def( 'dual_press', - 13, 1, ( r, sr ) => {

	const L = 2.4, b = buf( sr, L ), n = noise( sr, L + 0.3, r );
	for ( const [ hz, g, t ] of [ [ 55, 0.5, 4 ], [ 58, 0.45, 4 ], [ 82.5, 0.35, 8 ], [ 165, 0.2, 12 ], [ 247, 0.1, 16 ] ] ) { const w = periodic( t / L, L ) * Math.PI * 2; add( b, shape( osc( sr, L, periodic( hz, L ), 'saw' ), ( s ) => 0.65 + 0.35 * Math.sin( w * s ) ), g ); }
	add( b, loopify( filter( n, 'bp', 1900, 1.4 ), 0.3 ), 0.5 );
	const two = new Float32Array( b.length * 2 ); two.sr = sr; two.set( b ); two.set( b, b.length );
	filter( two, 'lp', 2600 ); b.set( two.subarray( b.length ) );
	return b;

}, { loop: true } );
def( 'dual_result', - 9, 1, ( r, sr ) => mix( sr, 1.2, [ thump( sr, 1.0, 170, 36, 0.09, 0.24, 3 ), 1.2 ], [ burst( r, sr, 0.9, 'lp', ( t ) => 300 + 6000 * Math.exp( - t / 0.12 ), 0.8, 0.2, 0.001 ), 2 ], [ iron( r, sr, 0.9, 440, 0.22 ), 0.5 ] ) );
def( 'glass_sky', - 8, 1, ( r, sr ) => stereo( ( side ) => {

	// cracks that run further and faster, then the whole pane gives way
	const b = buf( sr, 2.6 );
	let at = 0, gap = 0.17;
	for ( let i = 0; i < 16; i ++ ) {

		add( b, burst( r, sr, 0.05, 'hp', r.range( 1800, 4200 ), 0.8, 0.008, 0.0001 ), 1.2 + i * 0.1, at + side * 0.006 * ( i & 1 ) );
		add( b, chime( r, sr, 0.3, [ [ r.range( 1600, 5200 ), 0 ] ], 0.06 ), 0.7, at );
		add( b, iceGrains( r, sr, 0.18, 14 ), 0.7, at + 0.01 );
		at += gap * r.range( 0.6, 1.1 ); gap *= 0.86;

	}

	const give = Math.min( at, 1.15 );
	add( b, burst( r, sr, 0.1, 'hp', 1200, 0.7, 0.025, 0.0001 ), 3, give );
	add( b, perc( iceGrains( r, sr, 1.4, 420, 1.0 ), 0.001, 0.45 ), 2.2, give );
	add( b, thump( sr, 1.3, 120, 30, 0.14, 0.35, 3 ), 1.3, give );
	add( b, reverb( b, { decay: 1.8, damp: 0.2, spread: side * 2.8 } ), 0.3 );
	return b;

} ) );
def( 'fall_wind', - 16, 1, ( r, sr ) => {

	const L = 2.0, X = 0.3, a = filter( noise( sr, L + X, r ), 'bp', 700, 0.9 ), w = filter( noise( sr, L + X, r ), 'lp', 11 ), hi = filter( noise( sr, L + X, r ), 'bp', 2300, 3 );
	for ( let i = 0; i < a.length; i ++ ) a[ i ] = a[ i ] * Math.max( 0.3, 1 + w[ i ] * 16 ) + hi[ i ] * 0.25;
	return loopify( a, X );

}, { loop: true } );
def( 'dual_land', - 8, 1, ( r, sr ) => stereo( ( side ) => { const b = mix( sr, 1.8, [ thump( sr, 1.4, 110, 30, 0.12, 0.34, 3 ), 1.3 ], [ stones( r, sr, 1.5, 60 ), 0.9, side * 0.012 ], [ iceGrains( r, sr, 0.8, 80, 0.5 ), 0.6 ], [ burst( r, sr, 0.5, 'lp', 1400, 0.7, 0.1 ), 1.2 ] ); add( b, reverb( b, { decay: 2.6, damp: 0.5, spread: side * 3 } ), 0.4 ); return b; } ) );
// THE HOLLOW: deep, wide, magma far below
def( 'amb_hollow', - 23, 1, ( r, sr ) => stereo( ( side ) => {

	const L = 14, b = buf( sr, L );
	for ( const [ hz, g, t ] of [ [ 36.7, 0.7, 1 ], [ 55, 0.35, 2 ], [ 73.4, 0.2, 3 ], [ 110.5, 0.08, 5 ], [ 440, 0.012, 2 ], [ 659, 0.008, 3 ] ] ) { const w = periodic( t / L, L ) * Math.PI * 2; add( b, shape( osc( sr, L, periodic( hz + side * 0.14, L ) ), ( s ) => 0.6 + 0.4 * Math.sin( w * s + side * 1.7 ) ), g ); }
	add( b, loopify( filter( noise( sr, L + 1, r ), 'bp', 240, 0.8 ), 1 ), 0.22 );
	return b;

} ), { loop: true, sr: LOW_SR } );
def( 'amb_magma', - 27, 1, ( r, sr ) => {

	const L = 9, b = buf( sr, L + 1 );
	add( b, filter( noise( sr, L + 1, r ), 'lp', 130 ), 2.4 );
	for ( let i = 0; i < 40; i ++ ) { const f = r.range( 70, 210 ); add( b, shape( sweep( sr, 0.22, f, f * r.range( 1.5, 2.4 ), 0.06 ), ( t, x ) => Math.sin( Math.PI * x ) ), r.range( 0.15, 0.6 ), r.range( 0, L ) ); }
	add( b, grains( sr, L + 1, r, { count: 50, f: [ 800, 3000 ], dur: [ 0.002, 0.012 ], q: 3, fall: 0 } ), 0.25 );
	return loopify( b, 1 );

}, { loop: true, sr: LOW_SR } );

// ---- music: the web version's sequencer, rendered to stems of one 64 bar form ----------------

const ROOTS = { A: [ 0, 0, - 4, - 5, 0, 0, 3, 2 ], B: [ - 4, - 4, - 5, - 5, 3, 3, 2, - 5 ], K: [ 0, 0, 0, 0, - 4, - 4, - 5, - 5 ] };
const M1 = [ [ 0, 12, 3 ], [ 3, 14, 1 ], [ 4, 15, 4 ], [ 10, 14, 2 ], [ 12, 12, 4 ], [ 16, 8, 3 ], [ 19, 7, 7 ], [ 28, 3, 2 ], [ 30, 2, 2 ] ];
const M2 = [ [ 0, 7, 2 ], [ 2, 8, 2 ], [ 4, 12, 4 ], [ 8, 8, 2 ], [ 10, 7, 2 ], [ 12, 3, 4 ], [ 16, 2, 6 ], [ 24, 0, 8 ] ];
const M3 = [ [ 0, 7, 6 ], [ 6, 8, 2 ], [ 8, 7, 4 ], [ 12, 3, 4 ], [ 16, 2, 6 ], [ 22, 3, 2 ], [ 24, 0, 8 ] ];
const FORM = [
	{ roots: ROOTS.A, lead: [ [ 4, M1, 'koto' ] ] },
	{ roots: ROOTS.A, lead: [ [ 0, M1, 'koto' ], [ 4, M2, 'koto' ] ] },
	{ roots: ROOTS.B, lead: [ [ 0, M3, 'flute' ], [ 4, M3, 'flute' ] ] },
	{ roots: ROOTS.A, lead: [ [ 2, M2, 'koto' ], [ 6, M1, 'koto' ] ] },
	{ roots: ROOTS.K, lead: [ [ 4, M3, 'flute' ] ], breakdown: true },
	{ roots: ROOTS.A, lead: [ [ 0, M1, 'koto' ], [ 6, M2, 'koto' ] ] },
	{ roots: ROOTS.B, lead: [ [ 2, M1, 'koto' ], [ 4, M3, 'flute' ] ] },
	{ roots: ROOTS.K, lead: [], breakdown: true }
];
const P = {
	odaiko: [ 'X.....x...X.....', 'X..x..x...X..x..', 'X.....x.x.X...x.' ],
	chu: [ '....x.......x...', '....x..x....x.x.', '....x.......xxxx' ],
	shime: 'x.oox.oox.oox.ox', ka: '..x...x...x...x.', kane: '....x.......x..x',
	bass: [ 'x.x..x.xx.x..x.x', 'x.xx.x.xx.xx.xox' ], fill: '........x.x.xxxx'
};
const VEL = { X: 1, x: 0.75, o: 0.42 };
const BARS = 64, STEPS = BARS * 16, STEP_N = Math.round( STEP * SR ), LOOP_N = STEPS * STEP_N;
export const STEMS = [ 'drumA', 'drumB', 'drumC', 'drumD', 'perc', 'accent', 'osti', 'bassA', 'bassB', 'bassC', 'lead', 'double', 'pad' ];

function renderMusic() {

	const samples = new Map();
	for ( let i = 0; i < INSTRUMENT_COUNT; i ++ ) { const s = renderInstrument( i ); samples.set( s.name, s.chans[ 0 ] ); }
	const stems = Object.fromEntries( STEMS.map( ( n ) => [ n, [ new Float32Array( LOOP_N ), new Float32Array( LOOP_N ) ] ] ) );
	const random = rng( 20260 );
	// a note that runs past the end lands on the start: the loop has no seam
	function note( name, stem, at, vel, semi = 0, pan = 0, len = 0 ) {

		const src = samples.get( name ), rate = Math.pow( 2, semi / 12 ), [ L, R ] = stems[ stem ];
		const gl = Math.cos( ( pan + 1 ) * Math.PI / 4 ) * vel, gr = Math.sin( ( pan + 1 ) * Math.PI / 4 ) * vel;
		let n = Math.floor( ( src.length - 1 ) / rate );
		if ( len ) n = Math.min( n, Math.round( ( len + 0.3 ) * SR ) );
		const off = len ? Math.round( len * SR ) : Infinity, fade = Math.exp( - 1 / ( 0.05 * SR ) );
		let env = 1;
		for ( let i = 0; i < n; i ++ ) {

			const p = i * rate, k = p | 0, v = src[ k ] + ( src[ k + 1 ] - src[ k ] ) * ( p - k );
			if ( i > off ) env *= fade;
			const d = ( at + i ) % LOOP_N;
			L[ d ] += v * gl * env; R[ d ] += v * gr * env;

		}

	}

	for ( let s = 0; s < STEPS; s ++ ) {

		const bar = Math.floor( s / 16 ), i = s % 16, sec = Math.floor( bar / 8 ), b = bar % 8, form = FORM[ sec % FORM.length ];
		const vary = ( b + sec ) % 3, t = s * STEP_N;
		const hum = () => 1 + ( random() - 0.5 ) * 0.16;
		const hit = ( pattern, name, stem, gain, pan = 0 ) => { const v = VEL[ pattern[ i ] ]; if ( v ) note( name, stem, t, v * gain * hum(), 0, pan ); };
		const root = form.roots[ b ];
		for ( let level = 0; level < 4; level ++ ) {

			const drum = [ 'drumA', 'drumB', 'drumC', 'drumD' ][ level ];
			const breakdown = form.breakdown && level < 3;
			const fill = b === 7 && i >= 8 && ! breakdown;
			if ( breakdown ) hit( 'X.........x.....', 'odaiko', drum, 0.9 );
			else {

				hit( P.odaiko[ level >= 2 ? vary : vary % 2 ], 'odaiko', drum, 1 );
				if ( level >= 1 ) hit( fill ? P.fill : P.chu[ vary ], 'chu', drum, 0.85, - 0.2 );

			}

		}

		hit( P.shime, 'shime', 'perc', form.breakdown ? 0.4 : 0.75, 0.3 );
		hit( P.ka, 'ka', 'perc', 0.7, - 0.4 );
		hit( P.kane, 'kane', 'accent', 0.55, 0.45 );
		if ( b === 0 && i === 0 ) note( 'crash', 'accent', t, 0.7, 0, - 0.15 );
		const seq = [ 0, 2, 3, 2, 7, 8, 7, 3 ];
		note( 'koto', 'osti', t, i % 4 === 0 ? 0.5 : 0.3, seq[ i % 8 ] + ( root === 0 ? 0 : 12 ), i % 2 ? 0.55 : - 0.55, STEP * 0.9 );
		for ( const [ stem, pat, breakdown ] of [ [ 'bassA', 0, form.breakdown ], [ 'bassB', 1, form.breakdown ], [ 'bassC', 1, false ] ] ) {

			if ( breakdown ) { if ( i === 0 ) note( 'bass', stem, t, 0.8, root ); continue; }
			const c = P.bass[ pat ][ i ];
			if ( c !== '.' ) note( 'bass', stem, t, c === 'o' ? 0.6 : i % 4 === 0 ? 0.95 : 0.7, root + ( i === 14 && b % 2 ? 12 : 0 ), 0, STEP * 1.7 );

		}

		for ( const [ first, motif, inst ] of form.lead ) {

			const at = ( b - first ) * 16 + i;
			if ( at < 0 || at >= 32 ) continue;
			for ( const [ ms, semi, len ] of motif ) {

				if ( ms !== at ) continue;
				const flute = inst === 'flute';
				note( inst, 'lead', t, 0.8 * hum(), flute ? semi - 12 : semi, flute ? - 0.15 : 0.18, flute ? len * STEP : 0 );
				note( 'koto', 'double', t + Math.round( 0.012 * SR ), 0.32, semi + ( flute ? 0 : - 12 ), - 0.3 );

			}

		}

	}

	const pad = samples.get( 'pad' );
	for ( let i = 0; i < LOOP_N; i ++ ) stems.pad[ 0 ][ i ] = stems.pad[ 1 ][ i ] = pad[ i % pad.length ] * Math.SQRT1_2;
	return stems;

}

// ---- writing ----------------------------------------------------------------------------------

function wav( chans, sr ) {

	const n = chans[ 0 ].length, c = chans.length, out = Buffer.alloc( 44 + n * c * 2 );
	out.write( 'RIFF', 0 ); out.writeUInt32LE( 36 + n * c * 2, 4 ); out.write( 'WAVEfmt ', 8 ); out.writeUInt32LE( 16, 16 ); out.writeUInt16LE( 1, 20 ); out.writeUInt16LE( c, 22 );
	out.writeUInt32LE( sr, 24 ); out.writeUInt32LE( sr * c * 2, 28 ); out.writeUInt16LE( c * 2, 32 ); out.writeUInt16LE( 16, 34 ); out.write( 'data', 36 ); out.writeUInt32LE( n * c * 2, 40 );
	let o = 44;
	for ( let i = 0; i < n; i ++ ) for ( let k = 0; k < c; k ++ ) { out.writeInt16LE( Math.max( - 32767, Math.min( 32767, Math.round( chans[ k ][ i ] * 32767 ) ) ), o ); o += 2; }
	return out;

}

mkdirSync( OUT, { recursive: true } );
for ( const f of readdirSync( OUT ) ) if ( /\.(wav|ogg|json)$/.test( f ) ) unlinkSync( join( OUT, f ) );
const tmp = mkdtempSync( join( tmpdir(), 'ashfall-bake-' ) );
const encode = ( chans, sr, name, q ) => {

	const src = join( tmp, 'a.wav' );
	writeFileSync( src, wav( chans, sr ) );
	execFileSync( FFMPEG, [ '-y', '-loglevel', 'error', '-i', src, '-c:a', 'libvorbis', '-q:a', String( q ), join( OUT, name + '.ogg' ) ] );
	return name + '.ogg';

};

/** Rounds off what stands above the knee, so that the loudness stays and the peaks end below `ceil`. */
function soften( chans, ceil ) {

	const knee = ceil * 0.6, room = ceil - knee;
	for ( const c of chans ) for ( let i = 0; i < c.length; i ++ ) { const a = Math.abs( c[ i ] ); if ( a > knee ) c[ i ] = Math.sign( c[ i ] ) * ( knee + room * Math.tanh( ( a - knee ) / room ) ); }

}

const manifest = { sounds: {}, stems: {} };
// the web version's fire and electric sounds under the names the new fighters use
const web = { super0: 'super_raiken', super1: 'super_enma', powerup0: 'powerup_raiken', powerup1: 'powerup_enma', charge0: 'charge_raiken', charge1: 'charge_enma', shot0: 'shot_orb', shot1: 'shot_spear', explosion0: 'boom_orb', explosion1: 'boom_spear', hum0: 'hum_orb', hum1: 'hum_spear' };
const drop = new Set( [ 'zap0', 'zap1' ] );

function emit( d, name ) {

	const files = [];
	let seconds = 0;
	for ( let v = 0; v < d.variations; v ++ ) {

		let chans;
		if ( d.web ) chans = renderSound( d.web, v );
		else {

			let seed = 2166136261;
			for ( const c of name ) seed = Math.imul( seed ^ c.charCodeAt( 0 ), 16777619 );
			const out = d.make( rng( seed + v * 7919 ), d.sr, v );
			chans = finish( Array.isArray( out ) ? out : [ out ], d.rms, { loop: d.loop, fade: 0.012 } );

		}

		seconds = chans[ 0 ].length / d.sr;
		const file = name + '_' + v;
		// loops and short blows stay PCM (exact seams, no codec pre-echo on a transient); long tails are compressed
		if ( d.loop || seconds <= 0.62 ) { writeFileSync( join( OUT, file + '.wav' ), wav( chans, d.sr ) ); files.push( file + '.wav' ); }
		else {

			// the codec rebuilds a waveform that can overshoot its source: leave it room
			soften( chans, /^(beamBlast|u_tenrai_bolt|u_zet_burst)/.test( name ) ? 0.66 : 0.8 );
			files.push( encode( chans, d.sr, file, 5 ) );

		}

	}

	manifest.sounds[ name ] = { files, loop: d.loop, rms: d.rms, seconds: + seconds.toFixed( 3 ) };

}

for ( const d of DEFS ) if ( ! drop.has( d.name ) ) emit( { ...d, web: d }, web[ d.name ] ?? d.name );
for ( const d of extra ) emit( d, d.name );

const stems = renderMusic();
for ( const name of STEMS ) manifest.stems[ name ] = encode( stems[ name ], SR, 'music_' + name, 3 );
manifest.loopSamples = LOOP_N;
writeFileSync( join( OUT, 'manifest.json' ), JSON.stringify( manifest, null, '\t' ) );
rmSync( tmp, { recursive: true, force: true } );
console.log( Object.keys( manifest.sounds ).length + ' sounds, ' + STEMS.length + ' music stems' );
