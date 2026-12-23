// Bakes the material sets into two rgba8 texture arrays with full mip chains.
//   setA: r height, g albedo variation, b roughness, a cavity AO
//   setB: rg tangent-space normal slope (0.5 = flat), b crack mask
import bakeCode from './bake.wgsl?raw';

export const TEX_SIZE = 2048;
// tile size and relief depth in metres, in layer order: crust, soil, strata, masonry
export const SETS = [ { tile: 3.2, depth: 0.048 }, { tile: 2.0, depth: 0.05 }, { tile: 3.0, depth: 0.09 }, { tile: 2.0, depth: 0.03 } ];

const FINISH = /* wgsl */`
struct Info { layer : u32, depth : f32, tile : f32, pad : f32 };
@group(1) @binding(0) var<uniform> info : Info;
@group(1) @binding(1) var src : texture_2d<f32>;
@group(1) @binding(2) var outA : texture_storage_2d<rgba8unorm, write>;
@group(1) @binding(3) var outB : texture_storage_2d<rgba8unorm, write>;
fn at(p : vec2i) -> vec4f { let n = vec2i(textureDimensions(src)); return textureLoad(src, (p + n) % n, 0); }
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let p = vec2i(id.xy); let c = at(p);
  let texel = info.tile / f32(textureDimensions(src).x);
  let dx = (at(p + vec2i(1, 0)).r - at(p - vec2i(1, 0)).r) * info.depth / (2.0 * texel);
  let dy = (at(p + vec2i(0, 1)).r - at(p - vec2i(0, 1)).r) * info.depth / (2.0 * texel);
  // cavity: how far below its surroundings a texel sits, at three radii
  var occ = 0.0;
  for (var k = 0; k < 3; k++) {
    let r = 4 << u32(k * 2 - min(k, 1));
    var s = 0.0;
    for (var i = 0; i < 8; i++) {
      let a = (f32(i) + f32(k) * 0.33) * 0.785398;
      s += max(at(p + vec2i(i32(round(cos(a) * f32(r))), i32(round(sin(a) * f32(r))))).r - c.r, 0.0);
    }
    occ += s / 8.0;
  }
  textureStore(outA, p, i32(info.layer), vec4f(c.r, c.g, c.b, clamp(1.0 - occ * 0.95, 0.12, 1.0)));
  textureStore(outB, p, i32(info.layer), vec4f(clamp(vec2f(-dx, -dy) * 0.25 + 0.5, vec2f(0.0), vec2f(1.0)), c.a, 1.0));
}`.replaceAll( 'texture_storage_2d<rgba8unorm, write>', 'texture_storage_2d_array<rgba8unorm, write>' );

const MIP = /* wgsl */`
@group(1) @binding(0) var src : texture_2d_array<f32>;
@group(1) @binding(1) var dst : texture_storage_2d_array<rgba8unorm, write>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= textureDimensions(dst))) { return; }
  let p = vec2i(id.xy) * 2; let l = i32(id.z);
  textureStore(dst, id.xy, l, 0.25 * (textureLoad(src, p, l, 0) + textureLoad(src, p + vec2i(1, 0), l, 0) + textureLoad(src, p + vec2i(0, 1), l, 0) + textureLoad(src, p + vec2i(1, 1), l, 0)));
}`;

export async function bakeTextures( engine ) {

	const { gpu } = engine, { device } = gpu;
	const mips = Math.log2( TEX_SIZE ) + 1;
	const array = ( label ) => gpu.texture( label, { size: [ TEX_SIZE, TEX_SIZE, SETS.length ], format: 'rgba8unorm', mips, usage: 'sampled+storage' } );
	const setA = array( 'arena.setA' ), setB = array( 'arena.setB' );
	const tmp = gpu.texture( 'arena.shape', { size: [ TEX_SIZE, TEX_SIZE ], format: 'rgba16float', usage: 'sampled+storage' } );

	const shapeBGL = gpu.bgl( 'arena.shape', [ 'uniform', 'store:rgba16float' ] );
	const finishBGL = gpu.bgl( 'arena.finish', [ 'uniform', 'tex', 'storeArray:rgba8unorm', 'storeArray:rgba8unorm' ] );
	const mipBGL = gpu.bgl( 'arena.mip', [ 'texArray', 'storeArray:rgba8unorm' ] );
	const [ shape, finish, mip ] = await Promise.all( [
		gpu.computePipeline( 'arena.shape', bakeCode, [ shapeBGL ], { entry: 'shape' } ),
		gpu.computePipeline( 'arena.finish', FINISH, [ finishBGL ] ),
		gpu.computePipeline( 'arena.mip', MIP, [ mipBGL ] )
	] );

	const run = ( pipe, bg, x, y, z = 1 ) => {

		gpu.compute( 'arena.bake', ( p ) => { p.setPipeline( pipe ); p.setBindGroup( 1, bg ); p.dispatchWorkgroups( x, y, z ); } );
		gpu.flush();

	};

	for ( let layer = 0; layer < SETS.length; layer ++ ) {

		const data = new ArrayBuffer( 16 );
		new Uint32Array( data, 0, 1 )[ 0 ] = layer;
		new Float32Array( data, 4, 2 ).set( [ SETS[ layer ].depth, SETS[ layer ].tile ] );
		const info = gpu.buffer( 'arena.info' + layer, new Float32Array( data ), 'uniform' );
		run( shape, gpu.bindGroup( 'arena.shape', shapeBGL, [ info, tmp ] ), TEX_SIZE / 8, TEX_SIZE / 8 );
		run( finish, gpu.bindGroup( 'arena.finish', finishBGL, [ info, tmp, setA.createView( { dimension: '2d-array', baseMipLevel: 0, mipLevelCount: 1 } ), setB.createView( { dimension: '2d-array', baseMipLevel: 0, mipLevelCount: 1 } ) ] ), TEX_SIZE / 8, TEX_SIZE / 8 );
		await device.queue.onSubmittedWorkDone();

	}

	for ( const tex of [ setA, setB ] ) for ( let m = 1; m < mips; m ++ ) {

		const view = ( level ) => tex.createView( { dimension: '2d-array', baseMipLevel: level, mipLevelCount: 1 } );
		const n = Math.ceil( ( TEX_SIZE >> m ) / 8 );
		run( mip, gpu.bindGroup( 'arena.mip', mipBGL, [ view( m - 1 ), view( m ) ] ), n, n, SETS.length );

	}

	tmp.destroy();
	return { setA: setA.createView( { dimension: '2d-array' } ), setB: setB.createView( { dimension: '2d-array' } ) };

}
