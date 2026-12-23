// Builds the smoke flipbooks on the GPU at load: 4 variants x 64 frames x 256 px, six-way lighting + opacity + heat.
import code from './bake.wgsl?raw';
import { STAGE } from '../../core/gpu.js';

export const VARIANTS = 4, FRAMES = 64, TILE = 256, ATLAS = TILE * 8, MIPS = 4;

export async function bakeFlipbooks( engine ) {

	const { gpu } = engine, { device } = gpu, t0 = performance.now();
	const tex3 = ( label, n, format ) => gpu.texture( 'particles.' + label, { size: [ n, n, n ], format, dim: '3d' } );
	const shape = tex3( 'shape', 128, 'rgba8unorm' ), curl = tex3( 'curl', 64, 'rgba8unorm' );
	const dens = tex3( 'dens', 96, 'rgba16float' ), la = tex3( 'la', 96, 'rgba8unorm' ), lb = tex3( 'lb', 96, 'rgba8unorm' );
	const light = gpu.buffer( 'particles.bakeLight', 96 * 96 * 96 * 6 * 4, 'storage' );
	const atlas = [ 'atlasA', 'atlasB' ].map( ( n ) => gpu.texture( 'particles.' + n, { size: [ ATLAS, ATLAS, VARIANTS ], format: 'rgba8unorm', mips: MIPS } ) );

	const module = gpu.module( 'particles.bake', code );
	// one bind group layout per entry point, built from exactly the bindings it touches
	const make = async ( entry, list, { job = false, constants } = {} ) => {

		const bgl = device.createBindGroupLayout( { entries: list.map( ( [ binding, type ] ) => {

			const o = { binding, visibility: STAGE.COMPUTE };
			if ( type === 'tex3d' ) o.texture = { viewDimension: '3d' };
			else if ( type === 'texArray' ) o.texture = { viewDimension: '2d-array' };
			else if ( type === 'rw' ) o.buffer = { type: 'storage' };
			else if ( type === 'read' ) o.buffer = { type: 'read-only-storage' };
			else {

				const [ dim, format ] = type.split( ':' );
				o.storageTexture = { access: 'write-only', format, viewDimension: dim };

			}

			return o;

		} ) } );
		const jobBGL = gpu.bgl( 'particles.job', [ 'dynuniform' ] );
		const empty = gpu.bgl( 'particles.none', [] );
		const pipe = await gpu.computePipeline( 'particles.bake.' + entry, module, job ? [ bgl, jobBGL ] : [ bgl, empty ], { entry, constants } );
		const bind = ( res ) => device.createBindGroup( { layout: bgl, entries: list.map( ( [ binding ], i ) => ( { binding, resource: res[ i ] } ) ) } );
		return { pipe, bind, jobBGL, empty };

	};

	const [ nShape, nCurl, density, sx, sy, sz, pack, march, mip ] = await Promise.all( [
		make( 'noiseShape', [ [ 0, '3d:rgba8unorm' ] ] ),
		make( 'noiseCurl', [ [ 0, '3d:rgba8unorm' ] ] ),
		make( 'density', [ [ 1, 'tex3d' ], [ 2, 'tex3d' ], [ 3, '3d:rgba16float' ] ], { job: true } ),
		...[ 0, 1, 2 ].map( ( a ) => make( 'sweep', [ [ 4, 'tex3d' ], [ 5, 'rw' ] ], { job: true, constants: { AXIS: a } } ) ),
		make( 'pack', [ [ 6, 'read' ], [ 7, '3d:rgba8unorm' ], [ 8, '3d:rgba8unorm' ] ] ),
		make( 'march', [ [ 4, 'tex3d' ], [ 9, 'tex3d' ], [ 10, 'tex3d' ], [ 11, '2d-array:rgba8unorm' ], [ 12, '2d-array:rgba8unorm' ] ], { job: true } ),
		make( 'mip', [ [ 13, 'texArray' ], [ 14, '2d-array:rgba8unorm' ] ] )
	] );

	const jobs = new Uint32Array( VARIANTS * FRAMES * 64 );
	for ( let v = 0; v < VARIANTS; v ++ ) for ( let f = 0; f < FRAMES; f ++ ) jobs.set( [ v, f ], ( v * FRAMES + f ) * 64 );
	const jobBuf = gpu.buffer( 'particles.jobs', jobs, 'uniform' );
	const jobBG = device.createBindGroup( { layout: density.jobBGL, entries: [ { binding: 0, resource: { buffer: jobBuf, size: 16 } } ] } );
	const noJob = device.createBindGroup( { layout: density.empty, entries: [] } );
	const view = ( t ) => t.createView();
	const bg = {
		shape: nShape.bind( [ view( shape ) ] ), curl: nCurl.bind( [ view( curl ) ] ),
		density: density.bind( [ view( shape ), view( curl ), view( dens ) ] ),
		sweep: [ sx, sy, sz ].map( ( s ) => s.bind( [ view( dens ), { buffer: light } ] ) ),
		pack: pack.bind( [ { buffer: light }, view( la ), view( lb ) ] ),
		march: march.bind( [ view( dens ), view( la ), view( lb ), ...atlas.map( ( t ) => t.createView( { dimension: '2d-array', baseMipLevel: 0, mipLevelCount: 1 } ) ) ] )
	};

	const run = ( p, m, group, x, y = x, z = x, offset = null ) => {

		p.setPipeline( m.pipe ); p.setBindGroup( 1, group );
		if ( offset === null ) p.setBindGroup( 2, noJob ); else p.setBindGroup( 2, jobBG, [ offset ] );
		p.dispatchWorkgroups( x, y, z );

	};

	engine._uploadFrame();
	gpu.compute( 'particles.noise', ( p ) => { run( p, nShape, bg.shape, 32 ); run( p, nCurl, bg.curl, 16 ); } );
	gpu.flush();
	for ( let v = 0; v < VARIANTS; v ++ ) {

		gpu.compute( 'particles.flip', ( p ) => {

			for ( let f = 0; f < FRAMES; f ++ ) {

				const o = ( v * FRAMES + f ) * 256;
				run( p, density, bg.density, 24, 24, 24, o );
				[ sx, sy, sz ].forEach( ( s, a ) => run( p, s, bg.sweep[ a ], 12, 12, 1, o ) );
				run( p, pack, bg.pack, 24 );
				run( p, march, bg.march, TILE / 8, TILE / 8, 1, o );

			}

		} );
		gpu.flush();

	}

	gpu.compute( 'particles.mips', ( p ) => {

		for ( const t of atlas ) for ( let m = 1; m < MIPS; m ++ ) {

			const v = ( level ) => t.createView( { dimension: '2d-array', baseMipLevel: level, mipLevelCount: 1 } );
			const n = Math.ceil( ( ATLAS >> m ) / 8 );
			run( p, mip, mip.bind( [ v( m - 1 ), v( m ) ] ), n, n, VARIANTS );

		}

	} );
	gpu.flush();
	await device.queue.onSubmittedWorkDone();
	for ( const t of [ dens, la, lb ] ) t.destroy();
	light.destroy();
	return { atlasA: atlas[ 0 ], atlasB: atlas[ 1 ], ms: performance.now() - t0 };

}
