// Persisted player settings and how they reach the engine. Only values the player changed are applied, so URL flags keep working.

const KEY = 'ashfall.ui.v1';

export const TOGGLE_LABELS = {
	gi: 'Global illumination', ssgi: 'Screen-space GI', vsm: 'Virtual shadow maps', contact: 'Contact shadows', fog: 'Volumetric light', pom: 'Parallax ground',
	dirt: 'Dirt physics', particles: 'Smoke and particles', energy: 'Energy effects', bloom: 'Bloom', motionBlur: 'Motion blur', taa: 'Temporal AA', screenFx: 'Screen effects'
};

export const DIFFICULTIES = [ 'EASY', 'NORMAL', 'HARD', 'ONI' ];

export function createSettings( engine, ctx ) {

	let data = {};
	try { data = JSON.parse( localStorage.getItem( KEY ) ) || {}; } catch { /* private mode or corrupt value: defaults */ }
	const save = () => { try { localStorage.setItem( KEY, JSON.stringify( data ) ); } catch { /* storage unavailable */ } };

	const motion = matchMedia( '(prefers-reduced-motion: reduce)' );
	const post = () => ctx.post ?? engine.post;
	const listeners = [];

	const S = {
		data,
		get reduced() { return data.reduced ?? motion.matches; },
		get fx() { return data.fx ?? 1; },
		get volume() { return data.volume ?? 0.9; },
		get music() { return data.music ?? 1; },
		get sfx() { return data.sfx ?? 1; },
		get difficulty() { return data.difficulty ?? 1; },
		get perf() { return !! data.perf; },
		get hdrMode() { return data.hdrMode ?? engine.opts?.hdr ?? 'auto'; },
		get scale() { return engine.quality?.renderScale ?? 1; },
		get auto() { return engine.quality?.auto ?? false; },
		onChange( fn ) { listeners.push( fn ); },

		set( key, value ) {

			data[ key ] = value;
			save();
			apply( key );
			for ( const fn of listeners ) fn( key );

		},

		toggle( key, on ) {

			( data.toggles ??= {} )[ key ] = on;
			engine.toggles[ key ] = on;
			engine.resetHistory = true;
			save();

		},

		hdr() { return post()?.hdr ?? null; },
		post,

		applyAll() {

			for ( const k in data.toggles ?? {} ) if ( k in engine.toggles ) engine.toggles[ k ] = data.toggles[ k ];
			for ( const k of [ 'fx', 'scale', 'auto', 'peak', 'paper', 'hdrMode', 'difficulty', 'volume', 'music', 'sfx' ] ) if ( data[ k ] !== undefined ) apply( k );
			apply( 'reduced' );
			apply( 'volume' );

		}
	};

	function apply( key ) {

		const p = post();
		if ( key === 'fx' || key === 'reduced' ) { if ( p ) p.fxIntensity = S.reduced ? Math.min( S.fx, 0.4 ) : S.fx; }
		else if ( key === 'scale' && engine.quality ) engine.quality.renderScale = data.scale;
		else if ( key === 'auto' && engine.quality ) engine.quality.auto = data.auto;
		else if ( key === 'volume' || key === 'music' || key === 'sfx' ) engine.events.emit( 'setting', { key, value: S[ key ] } );
		else if ( key === 'difficulty' ) ctx.game?.setDifficulty?.( data.difficulty );
		else if ( key === 'peak' && p?.hdr ) p.hdr.peakNits = data.peak;
		else if ( key === 'paper' && p?.hdr ) p.hdr.paperWhiteNits = data.paper;
		else if ( key === 'hdrMode' && p?.setHDR ) p.setHDR( data.hdrMode === 'on' || ( data.hdrMode === 'auto' && !! p.hdr?.displayCapable ) );

	}

	// in auto, moving the window to another display switches the output with it
	matchMedia( '(dynamic-range: high)' ).addEventListener?.( 'change', ( e ) => {

		if ( S.hdrMode === 'auto' ) post()?.setHDR?.( e.matches );
		for ( const fn of listeners ) fn( 'hdrMode' );

	} );

	return S;

}
