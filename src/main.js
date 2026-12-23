// Boot. Each system is a module with a real implementation and a stub.
//   ?only=dirt,vsm   use the real module only for these, stubs for the rest (default: everything real)
//   ?manual          no animation loop: drive frames with G.step(n) (background tabs do not get requestAnimationFrame)
//   ?hdr=on|off      force HDR output, default auto
//   ?size=1920x1080  fixed output size
import { Engine } from './core/engine.js';
import { Governor } from './core/governor.js';
import { Lighting } from './render/lighting/index.js';

const q = new URLSearchParams( location.search );
const only = q.has( 'only' ) ? q.get( 'only' ).split( ',' ).filter( Boolean ) : null;
const real = ( n ) => only === null || only.includes( n );

const MODULES = {
	arena: [ () => import( './world/arena/index.js' ), () => import( './stubs/arena.js' ), 'createArena' ],
	fighters: [ () => import( './fighters/index.js' ), () => import( './stubs/fighters.js' ), 'createFighters' ],
	dirt: [ () => import( './world/dirt/index.js' ), () => import( './stubs/misc.js' ), 'createDirt' ],
	vsm: [ () => import( './render/vsm/index.js' ), () => import( './stubs/render.js' ), 'createVSM' ],
	gi: [ () => import( './render/gi/index.js' ), () => import( './stubs/render.js' ), 'createGI' ],
	post: [ () => import( './render/post/index.js' ), () => import( './stubs/render.js' ), 'createPost' ],
	energy: [ () => import( './vfx/energy/index.js' ), () => import( './stubs/misc.js' ), 'createEnergy' ],
	particles: [ () => import( './vfx/particles/index.js' ), () => import( './stubs/misc.js' ), 'createParticles' ],
	game: [ () => import( './game/index.js' ), () => import( './stubs/game.js' ), 'createGame' ],
	ui: [ () => import( './ui/index.js' ), () => import( './stubs/misc.js' ), 'createUI' ],
	audio: [ () => import( './audio/index.js' ), () => import( './stubs/misc.js' ), 'createAudio' ]
};

// ?anim: a capsule figure driven by the real Animator, for working on motion without the character models.
if ( q.has( 'anim' ) ) MODULES.fighters[ 0 ] = MODULES.fighters[ 1 ] = () => import( './fighters/anim/preview.js' );

const boot = document.getElementById( 'boot' ), bootText = document.getElementById( 'boot-text' );
const say = ( t ) => { if ( bootText ) bootText.textContent = t; };

async function main() {

	const size = q.get( 'size' )?.split( 'x' ).map( Number );
	const engine = await Engine.create( { canvas: document.getElementById( 'view' ), hdr: q.get( 'hdr' ) ?? 'auto', size } );
	const ctx = {};
	engine.ctx = ctx;
	// a driver reset takes every texture with it: say so instead of leaving a frozen picture
	engine.gpu.device.lost.then( ( { reason } ) => {

		if ( reason === 'destroyed' ) return;
		window.G?.stop();
		say( 'The graphics device was reset. Press any key to reload.' );
		boot?.classList.remove( 'done' ); boot?.classList.add( 'failed' );
		for ( const type of [ 'keydown', 'pointerdown' ] ) addEventListener( type, () => location.reload(), { once: true } );

	} );
	engine.lighting = new Lighting( engine );
	await engine.lighting.defaultSky();

	for ( const [ name, [ realImport, stubImport, fn ] ] of Object.entries( MODULES ) ) {

		say( name );
		let mod;
		try { mod = await ( await ( real( name ) ? realImport() : stubImport() ) )[ fn ]( engine, ctx ); } catch ( e ) {

			console.error( `[boot] module "${ name }" failed, using its stub`, e );
			( window.__bootErrors ??= [] ).push( `${ name }: ${ e.stack || e }` );
			mod = await ( await stubImport() )[ fn ]( engine, ctx );

		}

		ctx[ name ] = mod;
		if ( name === 'vsm' || name === 'gi' || name === 'post' ) engine[ name ] = mod;

	}

	if ( q.has( 'example' ) ) await ( await import( './stubs/example.js' ) ).createExample( engine );
	say( 'shaders' );
	await engine.lighting.build();
	for ( const name in ctx ) await ctx[ name ].ready?.();   // optional second-phase init, all modules exist now

	const update = ( realDt ) => {

		const t = engine.time;
		ctx.game.update?.( realDt );                 // owns time.scale, fighter roots, camera
		t.dt = realDt * t.scale;
		t.game += t.dt;
		ctx.fighters.update( t.dt );
		for ( const n of [ 'energy', 'dirt', 'particles', 'arena' ] ) ctx[ n ].update?.( t.dt, realDt );
		for ( const n of [ 'post', 'ui', 'audio' ] ) ctx[ n ].update?.( realDt );

	};

	// ---- debug handle, used by tests and by the dev workflow
	const G = window.G = {
		engine, ctx, get game() { return ctx.game; }, running: false, governor: new Governor( engine ),
		/** Renders n frames of dt seconds each, without requestAnimationFrame. */
		async step( n = 1, dt = 1 / 60 ) { for ( let i = 0; i < n; i ++ ) { engine.frame( dt, update ); if ( i % 8 === 7 ) await engine.gpu.queue.onSubmittedWorkDone(); } await engine.gpu.queue.onSubmittedWorkDone(); return engine.time.frame; },
		/** Saves the current frame to .snaps/<name>.png (dev server only). maxW limits the width. */
		async snap( name = 'snap', maxW = 1600 ) {

			engine.frame( 1e-4, update );
			const c = engine.gpu.canvas, k = Math.min( 1, maxW / c.width ), o = document.createElement( 'canvas' );
			o.width = Math.round( c.width * k ); o.height = Math.round( c.height * k );
			const g2 = o.getContext( '2d' ); g2.imageSmoothingQuality = 'high'; g2.drawImage( c, 0, 0, o.width, o.height );
			const blob = await new Promise( ( r ) => o.toBlob( r, 'image/png' ) );
			return ( await ( await fetch( '/__snap?name=' + encodeURIComponent( name ), { method: 'POST', body: blob } ) ).json() ).file;

		},
		/** Steps until an event fires (then a few frames more). Returns its payload, or null after maxFrames. G.until('beam:start', 6) */
		async until( type, extra = 0, maxFrames = 1600 ) {

			let hit = null;
			const off = engine.events.on( type, ( p ) => { hit ??= p ?? {}; } );
			for ( let i = 0; i < maxFrames && ! hit; i ++ ) await G.step( 1 );
			off();
			if ( hit && extra ) await G.step( extra );
			return hit;

		},
		/** Contact sheet: n frames, `every` frames apart, in one PNG. The best way to judge motion and timing. crop = [x, y, w, h] in 0..1. */
		async sheet( name, n = 12, every = 2, { cols = 4, width = 2000, crop = [ 0, 0, 1, 1 ], dt = 1 / 60 } = {} ) {

			const c = engine.gpu.canvas, cw = Math.floor( width / cols ), sw = c.width * crop[ 2 ], sh = c.height * crop[ 3 ], ch = Math.round( cw * sh / sw );
			const o = document.createElement( 'canvas' ); o.width = cw * cols; o.height = ch * Math.ceil( n / cols );
			const g2 = o.getContext( '2d' ); g2.imageSmoothingQuality = 'high'; g2.font = '14px monospace';
			for ( let i = 0; i < n; i ++ ) {

				for ( let k = 0; k < every; k ++ ) engine.frame( dt, update );
				const x = ( i % cols ) * cw, y = Math.floor( i / cols ) * ch;
				g2.drawImage( c, c.width * crop[ 0 ], c.height * crop[ 1 ], sw, sh, x, y, cw - 2, ch - 2 );
				g2.fillStyle = '#fff'; g2.fillText( `+${ ( i + 1 ) * every }f`, x + 6, y + 16 );
				if ( i % 4 === 3 ) await engine.gpu.queue.onSubmittedWorkDone();

			}

			const blob = await new Promise( ( r ) => o.toBlob( r, 'image/png' ) );
			return ( await ( await fetch( '/__snap?name=' + encodeURIComponent( name ), { method: 'POST', body: blob } ) ).json() ).file;

		},
		cam( p ) { ctx.game.camPreset = p; }, fire( type, payload ) { engine.events.emit( type, payload ); },
		view( i ) { engine.debugView = i; },
		errors() { return [ ...( window.__bootErrors ?? [] ), ...engine.gpu.errors ]; },
		/** Renders n frames back to back and reports GPU/CPU milliseconds: { gpu:{avg,p50,p95,max}, cpu, passes }. */
		async bench( n = 120, dt = 1 / 60 ) {

			// Two frames in flight keep the GPU busy. Waiting for every frame lets its clock drop and inflates the numbers.
			const T = engine.gpu.timer, cpu = [], flight = [];
			for ( let i = - 60; i < n; i ++ ) {

				if ( i === 0 ) { await Promise.all( flight ); await new Promise( ( r ) => setTimeout( r, 30 ) ); T.history.length = 0; }
				const a = performance.now(); engine.frame( dt, update ); if ( i >= 0 ) cpu.push( performance.now() - a );
				flight.push( engine.gpu.queue.onSubmittedWorkDone() );
				if ( flight.length > 2 ) await flight.shift();

			}

			await Promise.all( flight ); await new Promise( ( r ) => setTimeout( r, 80 ) );
			const s = T.history.slice().sort( ( a, b ) => a - b ), c = cpu.sort( ( a, b ) => a - b ), at = ( a, p ) => + ( a[ Math.min( a.length - 1, Math.floor( a.length * p ) ) ] ?? 0 ).toFixed( 2 );
			return { res: [ engine.width, engine.height ], frames: s.length, gpu: { avg: + ( s.reduce( ( a, b ) => a + b, 0 ) / Math.max( 1, s.length ) ).toFixed( 2 ), p50: at( s, 0.5 ), p95: at( s, 0.95 ), max: at( s, 1 ) }, cpu: { p50: at( c, 0.5 ), p95: at( c, 0.95 ) }, passes: Object.fromEntries( Object.entries( T.smooth ).sort( ( a, b ) => b[ 1 ] - a[ 1 ] ).map( ( [ k, v ] ) => [ k, + v.toFixed( 3 ) ] ) ) };

		},
		start() { if ( G.running ) return; G.running = true; last = performance.now(); requestAnimationFrame( loop ); }, stop() { G.running = false; }
	};
	let last = performance.now(), fps = 60;
	const loop = ( now ) => {

		if ( ! G.running ) return;
		requestAnimationFrame( loop );
		const dt = Math.max( 0.001, ( now - last ) / 1000 ); last = now;
		fps = fps * 0.95 + ( 1 / dt ) * 0.05; engine.perf.fps = fps;
		G.governor.tick( dt * 1000 );
		engine.frame( dt, update );

	};

	engine.frame( 1 / 60, update );
	boot?.classList.add( 'done' );
	window.__ready = true;
	if ( ! q.has( 'manual' ) ) G.start();

}

main().catch( ( e ) => { console.error( e ); ( window.__bootErrors ??= [] ).push( String( e.stack || e ) ); say( e.message ); boot?.classList.add( 'failed' ); } );
