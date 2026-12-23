// Generative battle music: 160 BPM, D hirajoshi (D E F A Bb). Instruments are rendered once, a sequencer places them
// with lookahead on the audio clock, so there is no loop seam anywhere. Intensity 0..3 adds layers:
// 0 title / results, 1 fight, 2 someone is low or has full meter, 3 final round.
import { rng, buf, add, noise, shape, osc, filter, sat, metal, loopify, periodic, finish } from './dsp.js';
import { pluck, taikoHit, cymbal, burst } from './bank.js';

const SR = 48000;
export const BPM = 160;
export const STEP = 60 / BPM / 4;
const D2 = 73.42, D4 = 293.66;

const INSTRUMENTS = [
	[ 'odaiko', - 14, ( r ) => taikoHit( r, SR, 0.75, 47, 0.19 ) ],
	[ 'chu', - 15, ( r ) => taikoHit( r, SR, 0.45, 82, 0.1 ) ],
	[ 'shime', - 18, ( r ) => taikoHit( r, SR, 0.2, 205, 0.032 ) ],
	[ 'ka', - 21, ( r ) => add( burst( r, SR, 0.06, 'bp', 2100, 3.5, 0.009 ), burst( r, SR, 0.03, 'bp', 4300, 4, 0.004 ), 0.6 ) ],
	[ 'kane', - 23, ( r ) => metal( SR, 0.3, [ [ 2093, 0.6, 0.07 ], [ 3301, 0.4, 0.05 ], [ 5080, 0.25, 0.03 ] ], r ) ],
	[ 'crash', - 24, ( r ) => cymbal( r, SR, 1.6, 0.45 ) ],
	[ 'bass', - 20, () => {

		const b = buf( SR, 0.34 );
		add( b, osc( SR, 0.34, D2, 'saw' ), 0.7 );
		add( b, osc( SR, 0.34, D2 * 1.006, 'square' ), 0.4 );
		add( b, osc( SR, 0.34, D2 / 2, 'sine' ), 0.5 );
		filter( b, 'lp', ( t ) => 180 + 1700 * Math.exp( - t / 0.05 ), 1.6 );
		sat( b, 3.5 );
		filter( b, 'lp', 2600 );
		return shape( b, ( t ) => Math.min( 1, t / 0.004 ) * Math.exp( - t / 0.3 ) * Math.min( 1, ( 0.34 - t ) / 0.03 ) );

	} ],
	[ 'koto', - 15, ( r ) => pluck( r, SR, 1.0, D4, 0.3, 0.6 ) ],
	// shakuhachi-like: a few harmonics, breath noise, late vibrato
	[ 'flute', - 17, ( r ) => {

		const L = 1.3, vib = ( t ) => D4 * 2 * ( 1 + 0.008 * Math.sin( t * 34 ) * Math.min( 1, Math.max( 0, ( t - 0.2 ) * 3 ) ) - 0.03 * Math.exp( - t / 0.035 ) );
		const b = osc( SR, L, vib );
		add( b, osc( SR, L, ( t ) => vib( t ) * 2 ), 0.25 );
		add( b, osc( SR, L, ( t ) => vib( t ) * 3 ), 0.12 );
		add( b, filter( noise( SR, L, r ), 'bp', D4 * 4, 3 ), 0.3 );
		return shape( b, ( t ) => Math.min( 1, t / 0.035 ) * Math.min( 1, ( L - t ) / 0.45 ) );

	} ],
	// low drone on D with its fifth, seamless
	[ 'pad', - 25, ( r ) => {

		const L = 6, b = buf( SR, L );
		for ( const [ hz, g ] of [ [ D2, 0.5 ], [ D2 * 1.5, 0.32 ], [ D2 * 2.007, 0.25 ], [ D2 * 3, 0.12 ], [ D2 * 0.5, 0.4 ] ] ) add( b, osc( SR, L, periodic( hz, L ), 'saw' ), g );
		const air = loopify( filter( noise( SR, L + 0.5, r ), 'bp', 900, 1.5 ), 0.5 );
		add( b, air, 0.25 );
		const two = new Float32Array( b.length * 2 ); two.sr = SR; two.set( b ); two.set( b, b.length );
		filter( two, 'lp', ( t ) => 520 + 240 * Math.sin( t / L * Math.PI * 4 ), 1.1 );
		b.set( two.subarray( b.length ) );
		return shape( b, ( t ) => 0.8 + 0.2 * Math.sin( t / L * Math.PI * 6 ) );

	} ]
];

export function renderInstrument( i ) {

	const [ name, rmsDb, make ] = INSTRUMENTS[ i ];
	return { name, chans: finish( [ make( rng( 77 + i * 131 ) ) ], rmsDb, { loop: name === 'pad' } ) };

}

export const INSTRUMENT_COUNT = INSTRUMENTS.length;

// ---- score ------------------------------------------------------------------------------------

const ROOTS = { A: [ 0, 0, - 4, - 5, 0, 0, 3, 2 ], B: [ - 4, - 4, - 5, - 5, 3, 3, 2, - 5 ], K: [ 0, 0, 0, 0, - 4, - 4, - 5, - 5 ] };
// [ step (two bars of 16ths), semitones above D4, length in steps ]
const M1 = [ [ 0, 12, 3 ], [ 3, 14, 1 ], [ 4, 15, 4 ], [ 10, 14, 2 ], [ 12, 12, 4 ], [ 16, 8, 3 ], [ 19, 7, 7 ], [ 28, 3, 2 ], [ 30, 2, 2 ] ];
const M2 = [ [ 0, 7, 2 ], [ 2, 8, 2 ], [ 4, 12, 4 ], [ 8, 8, 2 ], [ 10, 7, 2 ], [ 12, 3, 4 ], [ 16, 2, 6 ], [ 24, 0, 8 ] ];
const M3 = [ [ 0, 7, 6 ], [ 6, 8, 2 ], [ 8, 7, 4 ], [ 12, 3, 4 ], [ 16, 2, 6 ], [ 22, 3, 2 ], [ 24, 0, 8 ] ];
// section name, bass roots, lead phrases as [ first bar, motif, instrument ]. Rests are deliberate: the motif is absent about half the time.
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
	shime: 'x.oox.oox.oox.ox',
	ka: '..x...x...x...x.',
	kane: '....x.......x..x',
	bass: [ 'x.x..x.xx.x..x.x', 'x.xx.x.xx.xx.xox' ],
	fill: '........x.x.xxxx'
};
// layer gains per intensity: drum, perc, bass, lead, pad
export const LAYERS = { drum: [ 0.6, 0.95, 1, 1.1 ], perc: [ 0, 0.6, 0.9, 1.1 ], bass: [ 0.45, 0.95, 1, 1.1 ], lead: [ 0.6, 0.85, 1, 1.05 ], pad: [ 1, 0.55, 0.7, 1 ] };
const VEL = { X: 1, x: 0.75, o: 0.42 };

export function createMusic( ac, out, samples, random = Math.random ) {

	const groups = {}, live = new Set();
	const stats = { nodes: 0, notes: 0 };
	for ( const name in LAYERS ) { groups[ name ] = ac.createGain(); groups[ name ].gain.value = LAYERS[ name ][ 1 ]; groups[ name ].connect( out ); }
	let next = 0, step = 0, level = 1, running = false, pad = null;

	function note( name, group, t, vel, semi = 0, pan = 0, len = 0 ) {

		const buffer = samples.get( name );
		if ( ! buffer ) return;
		const src = ac.createBufferSource(), g = ac.createGain(), p = ac.createStereoPanner();
		src.buffer = buffer;
		src.playbackRate.value = Math.pow( 2, semi / 12 );
		g.gain.value = vel;
		p.pan.value = pan;
		src.connect( g ); g.connect( p ); p.connect( groups[ group ] );
		src.start( t );
		if ( len ) { g.gain.setValueAtTime( vel, t + len ); g.gain.setTargetAtTime( 0, t + len, 0.05 ); src.stop( t + len + 0.3 ); }
		const item = { src, nodes: [ src, g, p ] };
		live.add( item ); stats.nodes += 3; stats.notes ++;
		src.onended = () => { live.delete( item ); for ( const n of item.nodes ) n.disconnect(); stats.nodes -= 3; };

	}

	function play( s, t ) {

		const bar = Math.floor( s / 16 ), i = s % 16, sec = Math.floor( bar / 8 ), b = bar % 8, form = FORM[ sec % FORM.length ];
		// later passes through the form pick different drum variations
		const vary = ( b + sec + Math.floor( sec / FORM.length ) ) % 3;
		const breakdown = form.breakdown && level < 3;
		const hum = () => 1 + ( random() - 0.5 ) * 0.16;
		const hit = ( pattern, name, group, gain, pan = 0, semi = 0 ) => {

			const v = VEL[ pattern[ i ] ];
			if ( v ) note( name, group, t, v * gain * hum(), semi, pan );

		};

		const fill = b === 7 && i >= 8 && ! breakdown;
		if ( breakdown ) hit( 'X.........x.....', 'odaiko', 'drum', 0.9 );
		else {

			hit( P.odaiko[ level >= 2 ? vary : vary % 2 ], 'odaiko', 'drum', 1 );
			if ( level >= 1 ) hit( fill ? P.fill : P.chu[ vary ], 'chu', 'drum', 0.85, - 0.2 );

		}

		if ( level >= 1 ) {

			hit( P.shime, 'shime', 'perc', breakdown ? 0.4 : 0.75, 0.3 );
			hit( P.ka, 'ka', 'perc', 0.7, - 0.4 );

		}

		if ( level >= 2 ) {

			hit( P.kane, 'kane', 'perc', 0.55, 0.45 );
			if ( b === 0 && i === 0 ) note( 'crash', 'perc', t, 0.7, 0, - 0.15 );

		}

		if ( level >= 3 && ! breakdown ) {

			// driving ostinato: the scale's two half steps chasing each other
			const seq = [ 0, 2, 3, 2, 7, 8, 7, 3 ];
			note( 'koto', 'perc', t, ( i % 4 === 0 ? 0.5 : 0.3 ), seq[ i % 8 ] + ( form.roots[ b ] === 0 ? 0 : 12 ), i % 2 ? 0.55 : - 0.55, STEP * 0.9 );

		}

		const root = form.roots[ b ];
		if ( breakdown ) { if ( i === 0 ) note( 'bass', 'bass', t, 0.8, root ); } else {

			const c = P.bass[ level >= 2 ? 1 : 0 ][ i ];
			if ( c !== '.' ) note( 'bass', 'bass', t, c === 'o' ? 0.6 : i % 4 === 0 ? 0.95 : 0.7, root + ( i === 14 && b % 2 ? 12 : 0 ), 0, STEP * 1.7 );

		}

		for ( const [ first, motif, inst ] of form.lead ) {

			const at = ( b - first ) * 16 + i;
			if ( at < 0 || at >= 32 ) continue;
			for ( const [ ms, semi, len ] of motif ) {

				if ( ms !== at ) continue;
				const flute = inst === 'flute';
				note( inst, 'lead', t, 0.8 * hum(), flute ? semi - 12 : semi, flute ? - 0.15 : 0.18, flute ? len * STEP : 0 );
				if ( level >= 2 ) note( 'koto', 'lead', t + 0.012, 0.32, semi + ( flute ? 0 : - 12 ), - 0.3 );

			}

		}

	}

	return {
		stats,
		get running() { return running; },
		get level() { return level; },

		start( t ) {

			if ( running ) return;
			running = true; next = t; step = 0;
			if ( samples.get( 'pad' ) && ! pad ) {

				pad = ac.createBufferSource(); pad.buffer = samples.get( 'pad' ); pad.loop = true;
				pad.connect( groups.pad ); pad.start( t ); stats.nodes ++;

			}

		},

		stop() {

			running = false;
			for ( const n of live ) try { n.src.stop(); } catch { /* not started */ }
			if ( pad ) { pad.stop(); pad.disconnect(); pad = null; stats.nodes --; }

		},

		/** Schedules every note that starts before `until`. Safe to call as often as you like. */
		pump( until ) {

			if ( ! running ) return;
			// after a stall (hidden tab, breakpoint) skip ahead on the grid instead of firing a burst of late notes
			const behind = ac.currentTime - next;
			if ( behind > STEP * 2 ) { const skip = Math.ceil( behind / STEP ); step += skip; next += skip * STEP; }
			while ( next < until ) {

				play( step, next );
				step ++; next += STEP;

			}

		},

		setLevel( l, t = ac.currentTime ) {

			if ( l === level ) return;
			level = l;
			for ( const name in LAYERS ) groups[ name ].gain.setTargetAtTime( LAYERS[ name ][ l ], t, 0.4 );

		},

		/** Jumps to a bar (used by the measurements to audition any section). */
		seek( bar ) { step = bar * 16; }
	};

}
