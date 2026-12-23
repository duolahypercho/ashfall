// The mix graph, voice pool and loop manager. Everything takes an explicit context time, so the same code drives the
// live AudioContext and the OfflineAudioContext the measurements use.
//
//   world voices -> worldIn ─┐
//   reverb send -> canyon ───┴-> slow-mo low-pass -> world (pause) ─┐
//   ambience -> ambDuck ────────────────────────────────────────────┼-> sfx volume ─┐
//   stingers / UI -> uiIn ──────────────────────────────────────────┘               ├-> hush -> glue comp -> trim -> ceiling -> master
//   music -> focus low-pass -> focus gain -> duck -> music volume ──────────────────┘

export const MAX_VOICES = 36;
export const CEILING = 0.88; // -1.1 dBFS: the final shaper cannot output anything above this
const SLOW_OPEN = 20000;

/** Outdoor canyon impulse: a few hard slaps off the caldera walls over a thin diffuse tail. */
function canyonIR( ac ) {

	const sr = ac.sampleRate, len = Math.round( sr * 1.5 ), ir = ac.createBuffer( 2, len, sr );
	let s = 0x1234;
	const r = () => { s = ( s * 16807 ) % 2147483647; return s / 1073741823.5 - 1; };
	for ( let c = 0; c < 2; c ++ ) {

		const d = ir.getChannelData( c );
		let lp = 0;
		for ( let i = Math.round( sr * 0.02 ); i < len; i ++ ) {

			const t = i / sr;
			lp += ( r() - lp ) * ( 0.55 * Math.exp( - t * 1.6 ) + 0.08 );
			d[ i ] = lp * Math.exp( - t / 0.34 ) * 0.35;

		}

		for ( const [ at, g ] of [ [ 0.071, 0.8 ], [ 0.137, 0.55 ], [ 0.233, 0.4 ], [ 0.39, 0.22 ] ] ) {

			const o = Math.round( sr * ( at + c * 0.006 ) );
			let v = 0;
			for ( let i = 0; i < sr * 0.012; i ++ ) { v += ( r() - v ) * 0.5; d[ o + i ] += v * g * Math.exp( - i / ( sr * 0.003 ) ); }

		}

	}

	return ir;

}

/** Linear up to 0.55, then a tanh knee that ends below CEILING. The input is halved first, so the curve covers +6 dB of overs. */
function ceilingCurve() {

	const n = 4097, curve = new Float32Array( n ), knee = 0.55, room = CEILING - knee;
	for ( let i = 0; i < n; i ++ ) {

		const x = ( i / ( n - 1 ) * 2 - 1 ) * 2, a = Math.abs( x );
		curve[ i ] = Math.sign( x ) * ( a <= knee ? a : knee + room * Math.tanh( ( a - knee ) / room ) );

	}

	return curve;

}

export function createMix( ac ) {

	const gain = ( value, to ) => { const g = ac.createGain(); g.gain.value = value; if ( to ) g.connect( to ); return g; };
	const lowpass = ( f, to ) => { const n = ac.createBiquadFilter(); n.type = 'lowpass'; n.frequency.value = f; n.Q.value = 0.5; n.connect( to ); return n; };

	const master = gain( 1, ac.destination );
	const clip = ac.createWaveShaper(); clip.curve = ceilingCurve(); clip.connect( master );
	const trim = gain( 0.5 * 0.76, clip ); // 0.5: shaper headroom. 0.76: takes back the compressor's automatic make-up gain
	const comp = ac.createDynamicsCompressor();
	comp.threshold.value = - 9; comp.knee.value = 8; comp.ratio.value = 4; comp.attack.value = 0.004; comp.release.value = 0.18;
	comp.connect( trim );
	const hushGain = gain( 1, comp );

	const sfxVol = gain( 1, hushGain );
	const world = gain( 1, sfxVol );
	const slowLP = lowpass( SLOW_OPEN, world );
	const worldIn = gain( 1, slowLP );
	const uiIn = gain( 1, sfxVol );
	const verbReturn = gain( 0.9, slowLP );
	const verb = ac.createConvolver(); verb.buffer = canyonIR( ac ); verb.connect( verbReturn );
	const send = gain( 1, verb );
	const ambDuck = gain( 1, sfxVol );

	const musicVol = gain( 0.7, hushGain );
	const musicDuck = gain( 1, musicVol );
	const musicFocus = gain( 1, musicDuck );
	const musicLP = lowpass( SLOW_OPEN, musicFocus );
	const musicIn = gain( 1, musicLP );

	// a deeper duck in progress is never made shallower by a later, weaker one
	const ducks = [ { p: musicDuck.gain, depth: 1, until: 0 }, { p: ambDuck.gain, depth: 1, until: 0 } ];
	const hold = ( p, t ) => { if ( p.cancelAndHoldAtTime ) p.cancelAndHoldAtTime( t ); else p.cancelScheduledValues( t ); };

	return {
		ac, master, worldIn, uiIn, send, musicIn, ambDuck, sfxVol, musicVol, world, slowLP, musicLP, musicFocus,

		/** Sidechain: pull music and ambience down to `depth`, stay for `len` seconds, recover with time constant `rel`. */
		duck( t, depth, len, rel = 0.18 ) {

			for ( const d of ducks ) {

				if ( t < d.until && depth > d.depth ) continue;
				d.depth = depth; d.until = t + len;
				hold( d.p, t );
				d.p.setTargetAtTime( depth, t, 0.01 );
				d.p.setTargetAtTime( 1, t + len, rel );

			}

		},

		/** The moment of silence before a blast. */
		hush( t, len ) {

			const p = hushGain.gain;
			hold( p, t );
			p.setValueAtTime( 1, t );
			p.linearRampToValueAtTime( 0.001, t + 0.008 );
			p.setValueAtTime( 0.001, t + len );
			p.linearRampToValueAtTime( 1, t + len + 0.004 );

		},

		reset( t ) {

			for ( const d of ducks ) { d.depth = 1; d.until = 0; hold( d.p, t ); d.p.setTargetAtTime( 1, t, 0.1 ); }
			hold( hushGain.gain, t ); hushGain.gain.setTargetAtTime( 1, t, 0.01 );

		},

		set( param, value, t, tau = 0.04 ) { hold( param, t ); param.setTargetAtTime( value, t, tau ); },
		slowCutoff: ( scale ) => ( scale >= 0.99 ? SLOW_OPEN : 800 * Math.pow( 25, Math.max( 0, scale ) ) )
	};

}

/** `bank` maps name -> { def, buffers: AudioBuffer[] } and may still be filling up: unknown names are silently skipped. */
export function createVoices( ac, mix, bank, { random = Math.random, clock = () => ac.currentTime, offline = false } = {} ) {

	const voices = [], loops = new Map(), lastPlay = new Map(), lastVar = new Map();
	const stats = { nodes: 0, started: 0, stolen: 0, rejected: 0, peak: 0 };
	let rateScale = 1;

	function build( buffer, t, gainValue, rate, pan, bus, sendAmount, loop ) {

		const src = ac.createBufferSource(), g = ac.createGain(), p = ac.createStereoPanner();
		src.buffer = buffer; src.loop = loop;
		src.playbackRate.value = rate;
		g.gain.value = gainValue;
		p.pan.value = pan;
		src.connect( g ); g.connect( p ); p.connect( bus === 'ui' ? mix.uiIn : bus === 'amb' ? mix.ambDuck : mix.worldIn );
		const nodes = [ src, g, p ];
		if ( sendAmount > 0 ) { const s = ac.createGain(); s.gain.value = sendAmount; p.connect( s ); s.connect( mix.send ); nodes.push( s ); }
		stats.nodes += nodes.length;
		const v = { src, g, p, nodes, done: false, onDone: null };
		src.onended = () => release( v );
		return v;

	}

	function release( v ) {

		if ( v.done ) return;
		v.done = true;
		for ( const n of v.nodes ) n.disconnect();
		stats.nodes -= v.nodes.length;
		const i = voices.indexOf( v );
		if ( i >= 0 ) voices.splice( i, 1 );

	}

	function fadeOut( v, t, fade ) {

		const p = v.g.gain;
		if ( p.cancelAndHoldAtTime ) p.cancelAndHoldAtTime( t ); else p.cancelScheduledValues( t );
		p.setTargetAtTime( 0, t, fade / 4 );
		try { v.src.stop( t + fade ); } catch { /* already stopped */ }

	}

	return {
		stats, voices, loops,

		/** One-shot. Returns the voice, or null if it was limited, unknown or outranked. */
		play( name, { t = clock(), gain = 1, rate = 1, pan = 0, bus = 'sfx', send = 0.1, prio = 1, jitter = 0.04 } = {} ) {

			const s = bank.get( name );
			if ( ! s || ! s.buffers.length ) return null;
			const last = lastPlay.get( name );
			if ( last !== undefined && Math.abs( t - last ) < 0.02 ) { stats.rejected ++; return null; }
			// drop anything that is over even if its ended event has not arrived yet
			// offline, the graph is rendered later: forget finished voices without disconnecting them
			for ( let i = voices.length - 1; i >= 0; i -- ) if ( voices[ i ].end < clock() ) { if ( offline ) voices.splice( i, 1 ); else release( voices[ i ] ); }
			if ( voices.length >= MAX_VOICES ) {

				let worst = voices[ 0 ];
				for ( const v of voices ) if ( v.prio < worst.prio || ( v.prio === worst.prio && v.start < worst.start ) ) worst = v;
				if ( worst.prio > prio ) { stats.rejected ++; return null; }
				stats.stolen ++;
				voices.splice( voices.indexOf( worst ), 1 );
				fadeOut( worst, t, 0.012 );

			}

			let i = Math.floor( random() * s.buffers.length );
			if ( s.buffers.length > 1 && i === lastVar.get( name ) ) i = ( i + 1 ) % s.buffers.length;
			lastVar.set( name, i ); lastPlay.set( name, t );
			const buffer = s.buffers[ i ];
			const base = rate * ( 1 + ( random() * 2 - 1 ) * jitter );
			const scale = bus === 'sfx' ? rateScale : 1;
			const v = build( buffer, t, gain * ( 1 + ( random() * 2 - 1 ) * jitter * 2 ), base * scale, pan, bus, send, false );
			v.name = name; v.base = base; v.bus = bus; v.prio = prio; v.start = t;
			v.end = t + buffer.duration / ( base * scale * ( offline ? 1 : 0.5 ) ) + ( offline ? 0 : 0.2 );
			v.src.start( t );
			voices.push( v );
			stats.started ++;
			stats.peak = Math.max( stats.peak, voices.length );
			return v;

		},

		stop( v, t = clock(), fade = 0.03 ) { if ( v && ! v.done ) fadeOut( v, t, fade ); },

		/** Looping sound identified by `key`. Starting a key that is already running does nothing. */
		loop( key, name, { t = clock(), gain = 1, rate = 1, pan = 0, bus = 'sfx', send = 0, fadeIn = 0.05 } = {} ) {

			const s = bank.get( name );
			if ( loops.has( key ) || ! s || ! s.buffers.length ) return loops.get( key ) ?? null;
			const v = build( s.buffers[ 0 ], t, 0, rate * ( bus === 'sfx' ? rateScale : 1 ), pan, bus, send, true );
			v.base = rate; v.gain = gain; v.pan = pan; v.bus = bus; v.start = t; v.born = t;
			v.g.gain.setValueAtTime( 0, t );
			v.g.gain.linearRampToValueAtTime( gain, t + fadeIn );
			// loops of the same kind must not start in phase with each other
			v.src.start( t, bus === 'amb' ? 0 : random() * s.buffers[ 0 ].duration );
			loops.set( key, v );
			return v;

		},

		stopLoop( key, t = clock(), fade = 0.12 ) {

			const v = loops.get( key );
			if ( ! v ) return;
			loops.delete( key );
			fadeOut( v, t, fade );

		},

		stopAll( t = clock() ) {

			for ( const key of [ ...loops.keys() ] ) if ( key !== 'wind' && key !== 'rumble' ) this.stopLoop( key, t );

		},

		/** Slow motion: pitch every world sound down with the game clock. */
		setRate( scale, t = clock() ) {

			const next = 0.55 + 0.45 * Math.min( 1, Math.max( 0, scale ) );
			if ( Math.abs( next - rateScale ) < 0.01 ) return;
			rateScale = next;
			for ( const v of voices ) if ( v.bus === 'sfx' ) v.src.playbackRate.setTargetAtTime( v.base * next, t, 0.04 );
			for ( const v of loops.values() ) if ( v.bus === 'sfx' ) v.src.playbackRate.setTargetAtTime( v.base * next, t, 0.04 );

		},

		/** Moves a running loop. Only schedules automation when something audibly changed. */
		move( v, pan, gain, rate, t = clock() ) {

			if ( Math.abs( pan - v.pan ) > 0.03 ) { v.pan = pan; v.p.pan.setTargetAtTime( pan, t, 0.03 ); }
			if ( Math.abs( gain - v.gain ) > 0.03 ) { v.gain = gain; v.g.gain.setTargetAtTime( gain, t, 0.08 ); }
			if ( Math.abs( rate - v.base ) > 0.015 ) { v.base = rate; v.src.playbackRate.setTargetAtTime( rate * ( v.bus === 'sfx' ? rateScale : 1 ), t, 0.08 ); }

		}
	};

}
