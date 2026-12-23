// Everything between the lit HDR image and the display:
// TAA -> prevColor -> motion blur -> bloom and glare -> one composite pass (lens, grade, tone map, screen language) -> canvas.
import { registerChunk } from '../../core/chunks.js';
import { STAGE } from '../../core/gpu.js';
import { createFx } from './fx.js';
import { installReactions } from './reactions.js';
import tonemapCode from './tonemap.wgsl?raw';
import taaCode from './taa.wgsl?raw';
import mbCode from './motionblur.wgsl?raw';
import bloomCode from './bloom.wgsl?raw';
import compositeCode from './composite.wgsl?raw';

registerChunk( 'post.tonemap', tonemapCode );

const HDR_FORMAT = 'rgba16float';
const TILE = 32;
const SDR_WHITE_NITS = 203;          // BT.2408 reference: what canvas value 1.0 stands for when converting from nits
const BLOOM_STRENGTH = 0.055;
const SHARPEN = 0.16;
// scene sources for the passes after TAA
const HIST_A = 0, HIST_B = 1, RAW = 2, BLURRED = 3;

export async function createPost( engine, ctx ) {

	const { gpu } = engine, { device } = gpu;

	const post = {
		fxIntensity: 1,          // photosensitivity multiplier for flashes, impact frames and lens pulses
		testPattern: 0,          // 1 = HDR ramp, patches in nits and tone mapped energy ramps
		bloomStrength: BLOOM_STRENGTH
	};
	const hdr = post.hdr = {
		get enabled() { return gpu.hdr.enabled; }, set enabled( on ) { gpu.setHDR( on ); },
		displayCapable: gpu.hdr.displayCapable,
		peakNits: 1000, paperWhiteNits: 200, exposure: 1, saturation: 1
	};
	gpu.hdrQuery.addEventListener?.( 'change', ( e ) => { hdr.displayCapable = gpu.hdr.displayCapable = e.matches; } );
	post.setHDR = ( on ) => gpu.setHDR( on );

	const { fx, update: updateFx, write: writeFx } = createFx( engine, post );
	post.fx = fx;
	installReactions( engine, ctx, fx );
	post.update = updateFx;

	// ---- pipelines (all of them up front, including both canvas formats)
	const C = STAGE.COMPUTE, F = STAGE.FRAGMENT;
	const bglTaa = gpu.bgl( 'post.taa', [ 'uniform', 'tex', 'tex', 'ftex', 'tex', 'tex', 'tex', 'store:rgba16float' ], C );
	const bglBloom = gpu.bgl( 'post.bloom', [ 'uniform', 'tex', 'tex', 'store:rgba16float' ], C );
	const bglOut = gpu.bgl( 'post.composite', [ 'uniform', 'tex', 'tex', 'tex', 'tex', 'tex', 'ftex', 'tex' ], F );

	// the motion blur stages use different subsets of one set of declarations, so each gets its own layout
	const mbLayout = ( label, entries ) => device.createBindGroupLayout( { label, entries: entries.map( ( [ binding, kind ] ) => ( {
		binding, visibility: C,
		...( kind === 'store' ? { storageTexture: { access: 'write-only', format: HDR_FORMAT } } : { texture: { sampleType: kind } } )
	} ) ) } );
	const bglMbTile = mbLayout( 'post.mb.tile', [ [ 0, 'float' ], [ 4, 'store' ] ] );
	const bglMbNeighbour = mbLayout( 'post.mb.neighbour', [ [ 1, 'float' ], [ 4, 'store' ] ] );
	const bglMbGather = mbLayout( 'post.mb.gather', [ [ 0, 'float' ], [ 1, 'float' ], [ 2, 'unfilterable-float' ], [ 3, 'float' ], [ 4, 'store' ] ] );

	const mbModule = gpu.module( 'post.motionblur', mbCode ), bloomModule = gpu.module( 'post.bloom', bloomCode ), outModule = gpu.module( 'post.composite', compositeCode );
	const bloomPipe = ( entry ) => gpu.computePipeline( 'post.bloom.' + entry, bloomModule, [ bglBloom ], { entry } );
	const outPipe = ( format, isHdr ) => gpu.renderPipeline( 'post.composite', outModule, [ bglOut ], { targets: [ { format } ], constants: { HDR: isHdr ? 1 : 0 } } );
	const preferred = navigator.gpu.getPreferredCanvasFormat();
	const [ pTaa, pTile, pNeighbour, pGather, pDownFirst, pDown, pUp, pExtract, pStreak1, pStreak2, pGlare, pSdr, pHdr ] = await Promise.all( [
		gpu.computePipeline( 'post.taa', taaCode, [ bglTaa ] ),
		gpu.computePipeline( 'post.mb.tile', mbModule, [ bglMbTile ], { entry: 'tile' } ),
		gpu.computePipeline( 'post.mb.neighbour', mbModule, [ bglMbNeighbour ], { entry: 'neighbour' } ),
		gpu.computePipeline( 'post.mb.gather', mbModule, [ bglMbGather ], { entry: 'gather' } ),
		bloomPipe( 'downFirst' ), bloomPipe( 'down' ), bloomPipe( 'up' ), bloomPipe( 'extract' ), bloomPipe( 'streak1' ), bloomPipe( 'streak2' ), bloomPipe( 'glare' ),
		outPipe( preferred, false ), outPipe( HDR_FORMAT, true )
	] );

	const uTaa = gpu.buffer( 'post.taa', 16, 'uniform' ), uBloom = gpu.buffer( 'post.bloom', 16, 'uniform' ), uOut = gpu.buffer( 'post.composite', 128, 'uniform' );
	const fTaa = new Float32Array( 4 ), fBloom = new Float32Array( 4 ), fOut = new Float32Array( 32 );

	// ---- targets
	let R = null;
	const dummy = gpu.texture( 'post.dummy', { size: [ 1, 1 ], format: HDR_FORMAT, usage: 'sampled+storage' } );

	function build( w, h ) {

		R?.textures.forEach( ( t ) => t.destroy() );
		const textures = [];
		const make = ( label, size, mips = 1 ) => { const t = gpu.texture( label, { size, format: HDR_FORMAT, mips } ); textures.push( t ); return t; };
		const hist = [ make( 'post.historyA', [ w, h ] ), make( 'post.historyB', [ w, h ] ) ];
		const blurred = make( 'post.motionBlur', [ w, h ] );
		const tiles = [ Math.ceil( w / TILE ), Math.ceil( h / TILE ) ];
		const tileA = make( 'post.tileA', tiles ), tileB = make( 'post.tileB', tiles );
		const hw = w >> 1, hh = h >> 1;
		const levels = Math.max( 2, Math.min( 7, Math.floor( Math.log2( Math.min( hw, hh ) ) ) - 1 ) );
		const down = make( 'post.bloomDown', [ hw, hh ], levels ), up = make( 'post.bloomUp', [ hw, hh ], levels - 1 );
		const mip = ( t, i ) => t.createView( { baseMipLevel: i, mipLevelCount: 1 } );
		const quarter = [ Math.max( 1, w >> 2 ), Math.max( 1, h >> 2 ) ];
		const ext = make( 'post.glareExtract', quarter ), s1 = make( 'post.streak1', quarter ), s2 = make( 'post.streak2', quarter ), glare = make( 'post.glare', quarter );

		const t = engine.tex, src = [ hist[ 0 ], hist[ 1 ], t.hdr, blurred ];
		const bloomBG = ( a, b, dst ) => gpu.bindGroup( 'post.bloom', bglBloom, [ uBloom, a, b, dst ] );
		const mbBG = ( layout, entries ) => device.createBindGroup( { label: 'post.mb', layout, entries: entries.map( ( [ binding, tex ] ) => ( { binding, resource: tex.createView() } ) ) } );
		const size = ( i ) => [ Math.max( 1, hw >> i ), Math.max( 1, hh >> i ) ];

		const downs = [], ups = [];
		for ( let i = 1; i < levels; i ++ ) downs.push( { bg: bloomBG( mip( down, i - 1 ), dummy, mip( down, i ) ), size: size( i ) } );
		for ( let i = levels - 2; i >= 0; i -- ) ups.push( { bg: bloomBG( i === levels - 2 ? mip( down, levels - 1 ) : mip( up, i + 1 ), mip( down, i ), mip( up, i ) ), size: size( i ) } );

		R = {
			textures, hist, blurred, tiles, quarter, full: [ w, h ], half: [ hw, hh ], downs, ups,
			// TAA writes history i from history 1-i
			taa: [ 0, 1 ].map( ( i ) => gpu.bindGroup( 'post.taa', bglTaa, [ uTaa, t.hdr, t.gMotion, t.linDepth, t.gAlbedo, t.gEmissive, hist[ 1 - i ], hist[ i ] ] ) ),
			mbTile: mbBG( bglMbTile, [ [ 0, t.gMotion ], [ 4, tileA ] ] ),
			mbNeighbour: mbBG( bglMbNeighbour, [ [ 1, tileA ], [ 4, tileB ] ] ),
			mbGather: [ HIST_A, HIST_B, RAW ].map( ( k ) => mbBG( bglMbGather, [ [ 0, t.gMotion ], [ 1, tileB ], [ 2, t.linDepth ], [ 3, src[ k ] ], [ 4, blurred ] ] ) ),
			first: src.map( ( s ) => bloomBG( s, dummy, mip( down, 0 ) ) ),
			extract: src.map( ( s ) => bloomBG( s, dummy, ext ) ),
			streak1: bloomBG( ext, dummy, s1 ), streak2: bloomBG( s1, dummy, s2 ), glare: bloomBG( s2, ext, glare ),
			out: src.map( ( s ) => gpu.bindGroup( 'post.composite', bglOut, [ uOut, s, mip( up, 0 ), mip( up, Math.min( 1, levels - 2 ) ), glare, t.distortion, t.linDepth, t.gAlbedo ] ) )
		};

	}

	engine.onResize( build );

	let index = 0, historyValid = false;

	const dispatch = ( pass, pipe, bg, w, h ) => { pass.setPipeline( pipe ); pass.setBindGroup( 1, bg ); pass.dispatchWorkgroups( Math.ceil( w / 8 ), Math.ceil( h / 8 ) ); };

	post.encode = ( g, outView ) => {

		const tg = engine.toggles, [ w, h ] = R.full;

		// ---- temporal anti-aliasing
		let source = RAW;
		if ( tg.taa ) {

			index ^= 1;
			fTaa[ 0 ] = historyValid && ! engine.resetHistory ? 0 : 1;
			g.write( uTaa, fTaa );
			g.compute( 'post.taa', ( p ) => dispatch( p, pTaa, R.taa[ index ], w, h ) );
			source = index;
			historyValid = true;

		} else historyValid = false;

		// SSGI reads this next frame
		g.enc.copyTextureToTexture( { texture: source === RAW ? engine.tex.hdr : R.hist[ index ] }, { texture: engine.tex.prevColor }, [ w, h ] );

		// ---- motion blur (nothing to blur across a cut)
		if ( tg.motionBlur && ! engine.resetHistory ) {

			const from = source;
			g.compute( 'post.mblur', ( p ) => {

				dispatch( p, pTile, R.mbTile, R.tiles[ 0 ], R.tiles[ 1 ] );
				dispatch( p, pNeighbour, R.mbNeighbour, R.tiles[ 0 ], R.tiles[ 1 ] );
				dispatch( p, pGather, R.mbGather[ from ], w, h );

			} );
			source = BLURRED;

		}

		const exposure = hdr.exposure * engine.exposure;

		// ---- bloom and glare
		if ( tg.bloom ) {

			fBloom[ 0 ] = exposure;
			g.write( uBloom, fBloom );
			const src = source;
			g.compute( 'post.bloom', ( p ) => {

				dispatch( p, pDownFirst, R.first[ src ], R.half[ 0 ], R.half[ 1 ] );
				for ( const d of R.downs ) dispatch( p, pDown, d.bg, d.size[ 0 ], d.size[ 1 ] );
				for ( const u of R.ups ) dispatch( p, pUp, u.bg, u.size[ 0 ], u.size[ 1 ] );
				const [ qw, qh ] = R.quarter;
				dispatch( p, pExtract, R.extract[ src ], qw, qh );
				dispatch( p, pStreak1, R.streak1, qw, qh );
				dispatch( p, pStreak2, R.streak2, qw, qh );
				dispatch( p, pGlare, R.glare, qw, qh );

			} );

		}

		// ---- composite
		const isHdr = gpu.canvasFormat === HDR_FORMAT && gpu.hdr.enabled;
		const paper = Math.max( 80, hdr.paperWhiteNits );
		const kick = writeFx( fOut );
		fOut[ 0 ] = hdr.exposure * kick;
		fOut[ 1 ] = hdr.saturation;
		fOut[ 2 ] = tg.bloom ? post.bloomStrength : 0;
		fOut[ 3 ] = source !== RAW && tg.taa ? SHARPEN : 0;
		fOut[ 4 ] = isHdr ? Math.max( 1, hdr.peakNits / paper ) : 1;
		fOut[ 5 ] = isHdr ? paper / SDR_WHITE_NITS : 1;
		fOut[ 6 ] = hdr.peakNits;
		fOut[ 7 ] = paper;
		fOut[ 31 ] = post.testPattern;
		g.write( uOut, fOut );
		g.render( 'post.composite', { colorAttachments: [ { view: outView, loadOp: 'clear', storeOp: 'store' } ] }, ( p ) => {

			p.setPipeline( isHdr ? pHdr : pSdr );
			p.setBindGroup( 1, R.out[ source ] );
			p.draw( 3 );

		} );

	};

	/** Calibration and tests: runs the tone curve on the GPU. colors = [[r,g,b]...] scene linear; returns canvas-primary linear values. */
	post.probeToneMap = async ( colors, peak = 1 ) => {

		const bgl = gpu.bgl( 'post.probe', [ 'read', 'rw' ], C );
		const pipe = await gpu.computePipeline( 'post.probe', `
#include <frame>
#include <common>
#include <post.tonemap>
@group(1) @binding(0) var<storage, read> src : array<vec4f>;
@group(1) @binding(1) var<storage, read_write> dst : array<vec4f>;
@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= arrayLength(&src)) { return; }
  let s = src[id.x];
  let t = toneMap(s.rgb, s.w);
  let c = select(M2020_709 * t, M2020_P3 * t, s.w > 1.0);
  dst[id.x] = vec4f(clamp(c, vec3f(0.0), vec3f(s.w)), 1.0);
}`, [ bgl ] );
		const data = new Float32Array( colors.length * 4 );
		colors.forEach( ( c, i ) => data.set( [ c[ 0 ], c[ 1 ], c[ 2 ], peak ], i * 4 ) );
		const src = gpu.buffer( 'post.probeIn', data, 'storage' ), dst = gpu.buffer( 'post.probeOut', data.byteLength, 'storage' );
		const bg = gpu.bindGroup( 'post.probe', bgl, [ src, dst ] );
		gpu.compute( 'post.probe', ( p ) => { p.setPipeline( pipe ); p.setBindGroup( 1, bg ); p.dispatchWorkgroups( Math.ceil( colors.length / 64 ) ); } );
		const out = new Float32Array( await gpu.readBuffer( dst ) );
		src.destroy(); dst.destroy();
		return colors.map( ( _, i ) => [ out[ i * 4 ], out[ i * 4 + 1 ], out[ i * 4 + 2 ] ] );

	};


	return post;

}
