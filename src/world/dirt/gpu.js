// All GPU resources and passes of the dirt module. JS only says what happens (stamps, emitters, forces); every grain lives on the GPU.
import * as THREE from 'three/webgpu';
import { registerChunk } from '../../core/chunks.js';
import { STAGE } from '../../core/gpu.js';
import { SOIL } from '../../core/palette.js';
import { buildShapes } from './shapes.js';
import sharedCode from './wgsl/shared.wgsl?raw';
import depositCode from './wgsl/deposit.wgsl?raw';
import particleCode from './wgsl/particle.wgsl?raw';
import scanCode from './wgsl/scan.wgsl?raw';
import groundCode from './wgsl/ground.wgsl?raw';
import gritCode from './wgsl/grit.wgsl?raw';
import spawnCode from './wgsl/spawn.wgsl?raw';
import clodCode from './wgsl/clod.wgsl?raw';
import clodFinishCode from './wgsl/clodfinish.wgsl?raw';
import clodListCode from './wgsl/clodlist.wgsl?raw';
import rockCode from './wgsl/rock.wgsl?raw';
import seedCode from './wgsl/seed.wgsl?raw';
import drawCode from './wgsl/draw.wgsl?raw';

export const RES = 1024, CELL = 48 / RES;
export const GRIT = 131072, GRIT_RING = 98304, CLODS = 12288, CLOD_RING = 9216, ROCKS = 384, ROCK_RING = 320;
export const MAX_STAMPS = 32, MAX_EMIT = 64, MAX_FORCES = 16;
const BODY_BYTES = 112, CLOD_CASTERS = 4096, CELLS = 32768;
export const STRIP = { w: 300, h: 48, col: 213, row: 464 };

registerChunk( 'dirt.shared', sharedCode );
registerChunk( 'dirt.deposit', depositCode );
registerChunk( 'dirt.particle', particleCode );
registerChunk( 'dirt.colors', [ [ 'SOIL_DRY', SOIL.dry ], [ 'SOIL_DRY_LIGHT', SOIL.dryLight ], [ 'SOIL_DAMP', SOIL.damp ], [ 'SOIL_ROCK', SOIL.rock ], [ 'SOIL_ROCK_DARK', SOIL.rockDark ] ]
	.map( ( [ n, c ] ) => `const ${ n } = vec3f(${ c.join( ', ' ) });` ).join( '\n' ) );

export async function createDirtGPU( engine ) {

	const { gpu } = engine, shapes = buildShapes();
	const buf = ( name, size, kinds = 'storage' ) => gpu.buffer( 'dirt.' + name, size, kinds );

	const B = {
		state: buf( 'state', RES * RES * 16 ), tileUntil: buf( 'tileUntil', 4096 * 4 ), list: buf( 'list', 4096 * 4 ), budget: buf( 'budget', MAX_STAMPS * 12 ),
		dep: buf( 'dep', RES * RES * 4 ), scratch: buf( 'scratch', RES * RES * 4 ), tileArgs: buf( 'tileArgs', 16, 'storage+indirect' ),
		sim: buf( 'sim', 48, 'uniform' ), stamps: buf( 'stamps', MAX_STAMPS * 64, 'uniform' ), forces: buf( 'forces', MAX_FORCES * 48, 'uniform' ),
		emit: [ 0, 1, 2 ].map( ( k ) => buf( 'emit' + k, MAX_EMIT * 80, 'uniform' ) ),
		grit: buf( 'grit', GRIT * 64 ), gritVis: buf( 'gritVis', GRIT * 3 * 4 ),
		clod: buf( 'clod', CLODS * BODY_BYTES ), pred: buf( 'pred', CLODS * 16 ), out: buf( 'out', CLODS * 16 ), cellCount: buf( 'cellCount', CELLS * 4 ), cellItems: buf( 'cellItems', CELLS * 8 * 4 ),
		wake: buf( 'wake', CLODS * 4 ), clodVis: buf( 'clodVis', CLODS * 3 * 4 ), clodInst: buf( 'clodInst', CLOD_CASTERS * 48 ),
		rock: buf( 'rock', ROCKS * BODY_BYTES ), rockVis: buf( 'rockVis', ROCKS * 4 * 4 ), rockInst: buf( 'rockInst', ROCKS * 48 ),
		drawArgs: buf( 'drawArgs', 52 * 4, 'storage+indirect' ), shapes: gpu.buffer( 'dirt.shapes', shapes.support, 'uniform' )
	};

	const tex = gpu.texture( 'dirt.height', { size: [ RES, RES ], format: 'rgba16float', usage: 'storage' } );

	// ---- layouts
	const layout = ( name, list ) => gpu.bgl( 'dirt.' + name, list );
	const L = {
		scan: layout( 'scan', [ 'uniform', 'uniform', 'rw', 'rw', 'rw' ] ),
		ground: layout( 'ground', [ 'uniform', 'uniform', 'rw', 'rw', 'rw', 'rw', 'rw', 'rw' ] ),
		tex: layout( 'tex', [ 'store:rgba16float' ] ),
		grit: layout( 'grit', [ 'uniform', 'rw', 'rw', 'rw', 'rw', 'rw' ] ),
		spawn: layout( 'spawn', [ 'uniform', 'uniform', 'rw', 'rw', 'rw' ] ),
		force: layout( 'force', [ 'uniform' ] ),
		clod: layout( 'clod', [ 'uniform', 'rw', 'rw', 'rw', 'rw', 'rw', 'rw' ] ),
		finish: layout( 'finish', [ 'uniform', 'rw', 'rw', 'rw', 'rw', 'rw' ] ),
		clodList: layout( 'clodList', [ 'rw', 'rw', 'rw', 'rw' ] ),
		rock: layout( 'rock', [ 'uniform', 'rw', 'rw', 'rw', 'rw', 'rw', 'rw', 'uniform' ] ),
		seed: layout( 'seed', [ 'rw' ] )
	};
	const bg = ( l, res ) => gpu.bindGroup( 'dirt', L[ l ], res );
	const G = {
		scan: bg( 'scan', [ B.sim, B.stamps, B.tileUntil, B.list, B.tileArgs ] ),
		ground: bg( 'ground', [ B.sim, B.stamps, B.state, B.tileUntil, B.list, B.budget, B.dep, B.scratch ] ),
		tex: bg( 'tex', [ tex ] ),
		grit: bg( 'grit', [ B.sim, B.grit, B.gritVis, B.drawArgs, B.dep, B.tileUntil ] ),
		spawn: [ B.clod, B.clod, B.rock ].map( ( body, k ) => bg( 'spawn', [ B.sim, B.emit[ k ], B.budget, B.grit, body ] ) ),
		force: bg( 'force', [ B.forces ] ),
		clod: bg( 'clod', [ B.sim, B.clod, B.pred, B.out, B.cellCount, B.cellItems, B.wake ] ),
		finish: bg( 'finish', [ B.sim, B.clod, B.out, B.grit, B.dep, B.tileUntil ] ),
		clodList: bg( 'clodList', [ B.clod, B.clodVis, B.drawArgs, B.clodInst ] ),
		rock: bg( 'rock', [ B.sim, B.rock, B.rockVis, B.drawArgs, B.dep, B.tileUntil, B.rockInst, B.shapes ] ),
		seedClod: bg( 'seed', [ B.clod ] ), seedRock: bg( 'seed', [ B.rock ] )
	};

	// ---- compute pipelines
	const P = {};
	const cp = async ( name, code, layouts, entry = 'main', constants ) => { P[ name ] = await gpu.computePipeline( 'dirt.' + name, code, layouts.map( ( l ) => L[ l ] ), { entry, constants } ); };
	const mod = ( name, code ) => gpu.module( 'dirt.' + name, code );
	const ground = mod( 'ground', groundCode ), spawn = mod( 'spawn', spawnCode ), clod = mod( 'clod', clodCode ), finish = mod( 'clodfinish', clodFinishCode ), seed = mod( 'seed', seedCode );
	await Promise.all( [
		cp( 'scan', scanCode, [ 'scan' ] ),
		...[ 'carve', 'rim', 'age', 'slide', 'settle', 'emit', 'init', 'strip' ].map( ( e ) => cp( e, ground, [ 'ground', 'tex' ], e ) ),
		cp( 'grit', gritCode, [ 'grit', 'force' ] ),
		...[ 'spawnGrit', 'spawnClod', 'spawnRock' ].map( ( e ) => cp( e, spawn, [ 'spawn', 'force' ], e ) ),
		cp( 'predict', clod, [ 'clod', 'force' ], 'predict' ), cp( 'predict2', clod, [ 'clod', 'force' ], 'predict', { SECOND: 1 } ),
		...[ 'clear', 'grid', 'solve' ].map( ( e ) => cp( e, clod, [ 'clod', 'force' ], e ) ),
		cp( 'snapshot', finish, [ 'finish', 'force' ], 'snapshot' ), cp( 'finish', finish, [ 'finish', 'force' ], 'finish' ),
		cp( 'clodList', clodListCode, [ 'clodList' ] ),
		cp( 'rock', rockCode, [ 'rock', 'force' ] ),
		cp( 'seedClods', seed, [ 'seed' ], 'clods' ), cp( 'seedRocks', seed, [ 'seed' ], 'rocks' )
	] );

	// ---- draws
	const dbgl = gpu.bgl( 'dirt.draw', [ 'read', 'read', 'read' ], STAGE.VERTEX );
	const draw = mod( 'draw', drawCode );
	const targets = [ 'rgba8unorm', 'rgba16float', 'rgba16float', 'rgba16float' ].map( ( format ) => ( { format } ) );
	const classes = await Promise.all( [
		{ name: 'grit', vs: 'vsGrit', fs: 'fsSoil', mesh: shapes.grit, vis: B.gritVis, body: B.grit, args: 0 },
		{ name: 'clod', vs: 'vsClod', fs: 'fsSoil', mesh: shapes.clod, vis: B.clodVis, body: B.clod, args: 15 },
		{ name: 'rock', vs: 'vsRock', fs: 'fsRock', mesh: shapes.rock, vis: B.rockVis, body: B.rock, args: 30 }
	].map( async ( c ) => ( {
		pipe: await gpu.renderPipeline( 'dirt.draw.' + c.name, draw, [ dbgl ], { vs: c.vs, fs: c.fs, targets, cull: 'back', depth: { write: true, compare: 'less' } } ),
		index: gpu.buffer( 'dirt.idx.' + c.name, c.mesh.indices, 'index' ),
		bg: gpu.bindGroup( 'dirt.draw.' + c.name, dbgl, [ gpu.buffer( 'dirt.mesh.' + c.name, c.mesh.verts, 'storage' ), c.vis, c.body ] ),
		draws: c.mesh.draws, args: c.args
	} ) ) );

	const argTemplate = new Uint32Array( 52 );
	for ( const c of classes ) c.draws.forEach( ( d, v ) => argTemplate.set( [ d.count, 0, d.first, 0, 0 ], c.args + v * 5 ) );

	// ---- shadow casters
	const center = new THREE.Vector3( 0, 0.5, 0 );
	const castMesh = ( name, m ) => ( { positions: gpu.buffer( `dirt.cast.${ name }.p`, m.positions, 'storage+vertex' ), indices: gpu.buffer( `dirt.cast.${ name }.i`, m.indices, 'storage+index' ), indexCount: m.indices.length, instanceRadius: m.radius, center, radius: 18, dynamic: true } );
	const rockCasters = shapes.rockCasters.map( ( m, k ) => {

		const instances = buf( 'cast.rockInst' + k, 96 * 48, 'storage+vertex' );
		return engine.casters.add( { name: 'dirt.rock' + k, ...castMesh( 'rock' + k, m ), instances, instanceCount: 96, visible: true } );

	} );
	const state = { clodCasters: 3072 };
	const clodCaster = engine.casters.add( { name: 'dirt.clod', ...castMesh( 'clod', shapes.clodCaster ), instances: B.clodInst, instanceCount: () => Math.min( CLOD_CASTERS, state.clodCasters ), visible: true } );

	// ---- readbacks: a copy recorded in one frame is mapped at the start of the next, after it was submitted
	const reader = ( name, size ) => {

		const slots = [ 0, 1, 2 ].map( () => ( { b: gpu.buffer( `dirt.read.${ name }`, size, 'read' ), state: 0 } ) );
		return {
			copy( enc, src, offset = 0 ) { const s = slots.find( ( x ) => x.state === 0 ); if ( s ) { enc.copyBufferToBuffer( src, offset, s.b, 0, size ); s.state = 1; s.stale = false; } },
			/** Copies still on their way show the world before a reset: throw them away. */
			drop() { for ( const s of slots ) s.stale = true; },
			poll( fn ) {

				for ( const s of slots ) if ( s.state === 1 ) {

					s.state = 2;
					s.b.mapAsync( GPUMapMode.READ ).then( () => { if ( ! s.stale ) fn( s.b.getMappedRange() ); s.b.unmap(); s.state = 0; } ).catch( () => { s.state = 0; } );

				}

			}
		};

	};

	const stripRead = reader( 'strip', STRIP.w * STRIP.h * 4 ), argRead = reader( 'args', 52 * 4 );
	const budgetZero = new Uint32Array( MAX_STAMPS * 3 ), tileZero = new Uint32Array( [ 0, 1, 1, 0 ] );

	const dispatch = ( pass, name, groups, x, y = 1 ) => {

		pass.setPipeline( P[ name ] );
		groups.forEach( ( g, i ) => pass.setBindGroup( i + 1, g ) );
		pass.dispatchWorkgroups( x, y );

	};

	const indirect = ( pass, name ) => {

		pass.setPipeline( P[ name ] );
		pass.setBindGroup( 1, G.ground ); pass.setBindGroup( 2, G.tex );
		pass.dispatchWorkgroupsIndirect( B.tileArgs, 0 );

	};

	return {
		B, casters: [ ...rockCasters, clodCaster ], stripRead, argRead, state,

		/** Clean ground, no grains, seeded pebbles and rocks. */
		reset() {

			const enc = gpu.enc;
			for ( const b of [ B.grit, B.clod, B.rock, B.dep, B.tileUntil, B.wake, B.scratch ] ) enc.clearBuffer( b );
			gpu.compute( 'dirt.reset', ( p ) => {

				dispatch( p, 'init', [ G.ground, G.tex ], RES / 16, RES / 16 );
				dispatch( p, 'seedClods', [ G.seedClod ], 48 );
				dispatch( p, 'seedRocks', [ G.seedRock ], 4 );

			} );
			enc.copyTextureToTexture( { texture: tex }, { texture: engine.tex.height }, [ RES, RES ] );

		},

		/** Ground pass. job = { stamps, rect: [x, y, w, h] | null, strip: bool } */
		ground( job ) {

			gpu.write( B.tileArgs, tileZero );
			if ( job.stamps ) gpu.write( B.budget, budgetZero );
			gpu.compute( 'dirt.ground', ( p ) => {

				dispatch( p, 'scan', [ G.scan ], 64 );
				if ( job.stamps ) { indirect( p, 'carve' ); indirect( p, 'rim' ); }
				indirect( p, 'age' );
				if ( job.slide ) for ( let i = 0; i < 4; i ++ ) { indirect( p, 'slide' ); indirect( p, 'settle' ); }
				indirect( p, 'emit' );
				if ( job.strip ) dispatch( p, 'strip', [ G.ground, G.tex ], Math.ceil( STRIP.w / 16 ), Math.ceil( STRIP.h / 16 ) );

			} );
			const [ x, y, w, h ] = job.rect;
			gpu.enc.copyTextureToTexture( { texture: tex, origin: [ x, y ] }, { texture: engine.tex.height, origin: [ x, y ] }, [ w, h ] );
			if ( job.strip ) stripRead.copy( gpu.enc, B.scratch );

		},

		/** Spawns and simulates every grain, rebuilds the visible lists and caster matrices. */
		grains( totals, readArgs ) {

			const enc = gpu.enc;
			gpu.write( B.drawArgs, argTemplate );
			enc.clearBuffer( B.clodInst );
			// one pass for all grain work: on Apple GPUs every extra pass costs more than its dispatches
			gpu.compute( 'dirt.grains', ( p ) => {

				if ( totals[ 0 ] ) dispatch( p, 'spawnGrit', [ G.spawn[ 0 ], G.force ], Math.ceil( totals[ 0 ] / 64 ) );
				if ( totals[ 1 ] ) dispatch( p, 'spawnClod', [ G.spawn[ 1 ], G.force ], Math.ceil( totals[ 1 ] / 64 ) );
				if ( totals[ 2 ] ) dispatch( p, 'spawnRock', [ G.spawn[ 2 ], G.force ], Math.ceil( totals[ 2 ] / 16 ) );
				const n = CLODS / 64;
				dispatch( p, 'snapshot', [ G.finish, G.force ], n );
				for ( const predict of [ 'predict', 'predict2' ] ) {

					dispatch( p, 'clear', [ G.clod, G.force ], CELLS / 64 );
					dispatch( p, predict, [ G.clod, G.force ], n );
					dispatch( p, 'grid', [ G.clod, G.force ], n );
					dispatch( p, 'solve', [ G.clod, G.force ], n );
					dispatch( p, 'finish', [ G.finish, G.force ], n );

				}

				dispatch( p, 'clodList', [ G.clodList ], n );
				dispatch( p, 'grit', [ G.grit, G.force ], GRIT / 64 );
				dispatch( p, 'rock', [ G.rock, G.force ], ROCKS / 16 );

			} );
			rockCasters.forEach( ( c, k ) => enc.copyBufferToBuffer( B.rockInst, k * 96 * 48, c.instances, 0, 96 * 48 ) );
			if ( readArgs ) argRead.copy( enc, B.drawArgs );

		},

		draw( pass ) {

			for ( const c of classes ) {

				pass.setPipeline( c.pipe );
				pass.setBindGroup( 1, c.bg );
				pass.setIndexBuffer( c.index, 'uint32' );
				for ( let v = 0; v < c.draws.length; v ++ ) pass.drawIndexedIndirect( B.drawArgs, ( c.args + v * 5 ) * 4 );

			}

		}
	};

}
