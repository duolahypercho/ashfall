// Core lighting: depth linearization, the sky map, and the deferred lighting pass. Shadows and GI plug in as WGSL chunks.
import { registerChunk } from '../../core/chunks.js';
import { STAGE } from '../../core/gpu.js';
import lightingCode from './lighting.wgsl?raw';

export const SKY_W = 1024, SKY_H = 512, SKY_MIPS = 8;

registerChunk( 'sky', /* wgsl */`
// Equirectangular HDR sky map, rgba16float, mip n = progressively blurred (roughness * 6 is a good lod).
fn skyUV(d : vec3f) -> vec2f { return vec2f(atan2(d.z, d.x) * 0.15915494309 + 0.5, acos(clamp(d.y, -1.0, 1.0)) * 0.31830988618); }
fn skyDir(uv : vec2f) -> vec3f { let phi = (uv.x - 0.5) * 6.28318530718; let th = uv.y * 3.14159265359; return vec3f(cos(phi) * sin(th), cos(th), sin(phi) * sin(th)); }
fn skySample(t : texture_2d<f32>, d : vec3f, lod : f32) -> vec3f { return textureSampleLevel(t, sRepeat, skyUV(d), lod).rgb; }
` );

const LINEAR = /* wgsl */`
#include <frame>
#include <common>
@group(1) @binding(0) var gDepth : texture_depth_2d;
@vertex fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4f { return fsTriangle(i); }
@fragment fn fs(@builtin(position) p : vec4f) -> @location(0) vec4f { return vec4f(linearDepth(textureLoad(gDepth, vec2i(p.xy), 0))); }
`;

// Fallback sky so the engine always has one. The arena module overwrites engine.tex.sky (all mips) at start-up.
const DEFAULT_SKY = /* wgsl */`
#include <frame>
#include <common>
#include <sky>
@group(1) @binding(0) var dst : texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  let d = skyDir((vec2f(id.xy) + 0.5) / size);
  let blur = 1024.0 / size.x;
  let s = max(dot(d, frame.sunDir.xyz), 0.0);
  let h = sat(d.y);
  var c = mix(vec3f(1.35, 0.62, 0.32), vec3f(0.16, 0.26, 0.55), pow(h, 0.45)) * 0.9;
  c += vec3f(2.4, 1.2, 0.5) * pow(s, max(2.0, 24.0 / blur)) + frame.sunColor.rgb * 6.0 * pow(s, 1200.0 / (blur * blur)) / blur;
  if (d.y < 0.0) { c = mix(c, vec3f(0.16, 0.10, 0.08), sat(-d.y * 6.0)); }
  textureStore(dst, id.xy, vec4f(c, 1.0));
}
`;

export class Lighting {

	constructor( engine ) {

		this.engine = engine;
		const { gpu } = engine;
		engine.tex.sky = gpu.texture( 'sky', { size: [ SKY_W, SKY_H ], format: 'rgba16float', mips: SKY_MIPS, usage: 'sampled+storage+render' } );
		engine.views.sky = engine.tex.sky.createView();
		this.bglLin = gpu.bgl( 'linear', [ 'depth' ], STAGE.FRAGMENT );
		this.bgl = gpu.bgl( 'lighting', [ 'tex', 'tex', 'tex', 'tex', 'depth', 'ftex', 'tex' ], STAGE.FRAGMENT );

	}

	async defaultSky() {

		const { gpu, tex } = this.engine;
		const bgl = gpu.bgl( 'defaultSky', [ 'store:rgba16float' ] );
		const p = await gpu.computePipeline( 'defaultSky', DEFAULT_SKY, [ bgl ] );
		this.engine._uploadFrame();
		gpu.compute( 'defaultSky', ( pass ) => {

			pass.setPipeline( p );
			for ( let m = 0; m < SKY_MIPS; m ++ ) {

				pass.setBindGroup( 1, gpu.bindGroup( 'sky' + m, bgl, [ tex.sky.createView( { baseMipLevel: m, mipLevelCount: 1 } ) ] ) );
				pass.dispatchWorkgroups( Math.ceil( ( SKY_W >> m ) / 8 ), Math.ceil( ( SKY_H >> m ) / 8 ) );

			}

		} );
		gpu.flush();

	}

	/** Compiles the lighting shader. Runs after every module exists, because shadows and GI provide WGSL. */
	async build() {

		const e = this.engine, { gpu } = e;
		registerChunk( 'vsm', e.vsm.wgsl( 2 ) );
		registerChunk( 'gi', e.gi.wgsl( 3 ) );
		const layouts = [ this.bgl, e.vsm.bgl, e.gi.bgl ];
		[ this.pLin, this.pipe, this.pipeNoContact ] = await Promise.all( [
			gpu.renderPipeline( 'linearDepth', LINEAR, [ this.bglLin ], { targets: [ { format: 'r32float' } ] } ),
			gpu.renderPipeline( 'lighting', lightingCode, layouts, { targets: [ { format: 'rgba16float' } ], constants: { CONTACT: 1 } } ),
			gpu.renderPipeline( 'lighting.nc', lightingCode, layouts, { targets: [ { format: 'rgba16float' } ], constants: { CONTACT: 0 } } )
		] );
		e.onResize( () => {

			const t = e.tex;
			this.bgLin = gpu.bindGroup( 'linear', this.bglLin, [ t.depth ] );
			this.bg = gpu.bindGroup( 'lighting', this.bgl, [ t.gAlbedo, t.gNormal, t.gEmissive, t.gMotion, t.depth, t.linDepth, t.sky ] );

		} );

	}

	linearize() {

		const { gpu, views } = this.engine;
		gpu.render( 'linearDepth', { colorAttachments: [ { view: views.linDepth, loadOp: 'clear', storeOp: 'store' } ] }, ( p ) => {

			p.setPipeline( this.pLin ); p.setBindGroup( 1, this.bgLin ); p.draw( 3 );

		} );

	}

	encode() {

		const e = this.engine, { gpu, views } = e;
		gpu.render( 'lighting', { colorAttachments: [ { view: views.hdr, loadOp: 'clear', storeOp: 'store' } ] }, ( p ) => {

			p.setPipeline( e.toggles.contact ? this.pipe : this.pipeNoContact );
			p.setBindGroup( 1, this.bg );
			p.setBindGroup( 2, e.vsm.bindGroup );
			p.setBindGroup( 3, e.gi.bindGroup );
			p.draw( 3 );

		} );

	}

}
