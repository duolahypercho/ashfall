// Audio measurements. We cannot listen, so this checks numbers.
//   node tools/run.mjs "only=audio" @src/audio/test.js
// Sections: bank (per-sound levels, spectrum, attack, DC, loop seams), mix (offline renders through the real event
// mapping, compressor and ceiling), music, and a live soak against whatever game module is loaded.
const { renderSound, DEFS } = await import( '/src/audio/bank.js' );
const { renderInstrument, INSTRUMENT_COUNT } = await import( '/src/audio/music.js' );
const { createSession } = await import( '/src/audio/index.js' );

const SECTIONS = ( new URLSearchParams( location.search ).get( 'audio' ) ?? 'bank,mix,music,soak' ).split( ',' );
const out = {}, fails = [];
const check = ( ok, what ) => { if ( ! ok ) fails.push( what ); };
const dB = ( x ) => + ( 20 * Math.log10( Math.max( 1e-9, x ) ) ).toFixed( 1 );

const audio = ctx.audio;
if ( ! audio.whenReady ) return 'audio stub loaded';
await audio.whenReady;
out.startup = Object.fromEntries( Object.entries( audio.stats().render ).map( ( [ k, v ] ) => [ k, Math.round( v ) ] ) );
check( out.startup.ms < 1500, 'startup render ' + out.startup.ms + ' ms' );

// ---- analysis helpers -------------------------------------------------------------------------

function fft( re, im ) {

	const n = re.length;
	for ( let i = 1, j = 0; i < n; i ++ ) {

		let bit = n >> 1;
		for ( ; j & bit; bit >>= 1 ) j ^= bit;
		j ^= bit;
		if ( i < j ) { [ re[ i ], re[ j ] ] = [ re[ j ], re[ i ] ]; [ im[ i ], im[ j ] ] = [ im[ j ], im[ i ] ]; }

	}

	for ( let len = 2; len <= n; len <<= 1 ) {

		const a = - 2 * Math.PI / len, wr = Math.cos( a ), wi = Math.sin( a );
		for ( let i = 0; i < n; i += len ) {

			let cr = 1, ci = 0;
			for ( let k = i; k < i + len / 2; k ++ ) {

				const m = k + len / 2, tr = re[ m ] * cr - im[ m ] * ci, ti = re[ m ] * ci + im[ m ] * cr;
				re[ m ] = re[ k ] - tr; im[ m ] = im[ k ] - ti; re[ k ] += tr; im[ k ] += ti;
				const x = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = x;

			}

		}

	}

}

/** Spectral centroid and the share and absolute level of energy below 150 Hz, over the whole (zero padded) sound. */
function spectrum( x, sr ) {

	let n = 1024;
	while ( n < x.length && n < ( 1 << 18 ) ) n <<= 1;
	const re = new Float64Array( n ), im = new Float64Array( n );
	re.set( x.subarray( 0, Math.min( n, x.length ) ) );
	fft( re, im );
	let total = 0, weighted = 0, low = 0;
	for ( let i = 1; i < n / 2; i ++ ) {

		const f = i * sr / n, e = re[ i ] * re[ i ] + im[ i ] * im[ i ];
		total += e; weighted += e * f;
		if ( f < 150 ) low += e;

	}

	// Parseval: energy in the band expressed as level over one second
	return { centroid: Math.round( weighted / total ), low: low / total, lowDb: + ( 10 * Math.log10( 2 * low / n / sr + 1e-12 ) ).toFixed( 1 ) };

}

/** K-weighted level of the loudest 400 ms (ITU BS.1770 filters at 48 kHz), in LUFS-like units. */
function loudness( chans, sr ) {

	const k = chans.map( ( x ) => {

		const y = Float64Array.from( x );
		const biquad = ( b0, b1, b2, a1, a2 ) => { let x1 = 0, x2 = 0, y1 = 0, y2 = 0; for ( let i = 0; i < y.length; i ++ ) { const v = b0 * y[ i ] + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2; x2 = x1; x1 = y[ i ]; y2 = y1; y1 = v; y[ i ] = v; } };
		biquad( 1.53512485958697, - 2.69169618940638, 1.19839281085285, - 1.69065929318241, 0.73248077421585 );
		biquad( 1, - 2, 1, - 1.99004745483398, 0.99007225036621 );
		return y;

	} );
	const w = Math.round( 0.4 * sr ), hop = w >> 3;
	let best = 0;
	for ( let s = 0; s === 0 || s + w <= chans[ 0 ].length; s += hop ) {

		let e = 0;
		for ( const c of k ) for ( let i = s; i < Math.min( s + w, c.length ); i ++ ) e += c[ i ] * c[ i ];
		best = Math.max( best, e / w );

	}

	return + ( - 0.691 + 10 * Math.log10( best * ( chans.length === 1 ? 2 : 1 ) + 1e-12 ) ).toFixed( 1 );

}

function measure( chans, sr ) {

	let peak = 0, dc = 0, nan = 0;
	for ( const c of chans ) {

		let sum = 0;
		for ( let i = 0; i < c.length; i ++ ) { const v = c[ i ]; if ( ! Number.isFinite( v ) ) nan ++; sum += v; peak = Math.max( peak, Math.abs( v ) ); }
		dc = Math.max( dc, Math.abs( sum / c.length ) );

	}

	const x = chans[ 0 ], w = Math.round( 0.05 * sr );
	let rms = 0;
	for ( let s = 0; s === 0 || s + w <= x.length; s += w >> 2 ) {

		let e = 0;
		for ( const c of chans ) for ( let i = s; i < Math.min( s + w, c.length ); i ++ ) e += c[ i ] * c[ i ];
		rms = Math.max( rms, Math.sqrt( e / ( Math.min( w, x.length ) * chans.length ) ) );

	}

	// audible length: last 10 ms block within 50 dB of the loudest
	const block = Math.round( 0.01 * sr );
	let loud = 0;
	const env = [];
	for ( let s = 0; s < x.length; s += block ) { let m = 0; for ( let i = s; i < Math.min( x.length, s + block ); i ++ ) m = Math.max( m, Math.abs( x[ i ] ) ); env.push( m ); loud = Math.max( loud, m ); }
	let end = env.length;
	while ( end > 0 && env[ end - 1 ] < loud * 0.00316 ) end --;
	// attack: onset to the first sample within 6 dB of the peak of the first 30 ms
	let head = 0;
	for ( let i = 0; i < Math.min( x.length, sr * 0.03 ); i ++ ) head = Math.max( head, Math.abs( x[ i ] ) );
	let a = 0, b = 0;
	while ( a < x.length && Math.abs( x[ a ] ) < head * 0.05 ) a ++;
	b = a;
	while ( b < x.length && Math.abs( x[ b ] ) < head * 0.5 ) b ++;
	return { peak, dc, nan, rms, len: end * block / sr, attackMs: ( b - a ) / sr * 1000, head: head / peak };

}

/** Jump across the loop point compared with the ordinary sample-to-sample movement. 1 = typical. */
function seam( x ) {

	const d = [];
	for ( let i = 1; i < x.length; i += 7 ) d.push( Math.abs( x[ i ] - x[ i - 1 ] ) );
	d.sort( ( p, q ) => p - q );
	const typical = d[ Math.floor( d.length * 0.99 ) ] + 1e-9, n = x.length;
	const jump = Math.abs( x[ 0 ] - x[ n - 1 ] ), slope = Math.abs( ( x[ 1 ] - x[ 0 ] ) - ( x[ n - 1 ] - x[ n - 2 ] ) );
	return { jump: + ( jump / typical ).toFixed( 2 ), slope: + ( slope / typical ).toFixed( 2 ) };

}

// ---- bank -------------------------------------------------------------------------------------

const IMPACTS = [ 'hitLight', 'hitMedium', 'hitHeavy', 'hitSuper' ];
if ( SECTIONS.includes( 'bank' ) ) {

	const rows = [ 'name          target   rms  peak  LUFS  len s  centroid  <150Hz  lowdB  attack ms' ], avg = {};
	for ( const d of DEFS ) {

		const all = [];
		for ( let v = 0; v < d.variations; v ++ ) {

			const chans = renderSound( d, v ), m = measure( chans, d.sr );
			Object.assign( m, spectrum( chans[ 0 ], d.sr ), { lufs: loudness( chans, d.sr ) } );
			all.push( m );
			check( m.nan === 0, d.name + ' NaN' );
			check( m.peak <= 0.98, d.name + ' peak ' + m.peak );
			check( m.dc < 0.004, d.name + ' DC ' + m.dc.toFixed( 4 ) );
			if ( d.loop ) chans.forEach( ( c ) => { const s = seam( c ); check( s.jump < 1.5 && s.slope < 2, d.name + ' seam ' + JSON.stringify( s ) ); } );
			if ( /^(hit|block|counter|clash|land|knockdown|groundbounce|wallbounce|explosion)/.test( d.name ) ) check( m.attackMs < 5, `${ d.name }#${ v } attack ${ m.attackMs.toFixed( 1 ) } ms` );

		}

		const mean = ( k ) => all.reduce( ( s, m ) => s + m[ k ], 0 ) / all.length;
		const a = avg[ d.name ] = { rms: dB( mean( 'rms' ) ), peak: dB( mean( 'peak' ) ), lufs: + mean( 'lufs' ).toFixed( 1 ), len: + mean( 'len' ).toFixed( 2 ), centroid: Math.round( mean( 'centroid' ) ), low: mean( 'low' ), lowDb: + mean( 'lowDb' ).toFixed( 1 ), attack: mean( 'attackMs' ) };
		rows.push( `${ d.name.padEnd( 13 ) }${ String( d.rms ).padStart( 6 ) }${ String( a.rms ).padStart( 6 ) }${ String( a.peak ).padStart( 6 ) }${ String( a.lufs ).padStart( 6 ) }${ String( a.len ).padStart( 7 ) }${ String( a.centroid ).padStart( 10 ) }${ ( a.low * 100 ).toFixed( 0 ).padStart( 7 ) }%${ String( a.lowDb ).padStart( 7 ) }${ a.attack.toFixed( 1 ).padStart( 11 ) }` );

	}

	for ( let i = 1; i < IMPACTS.length; i ++ ) {

		const p = avg[ IMPACTS[ i - 1 ] ], q = avg[ IMPACTS[ i ] ];
		check( q.len > p.len * 1.3, `${ IMPACTS[ i ] } not longer` );
		check( q.lufs > p.lufs + 0.7, `${ IMPACTS[ i ] } not louder (${ p.lufs } -> ${ q.lufs })` );
		check( q.lowDb > p.lowDb + 2, `${ IMPACTS[ i ] } not lower (${ p.lowDb } -> ${ q.lowDb })` );
		check( q.centroid < p.centroid, `${ IMPACTS[ i ] } centroid not falling (${ p.centroid } -> ${ q.centroid })` );

	}

	for ( let i = 0; i < INSTRUMENT_COUNT; i ++ ) {

		const { name, chans } = renderInstrument( i ), m = measure( chans, 48000 );
		rows.push( `music:${ name.padEnd( 7 ) } rms ${ dB( m.rms ) } peak ${ dB( m.peak ) } len ${ m.len.toFixed( 2 ) } centroid ${ spectrum( chans[ 0 ], 48000 ).centroid }` );
		check( m.nan === 0 && m.dc < 0.004 && m.peak <= 0.98, 'instrument ' + name );
		if ( name === 'pad' ) { const s = seam( chans[ 0 ] ); check( s.jump < 1.5 && s.slope < 2, 'pad seam ' + JSON.stringify( s ) ); rows.push( 'pad seam ' + JSON.stringify( s ) ); }

	}

	for ( const d of DEFS.filter( ( d ) => d.loop ) ) rows.push( `seam ${ d.name }: ${ JSON.stringify( renderSound( d, 0 ).map( seam ) ) }` );
	out.bank = rows.join( '\n' );

}

// ---- offline mixes through the real graph and event mapping ------------------------------------

const samples = audio.samples, bank = audio.bank;

async function offline( seconds, script, { music = false, level = 1, bar = 0, ambient = false } = {} ) {

	const ac = new OfflineAudioContext( 2, Math.round( 48000 * seconds ), 48000 );
	let now = 0, seed = 5;
	const random = () => ( seed = ( seed * 16807 ) % 2147483647 ) / 2147483647;
	const s = createSession( ac, bank, samples, { engine: null, ctx, time: () => now, offline: true, random } );
	if ( ambient ) s.ambience();
	if ( music ) { s.music.setLevel( level, 0 ); s.music.seek( bar ); s.music.start( 0.05 ); s.music.pump( seconds ); }
	const emit = ( t, type, p = {} ) => { now = t; s.reactions.handlers[ type ]( p ); };
	script( emit, s );
	const b = await ac.startRendering();
	const chans = [ b.getChannelData( 0 ), b.getChannelData( 1 ) ];
	const m = measure( chans, 48000 );
	// short-term levels, to find holes
	const w = 9600, win = [];
	for ( let i = 0; i + w <= b.length; i += w ) { let e = 0; for ( const c of chans ) for ( let k = i; k < i + w; k ++ ) e += c[ k ] * c[ k ]; win.push( Math.sqrt( e / ( 2 * w ) ) ); }
	let total = 0;
	for ( const c of chans ) for ( let i = 0; i < c.length; i ++ ) total += c[ i ] * c[ i ];
	return { peakDb: dB( m.peak ), maxRmsDb: dB( m.rms ), rmsDb: dB( Math.sqrt( total / ( 2 * b.length ) ) ), lufs: loudness( chans, 48000 ), minWinDb: dB( Math.min( ...win.slice( 1 ) ) ), nan: m.nan, dc: + m.dc.toFixed( 4 ), chans };

}

const P = ( x = 0 ) => ( { x, y: 1.2, z: 0 } );
const hit = ( attacker, power, kind, extra ) => ( { attacker, victim: 1 - attacker, pos: P(), power, kind, ...extra } );
const rms = ( chans, a, b ) => { let e = 0; const i0 = Math.round( a * 48000 ), i1 = Math.round( b * 48000 ); for ( const c of chans ) for ( let i = i0; i < i1; i ++ ) e += c[ i ] * c[ i ]; return dB( Math.sqrt( e / ( 2 * ( i1 - i0 ) ) ) ); };
const strip = ( { chans, ...rest } ) => rest;
const safe = ( name, r ) => { check( r.peakDb <= - 1, name + ' peak ' + r.peakDb ); check( r.nan === 0, name + ' NaN' ); };

if ( SECTIONS.includes( 'mix' ) ) {

	out.mix = {};
	const run = async ( name, seconds, script, o ) => { const r = await offline( seconds, script, o ); safe( name, r ); out.mix[ name ] = strip( r ); return r; };
	await run( 'light hit', 1, ( e ) => e( 0.05, 'hit', hit( 0, 0.2, 'light' ) ) );
	await run( 'medium hit', 1, ( e ) => e( 0.05, 'hit', hit( 0, 0.4, 'medium' ) ) );
	await run( 'heavy hit', 1.5, ( e ) => e( 0.05, 'hit', hit( 0, 0.65, 'heavy' ) ) );
	await run( 'super hit', 2.5, ( e ) => e( 0.05, 'hit', hit( 0, 1, 'super' ) ) );
	await run( 'heavy block', 1.2, ( e ) => e( 0.05, 'block', { pos: P(), power: 0.6 } ) );
	await run( 'clash', 2, ( e ) => e( 0.05, 'clash', { pos: P(), power: 0.8 } ) );
	await run( 'swing+step', 1, ( e ) => { e( 0.02, 'move:start', { f: 0, kind: 'medium' } ); e( 0.05, 'move:active', { f: 0 } ); e( 0.5, 'footstep', { pos: P(), speed: 7 } ); } );
	await run( 'ko', 4, ( e ) => e( 0.05, 'round:end', { ko: true, winner: 0 } ) );
	const b = { id: 1, f: 0, kind: 'super', origin: P( - 2 ), phase: 'charge' };
	const beamRun = await run( 'beam', 5, ( e ) => { e( 0.05, 'beam:charge', { b } ); e( 1.2, 'beam:start', { b } ); e( 3.4, 'beam:end', { b } ); }, { music: true } );
	out.mix.beam.chargeDb = rms( beamRun.chans, 0.7, 1.15 );
	out.mix.beam.silenceDb = rms( beamRun.chans, 1.222, 1.262 );
	out.mix.beam.blastDb = rms( beamRun.chans, 1.27, 1.45 );
	out.mix.beam.sustainDb = rms( beamRun.chans, 2.6, 3.3 );
	check( out.mix.beam.silenceDb < out.mix.beam.blastDb - 22, 'no silence before the blast' );
	// everything at once, far beyond anything the game can produce
	await run( 'stacked supers', 5, ( e ) => {

		for ( let k = 0; k < 2; k ++ ) {

			e( 0.05 + k * 0.03, 'super:start', { f: k, tier: 2 } );
			e( 0.1 + k * 0.03, 'beam:start', { b: { id: 10 + k, f: k, kind: 'ultimate', origin: P(), phase: 'fire' } } );

		}

		for ( let i = 0; i < 24; i ++ ) e( 0.2 + i * 0.045, 'hit', hit( i & 1, 1, 'super', { counter: true } ) );
		for ( let i = 0; i < 6; i ++ ) { e( 0.3 + i * 0.1, 'clash', { pos: P(), power: 1 } ); e( 0.32 + i * 0.1, 'groundbounce', { pos: P() } ); }
		e( 1.5, 'round:end', { ko: true } );

	}, { music: true, level: 3, ambient: true } );
	const fight = ( e ) => {

		let t = 0.3;
		for ( let c = 0; c < 4; c ++ ) {

			for ( const [ power, kind ] of [ [ 0.2, 'light' ], [ 0.22, 'light' ], [ 0.4, 'medium' ], [ 0.65, 'heavy' ] ] ) {

				e( t - 0.08, 'move:start', { f: c & 1, kind } ); e( t - 0.03, 'move:active', { f: c & 1 } ); e( t, 'hit', hit( c & 1, power, kind ) ); e( t, 'hitstop', { ms: 80 } );
				t += 0.3;

			}

			e( t, 'dash', { f: 0, pos: P( - 2 ) } ); e( t + 0.15, 'footstep', { pos: P(), speed: 8 } ); e( t + 0.35, 'block', { pos: P(), power: 0.3 } );
			t += 0.8;

		}

	};
	await run( 'combo over music', 9, fight, { music: true, level: 1, ambient: true } );
	await run( 'combo effects only', 9, fight );
	await run( 'music only (same bars)', 9, () => {}, { music: true, level: 1 } );
	await run( 'ambience only', 12, () => {}, { ambient: true } );
	// polyphony: 200 plays in a second must steal, never exceed the pool, and drop same-sound retriggers inside 20 ms
	await run( 'voice spam', 2, ( e, s ) => {

		let t = 0;
		const names = [ 'hitLight', 'hitMedium', 'hitHeavy', 'blockHeavy', 'clash', 'dash', 'jump', 'landHard' ];
		for ( let i = 0; i < 200; i ++ ) s.voices.play( names[ i % 8 ], { t: t += 0.005, prio: 1 + ( i % 3 ) } );
		out.polyphony = { peak: s.voices.stats.peak, started: s.voices.stats.started, stolen: s.voices.stats.stolen, rejected: s.voices.stats.rejected };
		check( s.voices.stats.peak <= 36, 'polyphony ' + s.voices.stats.peak );
		check( s.voices.stats.rejected > 0 && s.voices.stats.stolen > 0, 'limits never engaged' );

	} );

}

if ( SECTIONS.includes( 'music' ) ) {

	out.music = {};
	for ( let level = 0; level < 4; level ++ ) {

		const r = await offline( 12.05, () => {}, { music: true, level, bar: 8 } );
		safe( 'music ' + level, r );
		// one bar is 1.5 s: a hole would show as a 200 ms window far below the average
		check( r.minWinDb > r.rmsDb - 16, `music ${ level } has a gap (${ r.minWinDb })` );
		out.music[ 'level ' + level ] = { ...strip( r ), centroid: spectrum( r.chans[ 0 ], 48000 ).centroid };

	}

	// how far the melody sits under the whole track
	const leadOnly = new Map( [ 'koto', 'flute' ].map( ( n ) => [ n, samples.get( n ) ] ) );
	const whole = new Map( samples );
	samples.clear(); leadOnly.forEach( ( v, k ) => samples.set( k, v ) );
	out.music[ 'lead stem, level 1' ] = strip( await offline( 24.05, () => {}, { music: true, level: 1, bar: 8 } ) );
	samples.clear(); whole.forEach( ( v, k ) => samples.set( k, v ) );
	const t = performance.now();
	const full = await offline( 36.05, () => {}, { music: true, level: 2, bar: 24 } );
	safe( 'music full form', full );
	out.music[ '24 bars across three sections' ] = { ...strip( full ), renderMs: Math.round( performance.now() - t ) };

}

// ---- live soak --------------------------------------------------------------------------------

if ( SECTIONS.includes( 'soak' ) ) {

	audio.unlock();
	const sleep = ( ms ) => new Promise( ( r ) => setTimeout( r, ms ) );
	await sleep( 300 );
	const seen = new Set();
	const off = engine.events.on( '*', ( p, type ) => seen.add( type ) );
	let updates = 0, spent = 0;
	const inner = audio.update;
	// time everything the module does on the main thread per frame: the update and the event handlers
	audio.update = ( dt ) => { const a = performance.now(); inner( dt ); spent += performance.now() - a; updates ++; };
	const marks = [];
	for ( let k = 1; k <= 8; k ++ ) {

		// real time has to pass as well, or the audio clock never gets to the ends of the sounds
		for ( let i = 0; i < 25; i ++ ) { await G.step( 10 ); await sleep( 60 ); }
		const s = audio.stats();
		marks.push( { frame: k * 250, voices: s.voices, loops: s.loops.join( ' ' ), nodes: s.nodes } );

	}

	off();
	audio.update = inner;
	const s = audio.stats();
	out.soak = { marks, eventsSeen: seen.size, peakVoices: s.peakVoices, started: s.started, stolen: s.stolen, rejected: s.rejected, notes: s.notes, updateMs: + ( spent / updates ).toFixed( 4 ) };
	// silence the game, let every tail finish: nothing but ambience and the music may remain
	engine.events.emit( 'match:reset', {} );
	await sleep( 6000 );
	const q = audio.stats();
	out.soak.afterQuiet = { voices: q.voices, loops: q.loops.join( ' ' ), nodes: q.nodes, state: q.state };
	check( q.voices === 0, 'stuck voices: ' + q.voices );
	check( q.loops.every( ( n ) => n === 'wind' || n === 'rumble' ), 'stuck loops: ' + q.loops );
	check( q.nodes < 80, 'nodes after quiet: ' + q.nodes );

	// slow motion, pause, settings, mute: read the parameters after the automation has run
	const m = audio.session.mix, game = ctx.game, scale = engine.time.scale;
	engine.time.scale = 0.35; audio.update( 1 / 60 ); await sleep( 300 );
	const slowHz = Math.round( m.slowLP.frequency.value );
	engine.time.scale = 1; audio.update( 1 / 60 ); await sleep( 300 );
	engine.events.emit( 'setting', { key: 'music', value: 0.5 } ); engine.events.emit( 'setting', { key: 'sfx', value: 0.25 } ); await sleep( 300 );
	const set = [ + m.musicVol.gain.value.toFixed( 3 ), + m.sfxVol.gain.value.toFixed( 3 ) ];
	window.dispatchEvent( new KeyboardEvent( 'keydown', { code: 'KeyM' } ) ); await sleep( 300 );
	const mutedGain = + m.master.gain.value.toFixed( 3 );
	window.dispatchEvent( new KeyboardEvent( 'keydown', { code: 'KeyM' } ) ); await sleep( 300 );
	out.controls = { slowHz, fullHz: Math.round( m.slowLP.frequency.value ), musicAndSfx: set, mutedGain, unmutedGain: + m.master.gain.value.toFixed( 3 ) };
	check( slowHz < 3500 && out.controls.fullHz > 15000, 'slow motion filter' );
	check( mutedGain < 0.01 && out.controls.unmutedGain > 0.8, 'M mute' );
	check( set[ 0 ] < 0.4 && set[ 1 ] < 0.3, 'volume settings' );
	engine.events.emit( 'setting', { key: 'music', value: 1 } ); engine.events.emit( 'setting', { key: 'sfx', value: 1 } );
	engine.time.scale = scale;

	// handler cost, measured directly: the busiest events, 200 times each
	const h = audio.session.reactions.handlers, pos = { x: 1, y: 1, z: 0 };
	const a = performance.now();
	for ( let i = 0; i < 200; i ++ ) { h.hit( { attacker: 0, pos, power: 0.7, kind: 'heavy' } ); h.footstep( { pos, speed: 6 } ); }
	out.soak.handlerMs = + ( ( performance.now() - a ) / 400 ).toFixed( 4 );
	engine.events.emit( 'match:reset', {} );

}

out.fails = fails;
return Object.entries( out ).map( ( [ k, v ] ) => `== ${ k }\n${ typeof v === 'string' ? v : JSON.stringify( v ) }` ).join( '\n' ).replace( /\},"/g, '},\n"' );
