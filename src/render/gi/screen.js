// Half-resolution screen layer: geometry downsample, horizon-bitmask gather, temporal accumulation, a-trous filter.
import geomCode from './wgsl/geom.wgsl?raw';
import gatherCode from './wgsl/gather.wgsl?raw';
import temporalCode from './wgsl/temporal.wgsl?raw';
import atrousCode from './wgsl/atrous.wgsl?raw';

export async function createScreen( engine, params, probes ) {

	const { gpu } = engine;
	const bglGeom = gpu.bgl( 'gi.geom', [ 'ftex', 'tex', 'depth', 'store:rgba32float' ] );
	const bglGather = gpu.bgl( 'gi.gather', [ 'uniform', 'read', 'tex', 'tex', 'ftex', 'tex', 'store:rgba16float' ] );
	const bglTemp = gpu.bgl( 'gi.temporal', [ 'uniform', 'tex', 'ftex', 'ftex', 'tex', 'ftex', 'tex', 'store:rgba16float', 'store:r32float' ] );
	const bglFilter = gpu.bgl( 'gi.filter', [ 'tex', 'ftex', 'ftex', 'store:rgba16float' ] );

	const gatherModule = gpu.module( 'gi.gather', gatherCode ), atrousModule = gpu.module( 'gi.atrous', atrousCode );
	const gather = ( SS, SLICES, STEPS ) => gpu.computePipeline( 'gi.gather', gatherModule, [ bglGather ], { constants: { SS, SLICES, STEPS } } );
	const [ pGeom, pHigh, pLow, pProbeOnly, pTemp, ...pFilter ] = await Promise.all( [
		gpu.computePipeline( 'gi.geom', geomCode, [ bglGeom ] ),
		gather( 1, 2, 6 ), gather( 1, 2, 4 ), gather( 0, 1, 1 ),
		gpu.computePipeline( 'gi.temporal', temporalCode, [ bglTemp ] ),
		...[ 1, 2, 4 ].map( ( STEP ) => gpu.computePipeline( 'gi.atrous', atrousModule, [ bglFilter ], { constants: { STEP } } ) )
	] );

	const S = { w: 1, h: 1, frame: 0, geom: null, len: null, hist: null, raw: null, acc: null, tmp: null, out: null };
	const cache = new Map();
	const bind = ( key, layout, make ) => cache.get( key ) ?? cache.set( key, gpu.bindGroup( key, layout, make() ) ).get( key );

	function release() {

		if ( ! S.held ) return;
		S.lit.destroy(); S.held = false;
		for ( const k of [ ...cache.keys() ] ) if ( k.startsWith( 'gather' ) && k.endsWith( '1' ) ) cache.delete( k );

	}

	function resize( width, height ) {

		for ( const t of [ ...( S.geom ?? [] ), ...( S.len ?? [] ), ...( S.hist ?? [] ), S.raw, S.acc, S.tmp, S.out ] ) t?.destroy();
		cache.clear();
		release();
		S.w = Math.ceil( width / 2 ); S.h = Math.ceil( height / 2 );
		const tex = ( label, format = 'rgba16float' ) => gpu.texture( 'gi.' + label, { size: [ S.w, S.h ], format } );
		S.geom = [ tex( 'geom0', 'rgba32float' ), tex( 'geom1', 'rgba32float' ) ];
		S.len = [ tex( 'len0', 'r32float' ), tex( 'len1', 'r32float' ) ];
		S.hist = [ tex( 'hist0' ), tex( 'hist1' ) ];
		S.raw = tex( 'raw' ); S.acc = tex( 'acc' ); S.tmp = tex( 'tmp' ); S.out = tex( 'out' );

	}

	const groups = ( p ) => p.dispatchWorkgroups( Math.ceil( S.w / 8 ), Math.ceil( S.h / 8 ) );

	S.resize = resize;
	/** Index of the geometry texture the latest run() wrote. */
	S.current = () => S.frame & 1;
	S.run = ( ssgi ) => {

		S.frame ++;
		const c = S.frame & 1, o = 1 - c, f = probes.front, d = probes.depthFront, t = engine.tex;
		gpu.compute( 'gi.geom', ( p ) => {

			p.setPipeline( pGeom ); p.setBindGroup( 1, bind( 'geom' + c, bglGeom, () => [ t.linDepth, t.gNormal, t.depth, S.geom[ c ] ] ) ); groups( p );

		} );
		const target = ssgi ? S.raw : S.out;
		// a debug view replaces the image SSGI bounces from, so keep the last lit one (first debug frame still has it)
		const debug = engine.debugView !== 0;
		if ( debug && ! S.held ) { S.lit = gpu.texture( 'gi.lit', { size: [ engine.width, engine.height ], format: 'rgba16float', usage: 'sampled' } ); gpu.enc.copyTextureToTexture( { texture: t.prevColor }, { texture: S.lit }, [ engine.width, engine.height ] ); S.held = true; }
		if ( ! debug && S.held ) release();
		const source = debug ? S.lit : t.prevColor;
		gpu.compute( 'gi.gather', ( p ) => {

			p.setPipeline( ! ssgi ? pProbeOnly : engine.quality.tier >= 2 ? pHigh : pLow );
			p.setBindGroup( 1, bind( `gather${ c }${ f }${ d }${ ssgi ? 1 : 0 }${ debug ? 1 : 0 }`, bglGather, () => [ params, probes.probeData, probes.irr[ f ], probes.dep[ d ], S.geom[ c ], source, target ] ) );
			groups( p );

		} );
		if ( ! ssgi ) return;
		gpu.compute( 'gi.temporal', ( p ) => {

			p.setPipeline( pTemp );
			p.setBindGroup( 1, bind( 'temp' + c, bglTemp, () => [ params, S.raw, S.geom[ c ], S.geom[ o ], S.hist[ o ], S.len[ o ], t.gMotion, S.acc, S.len[ c ] ] ) );
			groups( p );

		} );
		gpu.compute( 'gi.filter', ( p ) => {

			// the first filtered level is what next frame accumulates onto
			const chain = [ [ S.acc, S.hist[ c ] ], [ S.hist[ c ], S.tmp ], [ S.tmp, S.out ] ];
			chain.forEach( ( [ src, dst ], i ) => {

				p.setPipeline( pFilter[ i ] );
				p.setBindGroup( 1, bind( `filter${ i }${ c }`, bglFilter, () => [ src, S.geom[ c ], S.len[ c ], dst ] ) );
				groups( p );

			} );

		} );

	};

	return S;

}
