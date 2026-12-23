// Small DSP toolbox on plain Float32Arrays. Every sound is rendered once at startup, so these favour clarity over speed,
// but stay allocation-light inside the sample loops.
const TAU = Math.PI * 2;

/** Seeded generator (mulberry32): the bank renders identically every run, so measurements are comparable. */
export function rng( seed ) {

	let s = seed >>> 0;
	const next = () => {

		s = ( s + 0x6d2b79f5 ) >>> 0;
		let t = s;
		t = Math.imul( t ^ ( t >>> 15 ), t | 1 );
		t ^= t + Math.imul( t ^ ( t >>> 7 ), t | 61 );
		return ( ( t ^ ( t >>> 14 ) ) >>> 0 ) / 4294967296;

	};
	next.range = ( a, b ) => a + ( b - a ) * next();
	next.fork = () => rng( ( next() * 4294967296 ) >>> 0 );
	return next;

}

export const db = ( x ) => Math.pow( 10, x / 20 );
export const toDb = ( x ) => 20 * Math.log10( Math.max( 1e-9, x ) );

export function buf( sr, seconds ) {

	const b = new Float32Array( Math.max( 1, Math.round( sr * seconds ) ) );
	b.sr = sr;
	return b;

}

/** Adds src into dst at `at` seconds. */
export function add( dst, src, gain = 1, at = 0 ) {

	const o = Math.round( at * dst.sr ), n = Math.min( src.length, dst.length - o );
	for ( let i = Math.max( 0, - o ); i < n; i ++ ) dst[ o + i ] += src[ i ] * gain;
	return dst;

}

export function noise( sr, seconds, r ) {

	const b = buf( sr, seconds );
	for ( let i = 0; i < b.length; i ++ ) b[ i ] = r() * 2 - 1;
	return b;

}

/** Linear attack, exponential decay with time constant `tau`, optional hold at the top. Modifies in place. */
export function perc( b, attack, tau, hold = 0 ) {

	const sr = b.sr, a = Math.max( 1, Math.round( attack * sr ) ), h = a + Math.round( hold * sr ), k = Math.exp( - 1 / ( tau * sr ) );
	let v = 1;
	for ( let i = 0; i < b.length; i ++ ) {

		if ( i < a ) b[ i ] *= i / a;
		else if ( i >= h ) { b[ i ] *= v; v *= k; }

	}

	return b;

}

/** Multiplies by fn(t seconds, x 0..1). */
export function shape( b, fn ) {

	const n = b.length, sr = b.sr;
	for ( let i = 0; i < n; i ++ ) b[ i ] *= fn( i / sr, i / n );
	return b;

}

/** Sine whose pitch glides from f0 to f1 with time constant `tau` (seconds). */
export function sweep( sr, seconds, f0, f1, tau, phase = 0 ) {

	const b = buf( sr, seconds ), k = Math.exp( - 1 / ( tau * sr ) );
	let p = phase, d = f0 - f1;
	for ( let i = 0; i < b.length; i ++ ) {

		b[ i ] = Math.sin( p );
		p += TAU * ( f1 + d ) / sr;
		d *= k;

	}

	return b;

}

/** Arbitrary-pitch oscillator: freq(t) in Hz; wave 'sine' | 'saw' | 'square' | 'tri' (saw and square are polyBLEP-corrected). */
export function osc( sr, seconds, freq, wave = 'sine' ) {

	const b = buf( sr, seconds ), f = typeof freq === 'function' ? freq : () => freq;
	// saw and triangle start mid-ramp, so a loop never begins on a waveform edge
	let p = wave === 'saw' ? 0.5 : wave === 'tri' ? 0.25 : 0, dt = 0;
	const blep = ( t ) => {

		if ( t < dt ) { t /= dt; return t + t - t * t - 1; }
		if ( t > 1 - dt ) { t = ( t - 1 ) / dt; return t * t + t + t + 1; }
		return 0;

	};
	for ( let i = 0; i < b.length; i ++ ) {

		if ( ( i & 15 ) === 0 ) dt = f( i / sr ) / sr;
		if ( wave === 'sine' ) b[ i ] = Math.sin( TAU * p );
		else if ( wave === 'saw' ) b[ i ] = 2 * p - 1 - blep( p );
		else if ( wave === 'square' ) b[ i ] = ( p < 0.5 ? 1 : - 1 ) + blep( p ) - blep( ( p + 0.5 ) % 1 );
		else b[ i ] = 4 * Math.abs( p - 0.5 ) - 1;
		p += dt; if ( p >= 1 ) p -= 1;

	}

	return b;

}

/**
 * State-variable filter (TPT form, stable while sweeping). mode 'lp' | 'hp' | 'bp'. freq is Hz or fn(t). In place.
 * bp is normalised to unity gain at the centre, so q only changes the width.
 */
export function filter( b, mode, freq, q = 0.707 ) {

	const sr = b.sr, moving = typeof freq === 'function', k = 1 / q;
	let a1 = 0, a2 = 0, a3 = 0, s1 = 0, s2 = 0;
	const set = ( f ) => {

		const g = Math.tan( Math.PI * Math.min( Math.max( f, 10 ), sr * 0.45 ) / sr );
		a1 = 1 / ( 1 + g * ( g + k ) ); a2 = g * a1; a3 = g * a2;

	};
	if ( ! moving ) set( freq );
	for ( let i = 0; i < b.length; i ++ ) {

		if ( moving && ( i & 31 ) === 0 ) set( freq( i / sr ) );
		const x = b[ i ], v3 = x - s2, v1 = a1 * s1 + a2 * v3, v2 = s2 + a2 * s1 + a3 * v3;
		s1 = 2 * v1 - s1; s2 = 2 * v2 - s2;
		b[ i ] = mode === 'lp' ? v2 : mode === 'bp' ? v1 * k : x - k * v1 - v2;

	}

	return b;

}

/** tanh saturation, level-compensated so that drive changes colour more than loudness. */
export function sat( b, drive ) {

	const k = 1 / Math.tanh( drive );
	for ( let i = 0; i < b.length; i ++ ) b[ i ] = Math.tanh( b[ i ] * drive ) * k;
	return b;

}

/** Inharmonic struck metal: partials [freq, gain, decay seconds], each a pair of slightly detuned sines for shimmer. */
export function metal( sr, seconds, partials, r ) {

	const b = buf( sr, seconds );
	for ( const [ f, g, d ] of partials ) {

		if ( f > sr * 0.45 ) continue;
		for ( let v = 0; v < 2; v ++ ) {

			// recursive oscillator: much cheaper than Math.sin for long rings
			const w = TAU * f * ( v ? 1 + r.range( 0.002, 0.006 ) : 1 ) / sr, c = 2 * Math.cos( w ), k = Math.exp( - 1 / ( d * sr ) );
			const ph = r() * 0.6;
			let y1 = Math.sin( ph - w ), y2 = Math.sin( ph - 2 * w ), env = g * 0.5;
			for ( let i = 0; i < b.length; i ++ ) {

				const y = c * y1 - y2; y2 = y1; y1 = y;
				b[ i ] += y * env;
				env *= k;

			}

		}

	}

	return b;

}

/**
 * Scattered grains: rock, grit, electric arcs, embers. Each grain is a short decaying burst of resonant noise.
 * opts: { count, from, to (seconds), f: [lo, hi], dur: [lo, hi], q, curve (>1 packs grains early), fall (amplitude decay across the span) }
 */
export function grains( sr, seconds, r, { count, from = 0, to = seconds, f = [ 500, 3000 ], dur = [ 0.004, 0.02 ], q = 4, curve = 1, fall = 1.5 } ) {

	const b = buf( sr, seconds );
	for ( let i = 0; i < count; i ++ ) {

		const u = Math.pow( r(), curve ), at = from + ( to - from ) * u;
		const g = noise( sr, r.range( dur[ 0 ], dur[ 1 ] ), r );
		perc( g, 0.0004, g.length / sr / 4 );
		filter( g, 'bp', f[ 0 ] * Math.pow( f[ 1 ] / f[ 0 ], r() ), q );
		add( b, g, r.range( 0.4, 1 ) * Math.exp( - fall * u ), at );

	}

	return b;

}

/** Outdoor canyon reverb baked into a sound: four damped combs and two allpasses. Returns a new wet buffer of the same length. */
export function reverb( src, { decay = 1.2, damp = 0.45, spread = 0, predelay = 0.012 } = {} ) {

	const sr = src.sr, wet = new Float32Array( src.length ); wet.sr = sr;
	const pre = Math.round( predelay * sr );
	for ( const ms of [ 29.7, 37.1, 41.1, 43.7 ] ) {

		const len = Math.round( ( ms + spread ) * 0.001 * sr ), line = new Float32Array( len ), fb = Math.pow( 10, - 3 * ( len / sr ) / decay );
		let p = 0, lp = 0;
		for ( let i = pre; i < src.length; i ++ ) {

			const y = line[ p ];
			lp += ( y - lp ) * ( 1 - damp );
			line[ p ] = src[ i - pre ] + lp * fb;
			if ( ++ p === len ) p = 0;
			wet[ i ] += y * 0.25;

		}

	}

	for ( const ms of [ 5.0, 1.7 ] ) {

		const len = Math.round( ( ms + spread * 0.1 ) * 0.001 * sr ), line = new Float32Array( len );
		let p = 0;
		for ( let i = 0; i < wet.length; i ++ ) {

			const y = line[ p ], x = wet[ i ] + y * 0.6;
			line[ p ] = x; wet[ i ] = y - x * 0.6;
			if ( ++ p === len ) p = 0;

		}

	}

	return wet;

}

export function reversed( b ) {

	const o = b.slice().reverse(); o.sr = b.sr;
	return o;

}

/**
 * Makes a seamless loop out of a buffer rendered `xf` seconds too long: the overhang is crossfaded into the head,
 * so the sample after the last one is exactly the one that followed it in the source. Equal power, for noise.
 */
export function loopify( b, xf ) {

	const x = Math.round( xf * b.sr ), n = b.length - x, o = b.slice( 0, n );
	o.sr = b.sr;
	for ( let i = 0; i < x; i ++ ) {

		const u = i / x;
		o[ i ] = b[ i ] * Math.sin( u * Math.PI / 2 ) + b[ n + i ] * Math.cos( u * Math.PI / 2 );

	}

	return o;

}

/** Frequency rounded so that a whole number of cycles fits the loop: tonal layers then need no crossfade. */
export const periodic = ( f, seconds ) => Math.max( 1, Math.round( f * seconds ) ) / seconds;

/** Removes DC and sub-20 Hz drift. Loops run the filter once around first, so its state is continuous at the seam. */
export function dcBlock( b, loop = false, hz = 22 ) {

	const R = Math.exp( - TAU * hz / b.sr );
	let x1 = 0, y1 = 0;
	if ( loop ) for ( let i = 0; i < b.length; i ++ ) { const y = b[ i ] - x1 + R * y1; x1 = b[ i ]; y1 = y; }
	for ( let i = 0; i < b.length; i ++ ) {

		const x = b[ i ], y = x - x1 + R * y1;
		x1 = x; y1 = y; b[ i ] = y;

	}

	return b;

}

/** Loudest 50 ms RMS over all channels: a much better "how loud does this one-shot feel" number than peak. */
export function maxRms( chans, window = 0.05 ) {

	const sr = chans[ 0 ].sr, w = Math.max( 1, Math.min( chans[ 0 ].length, Math.round( window * sr ) ) ), hop = Math.max( 1, w >> 2 );
	let best = 0;
	for ( let s = 0; s === 0 || s + w <= chans[ 0 ].length; s += hop ) {

		let e = 0;
		for ( const c of chans ) for ( let i = s; i < s + w; i ++ ) e += c[ i ] * c[ i ];
		best = Math.max( best, e / ( w * chans.length ) );

	}

	return Math.sqrt( best );

}

/**
 * Brings a sound to a target loudness. Peaks that would exceed `ceil` are rounded off by a soft knee rather than
 * scaling the whole sound down, which is what keeps transients punchy at a consistent level.
 */
export function finish( chans, rmsDb, { ceil = 0.97, loop = false, fade = 0.006 } = {} ) {

	for ( const c of chans ) {

		dcBlock( c, loop );
		if ( ! loop ) {

			const f = Math.min( c.length, Math.round( fade * c.sr ) );
			for ( let i = 0; i < f; i ++ ) c[ c.length - 1 - i ] *= i / f;
			// the first samples of a filtered burst can start mid-swing
			for ( let i = 0, a = Math.min( 12, c.length ); i < a; i ++ ) c[ i ] *= i / a;

		}

	}

	const g = db( rmsDb ) / Math.max( 1e-6, maxRms( chans ) ), knee = ceil * 0.62, room = ceil - knee;
	for ( const c of chans ) for ( let i = 0; i < c.length; i ++ ) {

		let x = c[ i ] * g;
		const a = Math.abs( x );
		if ( a > knee ) x = Math.sign( x ) * ( knee + room * Math.tanh( ( a - knee ) / room ) );
		c[ i ] = x;

	}

	return chans;

}
