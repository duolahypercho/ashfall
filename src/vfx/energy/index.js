// Energy VFX: every effect with a designed shape, and all dynamic lights. One raw 'transparent' pass, one 'distortion' pass.
import * as THREE from 'three/webgpu';
import spriteCode from './sprites.wgsl?raw';
import ribbonCode from './ribbons.wgsl?raw';
import groundCode from './ground.wgsl?raw';
import distortCode from './distort.wgsl?raw';
import { View, SpriteBatch, RibbonBatch, RIBBON_LAYOUT, makeNoise, fxPipeline } from './kit.js';
import { Shapes, Decals, LightKit } from './fx.js';
import { Lightning } from './lightning.js';
import { Trails } from './trails.js';
import { Aura } from './aura.js';
import { Ghosts } from './ghosts.js';
import { Beams } from './beams.js';
import { Projectiles } from './projectiles.js';
import { Glow } from './glow.js';
import { createReactions } from './reactions.js';

const PAL = { raiken: 0, enma: 1, neutral: 2 };
const palOf = ( o, d = 0 ) => ( typeof o === 'string' ? PAL[ o ] : o ) ?? d;

export async function createEnergy( engine, ctx ) {

	const { gpu } = engine;
	const view = new View( engine );
	const noise = makeNoise( gpu );
	const sprites = new SpriteBatch( engine, 640 );
	const distort = new SpriteBatch( engine, 96 );
	const ribbons = new RibbonBatch( engine );
	const decals = new Decals( engine );
	const lights = new LightKit( engine );
	const shapes = new Shapes( view, sprites, distort );
	const bolts = new Lightning( view, ribbons );
	const trails = new Trails( view, ribbons, ctx );
	const kit = { engine, ctx, view, noise, sprites, distort, ribbons, decals, lights, shapes, bolts, trails };
	kit.glow = new Glow( engine );
	kit.aura = await Aura.create( engine, view, noise, ctx );
	kit.ghosts = await Ghosts.create( engine, noise );
	kit.beams = await Beams.create( kit );
	kit.projectiles = new Projectiles( kit );
	const { aura, ghosts, beams, projectiles, glow } = kit;
	aura.cap = ( f ) => ( beams.beams.some( ( r ) => r.b.f === f && r.fire > 0 ) ? 0.55 : 1 );

	const spriteP = await fxPipeline( engine, 'energy.sprites', spriteCode, { depth: true, extra: [ 'tex' ] } );
	const ribbonP = await fxPipeline( engine, 'energy.ribbons', ribbonCode, { buffers: RIBBON_LAYOUT } );
	const groundP = await fxPipeline( engine, 'energy.ground', groundCode );
	const distortP = await fxPipeline( engine, 'energy.distort', distortCode, { lin: false, pass: false, targets: [ { format: 'rgba16float', blend: 'add' } ] } );
	const dummy = gpu.buffer( 'energy.dummy', 16, 'storage' );
	const bg = {};
	engine.onResize( () => {

		bg.sprites = gpu.bindGroup( 'energy.sprites', spriteP.bgl, [ sprites.buffer, noise, engine.tex.linDepth, engine.tex.gAlbedo ] );
		bg.ribbons = gpu.bindGroup( 'energy.ribbons', ribbonP.bgl, [ dummy, noise, engine.tex.linDepth ] );
		bg.ground = gpu.bindGroup( 'energy.ground', groundP.bgl, [ decals.buffer, noise, engine.tex.linDepth ] );

	} );
	bg.distort = gpu.bindGroup( 'energy.distort', distortP.bgl, [ distort.buffer, noise ] );

	const api = {
		// ---- public effect calls for other modules ------------------------------------------------
		lightning( a, b, o = {} ) { return bolts.add( a, b, { ...o, pal: palOf( o.pal ?? o.f ) } ); },
		/** ring({ pos, radius, life?, pal?, type?: 'ground'|'air'|'refract', normal?, strength? }) */
		ring( o ) {

			const pal = palOf( o.pal ?? o.f, 2 ), radius = o.radius ?? 3, life = o.life ?? 0.35;
			if ( o.type === 'refract' ) return shapes.heat( o.pos, radius, life, o.strength ?? 0.03 );
			if ( o.type === 'air' ) return shapes.ring( o.pos, radius, life, pal, { normal: o.normal ?? null, thick: o.thick ?? 0.12 } );
			return decals.add( 0, o.pos, radius, life, pal, { r0: 0.2, intensity: o.intensity ?? 1 } );

		},
		/** crack({ pos, radius, life?, pal?, hot? (seconds of glow) }) */
		crack( o ) { return decals.add( 1, o.pos, o.radius ?? 1.8, o.life ?? 4, palOf( o.pal ?? o.f, 0 ), { intensity: o.intensity ?? 1, hot: o.hot ?? 1.2 } ); },
		/** afterimage(fighterIndex | view, { alpha? }) */
		afterimage( f, o = {} ) { reactions.snapshot( typeof f === 'number' ? f : f.index, o.alpha ?? 1 ); },
		clear() {

			shapes.clear(); decals.clear(); bolts.clear(); trails.clear(); aura.clear(); ghosts.clear(); beams.clear(); projectiles.clear(); lights.clear(); glow.clear();
			sprites.count = distort.count = ribbons.count = 0;

		},
		stats: { sprites: 0, ribbonVerts: 0, lights: 0 }
	};
	const reactions = createReactions( kit, api );

	let enabled = true;
	api.update = ( dt ) => {

		sprites.count = distort.count = ribbons.count = 0;
		if ( ! engine.toggles.energy ) {

			if ( enabled ) { enabled = false; api.clear(); }
			return;

		}

		enabled = true;
		view.update();
		// emitters first, then the pools, so what they spawn shows up in this same frame
		reactions.update( dt );
		glow.begin();
		projectiles.update( dt );
		beams.update( dt );
		trails.update( dt );
		aura.update( dt );
		ghosts.update( dt );
		shapes.update( dt );
		bolts.update( dt );
		decals.update( dt );
		glow.end();
		sprites.upload(); distort.upload(); ribbons.upload();
		api.stats.sprites = sprites.count; api.stats.ribbonVerts = ribbons.count; api.stats.lights = lights.list.length;

	};

	engine.addPass( 'transparent', 'energy', ( pass ) => {

		if ( ! engine.toggles.energy ) return;
		beams.drawBackdrop( pass );
		if ( decals.count ) { pass.setPipeline( groundP.pipe ); pass.setBindGroup( 1, bg.ground ); pass.draw( 64 * 20 * 6, decals.count ); }
		ghosts.draw( pass );
		aura.draw( pass );
		beams.draw( pass );
		if ( ribbons.count ) { pass.setPipeline( ribbonP.pipe ); pass.setBindGroup( 1, bg.ribbons ); pass.setVertexBuffer( 0, ribbons.buffer ); pass.draw( ribbons.count ); }
		if ( sprites.count ) { pass.setPipeline( spriteP.pipe ); pass.setBindGroup( 1, bg.sprites ); pass.draw( 6, sprites.count ); }

	}, 10 );

	engine.addPass( 'distortion', 'energy.distort', ( pass ) => {

		if ( ! engine.toggles.energy || ! distort.count ) return;
		pass.setPipeline( distortP.pipe ); pass.setBindGroup( 1, bg.distort ); pass.draw( 6, distort.count );

	} );

	api.ready = async () => { ghosts.warm( ctx.fighters?.views ); };

	return api;

}
