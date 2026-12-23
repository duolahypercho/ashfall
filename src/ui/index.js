// ASHFALL user interface: fight HUD, announcer, super cut-ins, menus, settings and the performance overlay. DOM only.
import './style.css';
import { el, put } from './dom.js';
import { createHud } from './hud.js';
import { createShow } from './show.js';
import { createSettings } from './settings.js';
import { createMenus } from './menus.js';
import { createPerf } from './perf.js';
import { installReactions } from './reactions.js';

export async function createUI( engine, ctx ) {

	const host = document.getElementById( 'ui' );
	host.textContent = '';
	const root = el( 'div', 'af', host );

	// one unit is a pixel of the 1080p design; narrow windows are limited by width instead
	const resize = () => {

		const w = host.clientWidth || innerWidth, h = host.clientHeight || innerHeight;
		root.style.setProperty( '--u', Math.max( 0.42, Math.min( h / 1080, w / 1500 ) ) + 'px' );
		root.classList.toggle( 'narrow', w / h < 1.25 );

	};

	resize();
	addEventListener( 'resize', resize );

	const hud = createHud( root );
	const show = createShow( root );
	const demoHint = el( 'div', 'demo-hint', root, '<kbd>Esc</kbd> Menu &nbsp; <kbd>F1</kbd> Performance' );
	const S = createSettings( engine, ctx );
	const perf = createPerf( root, engine );
	const menus = createMenus( root, engine, ctx, S );
	installReactions( engine, ctx, { hud, show } );
	S.onChange( ( key ) => { if ( key === 'perf' ) perf.set( S.perf ); if ( key === 'reduced' ) put.cls( root, 'calm', S.reduced ); } );
	put.cls( root, 'calm', S.reduced );

	window.addEventListener( 'keydown', ( e ) => {

		if ( e.code === 'F1' ) S.set( 'perf', ! S.perf );
		else if ( e.code === 'F2' ) perf.stepView( - 1 );
		else if ( e.code === 'F3' ) perf.stepView( 1 );
		else return;
		e.preventDefault();

	} );

	let phase = '', paused = false, announced = null, resultTime = 0;

	function update( realDt ) {

		const game = ctx.game, state = game?.state;
		perf.update( realDt );
		if ( ! state ) return;

		if ( state.phase !== phase ) {

			const was = phase;
			phase = state.phase;
			resultTime = 0;
			if ( phase === 'title' ) { show.clear(); menus.root( 'title' ); }
			else if ( was === 'title' || was === 'result' ) menus.close();
			if ( phase === 'intro' && was !== 'fight' ) hud.reset();
			if ( phase === 'result' ) show.clear();

		}

		// a gamepad Start on a title or result screen must not freeze the scene behind it
		if ( state.paused && ( phase === 'title' || phase === 'result' ) ) game.pause?.( false );
		else if ( !! state.paused !== paused ) {

			paused = !! state.paused;
			if ( paused ) menus.root( 'pause' ); else if ( menus.screen && phase !== 'title' && phase !== 'result' ) menus.close();

		}

		if ( phase === 'result' && ! menus.screen && ( resultTime += realDt ) > 0.7 ) menus.root( 'result' );

		const a = state.announce;
		if ( a !== announced ) {

			announced = a;
			if ( a && phase !== 'title' && phase !== 'result' ) show.announce( a.text, a.sub );

		}

		const dt = paused ? 0 : realDt;
		const cut = show.cutting;
		const inMatch = phase !== 'title' && phase !== 'result' && ! paused;
		put.cls( root, 'no-hud', phase === 'title' || phase === 'result' );
		put.cls( root, 'paused', paused );
		// ultimates are staged like a cutscene: the bars step back until they are over
		put.cls( root, 'cine', !! game.sim?.cine );
		put.cls( root, 'cutting', !! cut );
		put.show( demoHint, inMatch && state.mode === 'demo' );
		if ( phase !== 'title' ) hud.update( state, dt, S.reduced );
		show.update( dt, S.reduced );
		menus.update( realDt );

	}

	return {
		update,
		hud, show, menus, perf, settings: S,
		async ready() {

			S.applyAll();
			perf.set( S.perf );

		}
	};

}
