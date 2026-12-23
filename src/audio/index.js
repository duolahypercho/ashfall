// ASHFALL audio: everything is synthesised at startup (bank.js, music.js) and played through one mix graph (mix.js).
// The AudioContext is created on the first user gesture; until then, and where Web Audio is missing, this module is silent.
import { createMix, createVoices } from './mix.js';
import { createMusic, renderInstrument, INSTRUMENT_COUNT } from './music.js';
import { DEFS, renderSound, toAudioBuffer } from './bank.js';
import { createReactions } from './reactions.js';

export const MUSIC_GAIN = 0.62;
const LOOKAHEAD = 0.3, PUMP_MS = 60;

const clamp = ( v, a, b ) => ( v < a ? a : v > b ? b : v );
const yieldToPage = () => new Promise( ( r ) => { const c = new MessageChannel(); c.port1.onmessage = () => { c.port1.close(); r(); }; c.port2.postMessage( 0 ); } );

/** Renders the bank into `bank` and `samples`, never holding the main thread longer than one sound past 8 ms. */
export async function renderBank( bank, samples, report = {} ) {

	const t0 = performance.now();
	let slice = t0, busy = 0, longest = 0;
	const step = async ( work ) => {

		const a = performance.now();
		work();
		const d = performance.now() - a;
		busy += d; longest = Math.max( longest, d );
		if ( performance.now() - slice > 8 ) { await yieldToPage(); slice = performance.now(); }

	};
	const music = async () => { for ( let i = 0; i < INSTRUMENT_COUNT; i ++ ) await step( () => { const s = renderInstrument( i ); samples.set( s.name, toAudioBuffer( s.chans ) ); } ); };
	for ( const def of DEFS ) {

		// music instruments go in early, so the track is playing within the first moments
		if ( def.name === 'zap0' ) await music();
		const entry = { def, buffers: [] };
		bank.set( def.name, entry );
		for ( let v = 0; v < def.variations; v ++ ) await step( () => { entry.buffers.push( toAudioBuffer( renderSound( def, v ) ) ); } );

	}

	Object.assign( report, { ms: performance.now() - t0, busyMs: busy, longestMs: longest } );
	return report;

}

/** Graph, voices, music and event mapping on any BaseAudioContext. The measurements use it with an OfflineAudioContext. */
export function createSession( ac, bank, samples, { engine, ctx, time = () => ac.currentTime, offline = false, random } = {} ) {

	const mix = createMix( ac );
	const voices = createVoices( ac, mix, bank, { clock: time, offline, random } );
	const music = createMusic( ac, mix.musicIn, samples, random );
	mix.musicVol.gain.value = MUSIC_GAIN;

	const where = { pan: 0, gain: 1 };
	const fpos = { x: 0, y: 1, z: 0 };

	/** Stereo position from where the point appears on screen, plus gentle distance attenuation. */
	function pan( pos ) {

		where.pan = 0; where.gain = 1;
		const cam = engine?.camera;
		if ( ! pos || ! cam ) return where;
		const e = cam.matrixWorld.elements;
		const x = pos.x - e[ 12 ], y = pos.y - e[ 13 ], z = pos.z - e[ 14 ];
		const side = x * e[ 0 ] + y * e[ 1 ] + z * e[ 2 ], depth = - ( x * e[ 8 ] + y * e[ 9 ] + z * e[ 10 ] );
		const half = Math.max( 1.5, Math.abs( depth ) ) * Math.tan( cam.fov * Math.PI / 360 ) * cam.aspect;
		where.pan = clamp( side / half * 0.75, - 0.85, 0.85 );
		where.gain = 1 / ( 1 + Math.max( 0, Math.hypot( x, y, z ) - 8 ) * 0.035 );
		return where;

	}

	function fighterPos( f ) {

		const p = ctx?.fighters?.views?.[ f ]?.root?.position;
		if ( ! p ) return null;
		fpos.x = p.x; fpos.y = p.y + 1; fpos.z = p.z;
		return fpos;

	}

	const sys = { time, voices, mix, pan, fighterPos };
	const reactions = createReactions( sys );
	const last = { world: 1, cutoff: 0, focus: 1, focusGain: 1 };

	function intensity( game ) {

		const s = game?.state;
		if ( ! s || s.phase === 'title' || s.phase === 'result' || s.phase === 'ko' ) return 0;
		const [ a, b ] = s.players;
		if ( s.round >= 3 || ( a.wins >= 1 && b.wins >= 1 ) ) return 3;
		for ( const p of s.players ) if ( p.hp < p.maxHp * 0.3 || p.meter >= p.maxMeter - 0.01 ) return 2;
		return 1;

	}

	/** Cheap per-frame follow-up: only schedules automation when a value changes. */
	function update( game ) {

		const t = time();
		const paused = !! game?.state?.paused;
		const scale = paused ? 1 : engine?.time?.scale ?? 1;
		voices.setRate( scale, t );
		const cutoff = mix.slowCutoff( scale );
		if ( Math.abs( cutoff - last.cutoff ) > 50 ) { last.cutoff = cutoff; mix.set( mix.slowLP.frequency, cutoff, t ); }
		// attract mode sits under the menu; pause silences the world but not the interface
		const world = paused ? 0 : game?.state?.phase === 'title' ? 0.55 : 1;
		if ( world !== last.world ) { last.world = world; mix.set( mix.world.gain, world, t, 0.03 ); mix.set( mix.ambDuck.gain, paused ? 0.35 : 1, t, 0.1 ); }

		sys.attract = game?.state?.phase === 'title';
		reactions.update( t, game );

		const st = reactions.state;
		const inSuper = st.focus > t, frozen = st.hitstopUntil > t;
		const focus = paused ? 500 : frozen ? 650 : inSuper ? 1100 : 20000;
		const focusGain = paused ? 0.5 : frozen ? 0.7 : inSuper ? 0.6 : 1;
		if ( focus !== last.focus ) { mix.set( mix.musicLP.frequency, focus, t, focus < last.focus ? 0.008 : 0.09 ); last.focus = focus; }
		if ( focusGain !== last.focusGain ) { mix.set( mix.musicFocus.gain, focusGain, t, 0.03 ); last.focusGain = focusGain; }
		music.setLevel( intensity( game ), t );

	}

	function ambience() {

		const t = time();
		voices.loop( 'wind', 'wind', { t, bus: 'amb', gain: 0.2, fadeIn: 2.5 } );
		voices.loop( 'rumble', 'rumble', { t, bus: 'amb', gain: 0.34, fadeIn: 4 } );

	}

	return { ac, mix, voices, music, reactions, update, ambience, intensity, pan };

}

export async function createAudio( engine, ctx ) {

	const supported = typeof window !== 'undefined' && !! ( window.AudioContext && window.AudioBuffer && window.OfflineAudioContext );
	const bank = new Map(), samples = new Map();
	const volume = { volume: 0.9, music: 1, sfx: 1 };
	const report = { ms: 0, busyMs: 0, longestMs: 0 };
	let session = null, muted = false, timer = 0, rendering = null, disposed = false;
	const offs = [];
	let done;
	const whenReady = new Promise( ( r ) => { done = r; } );

	function render() {

		if ( ! supported ) { done( report ); return whenReady; }
		rendering ??= renderBank( bank, samples, report ).then( done, ( e ) => { console.warn( '[audio] synthesis failed', e ); done( report ); } );
		return whenReady;

	}

	function applyVolume() {

		if ( ! session ) return;
		const t = session.ac.currentTime, m = session.mix;
		m.set( m.master.gain, muted || document.hidden ? 0 : volume.volume, t, 0.02 );
		m.set( m.musicVol.gain, MUSIC_GAIN * volume.music, t, 0.05 );
		m.set( m.sfxVol.gain, volume.sfx, t, 0.05 );

	}

	function pump() {

		const s = session;
		if ( ! s || s.ac.state !== 'running' ) return;
		if ( samples.has( 'pad' ) ) { s.music.start( s.ac.currentTime + 0.05 ); s.music.pump( s.ac.currentTime + LOOKAHEAD ); }
		if ( bank.get( 'rumble' )?.buffers.length ) s.ambience();

	}

	function unlock() {

		if ( ! supported || disposed ) return false;
		if ( ! session ) {

			try {

				const ac = new AudioContext( { latencyHint: 'interactive' } );
				session = createSession( ac, bank, samples, { engine, ctx } );
				applyVolume();
				timer = setInterval( pump, PUMP_MS );

			} catch { return false; } // no output device or too many contexts: stay silent

		}

		if ( session.ac.state !== 'running' && ! document.hidden ) session.ac.resume().catch( () => {} );
		render();
		return true;

	}

	const listen = ( target, type, fn, options ) => { target.addEventListener( type, fn, options ); offs.push( () => target.removeEventListener( type, fn, options ) ); };

	if ( supported ) {

		for ( const type of [ 'pointerdown', 'keydown', 'touchstart', 'click' ] ) listen( window, type, unlock, { capture: true, passive: true } );
		listen( window, 'keydown', ( e ) => {

			if ( e.code !== 'KeyM' || e.repeat || e.ctrlKey || e.metaKey || e.altKey || /^(INPUT|TEXTAREA|SELECT)$/.test( e.target?.tagName ) ) return;
			api.mute( ! muted );

		} );
		listen( document, 'visibilitychange', () => {

			if ( ! session ) return;
			if ( document.hidden ) session.ac.suspend().catch( () => {} );
			else session.ac.resume().catch( () => {} );
			applyVolume();

		} );

	}

	// one subscription per event; they do nothing until the context runs
	const names = [ 'move:start', 'move:active', 'hit', 'block', 'clash', 'footstep', 'jump', 'land', 'dash', 'backdash', 'airdash', 'teleport', 'slide', 'knockdown', 'groundbounce', 'wallbounce', 'charge:start', 'charge:stop', 'powerup', 'projectile:spawn', 'projectile:hit', 'projectile:end', 'beam:charge', 'beam:start', 'beam:hit', 'beam:end', 'super:start', 'super:beat', 'super:end', 'hitstop', 'match:intro', 'round:start', 'round:fight', 'round:end', 'match:end', 'match:reset', 'ui:move', 'ui:confirm' ];
	for ( const name of names ) offs.push( engine.events.on( name, ( p ) => { if ( session && session.ac.state === 'running' ) session.reactions.handlers[ name ]( p ); } ) );

	const setOne = ( key, value ) => { if ( key in volume && Number.isFinite( + value ) ) { volume[ key ] = clamp( + value, 0, 1 ); applyVolume(); } };
	offs.push( engine.events.on( 'setting', ( p ) => setOne( p.key, p.value ) ) );

	const api = {
		whenReady,
		unlock,
		/** Starts synthesis in the background; boot does not wait for it. */
		ready() { render(); if ( navigator.userActivation?.hasBeenActive ) unlock(); },
		update() {

			if ( session && session.ac.state === 'running' ) session.update( ctx.game );

		},
		setVolume: ( v ) => setOne( 'volume', v ),
		setMusicVolume: ( v ) => setOne( 'music', v ),
		setSfxVolume: ( v ) => setOne( 'sfx', v ),
		mute( on = true ) { muted = !! on; applyVolume(); },
		toggleMute() { api.mute( ! muted ); return muted; },
		get muted() { return muted; },
		get session() { return session; },
		get bank() { return bank; },
		get samples() { return samples; },
		stats() {

			return {
				state: session?.ac.state ?? 'none', render: { ...report }, sounds: bank.size,
				voices: session?.voices.voices.length ?? 0, loops: session ? [ ...session.voices.loops.keys() ] : [],
				nodes: ( session?.voices.stats.nodes ?? 0 ) + ( session?.music.stats.nodes ?? 0 ),
				...( session ? { peakVoices: session.voices.stats.peak, started: session.voices.stats.started, stolen: session.voices.stats.stolen, rejected: session.voices.stats.rejected, notes: session.music.stats.notes, level: session.music.level } : {} )
			};

		},
		dispose() {

			disposed = true;
			clearInterval( timer );
			for ( const off of offs ) off();
			session?.ac.close().catch( () => {} );
			session = null;

		}
	};

	return api;

}
