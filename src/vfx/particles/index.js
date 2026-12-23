// GPU particles: lit flipbook smoke and dust, sparks, embers, ash, energy motes, explosions.
// emit(kind, { pos, dir?, power?, color? (fighter 0|1, or [r,g,b] for 'smoke'), count?, radius?, speed?, life?, duration? })
// kinds: sparks flakes smoke dust dustRing embers motes explosion column
import * as THREE from 'three/webgpu';
import { STAGE } from '../../core/gpu.js';
import { registerChunk } from '../../core/chunks.js';
import { ENERGY, SPARK } from '../../core/palette.js';
import { bakeFlipbooks } from './bake.js';
import { createEffects } from './effects.js';
import { bindReactions } from './reactions.js';
import shared from './shared.wgsl?raw';
import simCode from './sim.wgsl?raw';
import smokeCode from './smoke.wgsl?raw';
import compositeCode from './composite.wgsl?raw';
import sparksCode from './sparks.wgsl?raw';

registerChunk( 'pshared', shared );

const SMOKE_CAP = 2048, SMOKE_RING = 1536, SPARK_CAP = 65536, SPARK_RING = 57344, AMBIENT_CAP = 5200;
const MAX_EM = 192, EM_FLOATS = 32, SIM_BYTES = 16 * 3 + 16 * 4 + 16 * 4 + 16 * 16;

export async function createParticles( engine, ctx ) {

	const { gpu } = engine;
	const flip = await bakeFlipbooks( engine );
	console.log( `[particles] flipbooks baked in ${ flip.ms.toFixed( 0 ) } ms` );

	const buf = ( n, size, kinds ) => gpu.buffer( 'particles.' + n, size, kinds );
	const B = {
		sim: buf( 'sim', SIM_BYTES, 'uniform' ),
		emitters: buf( 'emitters', MAX_EM * EM_FLOATS * 4 ),
		smoke: buf( 'smoke', SMOKE_CAP * 96 ),
		sparks: buf( 'sparks', SPARK_CAP * 48 ),
		ambient: buf( 'ambient', AMBIENT_CAP * 32 ),
		keys: buf( 'keys', SMOKE_CAP * 4 ),
		alive: buf( 'alive', SPARK_CAP * 4 ),
		args: buf( 'args', 36, 'storage+indirect' ),
		splits: buf( 'splits', ( 4 + 512 * 8 ) * 4 ),
		draw: buf( 'draw', 16 * 13, 'uniform' )
	};

	// ---- compute
	// one layout per entry point, holding only what it touches: stays within 8 storage buffers per stage
	const simModule = gpu.module( 'particles.sim', simCode );
	const slots = [ B.sim, B.emitters, B.smoke, B.sparks, B.ambient, B.keys, B.alive, B.args, B.splits ];
	const P = {};
	await Promise.all( Object.entries( {
		spawnSmoke: [ 0, 1, 2 ], spawnSparks: [ 0, 1, 3 ], updateSmoke: [ 0, 2, 5, 7 ], sortSmoke: [ 5 ],
		updateSparks: [ 0, 3, 6, 7, 8 ], split: [ 0, 3, 8 ], initAmbient: [ 0, 4 ], updateAmbient: [ 0, 4 ]
	} ).map( async ( [ entry, used ] ) => {

		const bgl = gpu.device.createBindGroupLayout( { label: 'particles.' + entry, entries: used.map( ( binding ) => ( { binding, visibility: STAGE.COMPUTE, buffer: { type: binding === 0 ? 'uniform' : binding === 1 ? 'read-only-storage' : 'storage' } } ) ) } );
		const pipe = await gpu.computePipeline( 'particles.' + entry, simModule, [ bgl ], { entry } );
		const bg = gpu.device.createBindGroup( { layout: bgl, entries: used.map( ( binding ) => ( { binding, resource: { buffer: slots[ binding ] } } ) ) } );
		P[ entry ] = { pipe, bg };

	} ) );

	// ---- full resolution sparks and ambient
	const VF = STAGE.VERTEX | STAGE.FRAGMENT;
	const sparkBGL = gpu.bgl( 'particles.sparks', [ 'uniform', 'read', 'read', 'read' ], VF );
	const hdrTarget = ( blend ) => ( { targets: [ { format: 'rgba16float', blend } ], depth: { write: false, compare: 'less-equal' }, topology: 'triangle-strip' } );
	const sparkModule = gpu.module( 'particles.sparks', sparksCode );
	const [ sparkPipe, ambientPipe ] = await Promise.all( [
		gpu.renderPipeline( 'particles.sparks', sparkModule, [ sparkBGL ], hdrTarget( 'add' ) ),
		gpu.renderPipeline( 'particles.ambient', sparkModule, [ sparkBGL ], { ...hdrTarget( 'premul' ), vs: 'vsAmbient', fs: 'fsAmbient' } )
	] );
	const sparkBG = gpu.bindGroup( 'particles.sparks', sparkBGL, [ B.draw, B.sparks, B.alive, B.ambient ] );

	const drawData = new Float32Array( 52 );
	const ramps = [
		[ SPARK.hot, SPARK.mid, SPARK.cold ],
		[ ENERGY[ 0 ].hot, ENERGY[ 0 ].main, ENERGY[ 0 ].accent ],
		[ ENERGY[ 1 ].hot, ENERGY[ 1 ].main, ENERGY[ 1 ].main.map( ( v ) => v * 0.3 ) ],
		[ [ 0.86, 0.95, 1.0 ], [ 0.28, 0.6, 1.0 ], [ 0.04, 0.09, 0.4 ] ]
	];
	ramps.forEach( ( r, i ) => r.forEach( ( c, j ) => drawData.set( c, ( i * 3 + j ) * 4 ) ) );

	// ---- smoke (needs the shadow and GI chunks, so it is built in ready())
	const smokeBGL = gpu.bgl( 'particles.smoke', [ { type: 'read', vis: STAGE.VERTEX }, { type: 'read', vis: STAGE.VERTEX }, 'texArray', 'texArray', 'ftex' ], VF );
	const compBGL = gpu.bgl( 'particles.composite', [ 'ftex', 'ftex', 'tex' ], STAGE.FRAGMENT );
	const compPipe = await gpu.renderPipeline( 'particles.composite', compositeCode, [ compBGL ], { targets: [ { format: 'rgba16float', blend: 'premul' } ], depth: { write: false, compare: 'always' } } );
	const indices = [];
	for ( let y = 0; y < 2; y ++ ) for ( let x = 0; x < 2; x ++ ) {

		const a = y * 3 + x;
		// split every cell through the centre vertex so light inside a puff interpolates radially
		if ( ( x + y ) % 2 === 0 ) indices.push( a, a + 1, a + 4, a, a + 4, a + 3 ); else indices.push( a, a + 1, a + 3, a + 1, a + 4, a + 3 );

	}

	const indexBuf = buf( 'quad', new Uint16Array( indices ), 'index' );
	let smokePipe = null, smokeBG = null, compBG = null, target = null, targetView = null;

	engine.onResize( ( w, h ) => {

		target?.destroy();
		target = gpu.texture( 'particles.half', { size: [ Math.ceil( w / 2 ), Math.ceil( h / 2 ) ], format: 'rgba16float', usage: 'sampled+render' } );
		targetView = target.createView();
		smokeBG = gpu.bindGroup( 'particles.smoke', smokeBGL, [ B.smoke, B.keys, flip.atlasA.createView( { dimension: '2d-array' } ), flip.atlasB.createView( { dimension: '2d-array' } ), engine.tex.linDepth ] );
		compBG = gpu.bindGroup( 'particles.composite', compBGL, [ targetView, engine.tex.linDepth, engine.tex.gAlbedo ] );

	} );

	// ---- CPU side: emitter list, lifetimes, per-frame uniforms
	const sim = new ArrayBuffer( SIM_BYTES ), simF = new Float32Array( sim ), simU = new Uint32Array( sim );
	const emData = new Float32Array( MAX_EM * EM_FLOATS ), emU = new Uint32Array( emData.buffer );
	const state = {
		smokeList: [], sparkList: [], smokeHead: 0, sparkHead: 0, smokeUntil: 0, sparkUntil: 0, simTime: 0, seed: 1,
		attract: new Float32Array( 16 ), push: new Float32Array( 64 ), pushCount: 0, wind: new THREE.Vector3( 0.42, 0, 0.12 ), needsReset: true
	};
	// smoke emission colours by id: 0 natural fire, 1 storm, 2 hellfire
	const glow = new Float32Array( 16 );
	glow.set( ENERGY[ 0 ].main, 4 ); glow.set( [ 1.0, 0.22, 0.04 ], 8 );

	const api = createEffects( engine, ctx, state, { SMOKE_CAP, SPARK_RING } );
	bindReactions( engine, ctx, api );

	const reset = () => {

		const enc = gpu.enc;
		for ( const b of [ B.smoke, B.sparks, B.splits ] ) enc.clearBuffer( b );
		state.smokeHead = state.sparkHead = 0;
		state.smokeUntil = state.sparkUntil = 0;

	};

	const argsInit = new Uint32Array( [ 24, 0, 0, 0, 0, 4, 0, 0, 0 ] ), zero4 = new Uint32Array( 1 );

	engine.addPass( 'sim', 'particles.sim', ( g ) => {

		if ( ! engine.toggles.particles ) { state.smokeList.length = state.sparkList.length = 0; state.pushCount = 0; return; }
		const init = state.needsReset;
		if ( init ) { reset(); state.needsReset = false; }

		// pack emitters: all smoke first, then all sparks
		let n = 0, smokeSpawn = 0, sparkSpawn = 0;
		for ( const e of state.smokeList ) if ( n < MAX_EM && smokeSpawn + e.count <= SMOKE_CAP ) {

			emData.set( e.data, n * EM_FLOATS ); emU.set( [ smokeSpawn, e.count, e.type, 0 ], n * EM_FLOATS + 28 );
			smokeSpawn += e.count; n ++;

		}

		const nSmoke = n;
		for ( const e of state.sparkList ) if ( n < MAX_EM && sparkSpawn + e.count <= 16384 ) {

			emData.set( e.data, n * EM_FLOATS ); emU.set( [ sparkSpawn, e.count, e.type, 0 ], n * EM_FLOATS + 28 );
			sparkSpawn += e.count; n ++;

		}

		state.smokeList.length = state.sparkList.length = 0;
		if ( n ) g.queue.writeBuffer( B.emitters, 0, emData.buffer, 0, n * EM_FLOATS * 4 );

		simU.set( [ smokeSpawn, sparkSpawn, nSmoke, n - nSmoke, state.smokeHead, state.sparkHead, ( state.seed ++ ) * 2654435761 >>> 0, 0 ] );
		simF.set( [ state.wind.x, state.wind.y, state.wind.z, 0 ], 8 );
		simF.set( glow, 12 );
		simF.set( state.attract, 28 );
		state.push.fill( 0, state.pushCount * 8 );
		simF.set( state.push, 44 );
		state.pushCount = 0;
		g.write( B.sim, simF );
		g.write( B.args, argsInit );
		g.write( B.splits, zero4 );
		state.smokeHead = ( state.smokeHead + smokeSpawn ) % SMOKE_RING;
		state.sparkHead = ( state.sparkHead + sparkSpawn ) % SPARK_RING;
		state.simTime += engine.time.dt;

		const ff = engine.camera.position;
		drawData[ 48 ] = Math.max( 1, Math.abs( ff.z ) ); // focus on the fight line
		g.write( B.draw, drawData );

		g.compute( 'particles.sim', ( p ) => {

			const run = ( name, x ) => { p.setPipeline( P[ name ].pipe ); p.setBindGroup( 1, P[ name ].bg ); p.dispatchWorkgroups( x ); };
			if ( init ) run( 'initAmbient', Math.ceil( AMBIENT_CAP / 64 ) );
			if ( smokeSpawn ) run( 'spawnSmoke', Math.ceil( smokeSpawn / 64 ) );
			if ( sparkSpawn ) run( 'spawnSparks', Math.ceil( sparkSpawn / 64 ) );
			if ( state.simTime < state.smokeUntil ) { run( 'updateSmoke', SMOKE_CAP / 64 ); run( 'sortSmoke', 1 ); }
			if ( state.simTime < state.sparkUntil ) { run( 'updateSparks', SPARK_CAP / 64 ); run( 'split', 8 ); }
			run( 'updateAmbient', Math.ceil( AMBIENT_CAP / 64 ) );

		} );

	} );

	const smokeLive = () => engine.toggles.particles && smokePipe && state.simTime < state.smokeUntil;

	// half resolution smoke, after shadows, GI and linDepth exist
	engine.addPass( 'screen', 'particles.smoke', ( g ) => {

		if ( ! smokeLive() ) return;
		g.render( 'particles.smoke', { colorAttachments: [ { view: targetView, loadOp: 'clear', storeOp: 'store', clearValue: [ 0, 0, 0, 0 ] } ] }, ( p ) => {

			p.setPipeline( smokePipe ); p.setBindGroup( 1, smokeBG );
			p.setBindGroup( 2, engine.vsm.bindGroup ); p.setBindGroup( 3, engine.gi.bindGroup );
			p.setIndexBuffer( indexBuf, 'uint16' );
			p.drawIndexedIndirect( B.args, 0 );

		} );

	}, 90 );

	engine.addPass( 'backdrop', 'particles.composite', ( pass ) => {

		if ( ! smokeLive() ) return;
		pass.setPipeline( compPipe ); pass.setBindGroup( 1, compBG ); pass.draw( 3 );

	}, 20 );

	engine.addPass( 'transparent', 'particles.sparks', ( pass ) => {

		if ( ! engine.toggles.particles ) return;
		pass.setPipeline( ambientPipe ); pass.setBindGroup( 1, sparkBG ); pass.draw( 4, AMBIENT_CAP );
		if ( state.simTime < state.sparkUntil ) { pass.setPipeline( sparkPipe ); pass.drawIndirect( B.args, 20 ); }

	}, 10 );

	const ready = async () => {

		// The shadow map's single coarse tap is meant for things floating in the air; pages there are rarely fine anyway.
		const build = ( lighting, layouts ) => {

			const sun = lighting.includes( 'fn vsmPoint' ) ? 'vsmPoint(p, 1u)' : 'sunShadow(p, frame.sunDir.xyz, vec2f(0.0), distance(p, frame.camPos.xyz))';
			const code = smokeCode.replace( '//__LIGHTING__', () => `${ lighting }\nfn SUN_VIS(p : vec3f) -> f32 { return ${ sun }; }` );
			return gpu.renderPipeline( 'particles.smoke', code, [ smokeBGL, ...layouts ], { targets: [ { format: 'rgba16float', blend: 'premul' } ] } );

		};

		try {

			smokePipe = await build( `${ engine.vsm.wgsl( 2 ) }\n${ engine.gi.wgsl( 3 ) }`, [ engine.vsm.bgl, engine.gi.bgl ] );

		} catch ( e ) {

			// A shadow or GI chunk that cannot run in a vertex shader: keep smoke visible with unshadowed sun and sky ambient.
			console.warn( '[particles] smoke falls back to unshadowed lighting:', e.message );
			const empty = gpu.bgl( 'particles.empty', [] ), bg = gpu.bindGroup( 'particles.empty', empty, [] );
			smokePipe = await build( 'fn sunShadow(P : vec3f, N : vec3f, pix : vec2f, dist : f32) -> f32 { return 1.0; }\nfn giProbe(P : vec3f, N : vec3f) -> vec3f { return PI * frame.skyAmbient.rgb * 0.6; }', [ empty, empty ] );
			engine.vsm = { ...engine.vsm, bindGroup: bg };
			engine.gi = { ...engine.gi, bindGroup: bg };

		}

	};

	return {
		kinds: api.kinds,
		emit: api.emit,
		ready,
		bakeMs: flip.ms,
		textures: flip,
		buffers: B,
		reset() { state.needsReset = true; api.clear(); },
		update( dt ) { if ( engine.toggles.particles ) api.update( dt ); }
	};

}
