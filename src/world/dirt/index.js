// ASHFALL dirt: a GPU ground that gets dug, thrown, piles up and stays dug, plus every solid grain, clod and rock.
import * as THREE from 'three/webgpu';
import { createSim } from './sim.js';
import { createEffects } from './effects.js';
import { createReactions } from './reactions.js';
import { debugStats } from './debug.js';

export async function createDirt( engine, ctx ) {

	const sim = await createSim( engine );
	const fx = createEffects( engine, sim );
	const reactions = createReactions( engine, ctx, sim, fx );
	let liftId = 0;

	engine.addPass( 'sim', 'dirt', () => sim.run(), - 10 );   // early: feet and other effects may read this frame's ground
	const drawPass = engine.addPass( 'gbuffer', 'dirt', ( pass ) => sim.dirt.draw( pass ) );

	const v = ( p ) => new THREE.Vector3( p.x, p.y ?? 0, p.z );

	return {
		sim, fx,

		/** impulse({ type:'crater'|'trench'|'blast'|'scuff'|'lift', pos, pos2?, dir?, radius, depth?, strength, up?, duration? }) */
		impulse( o ) {

			if ( ! engine.toggles.dirt ) return;
			const pos = v( o.pos ), radius = o.radius ?? 1, strength = o.strength ?? 1;
			const end = () => o.pos2 ? v( o.pos2 ) : pos.clone().addScaledVector( v( o.dir ?? { x: 1, z: 0 } ).normalize(), radius * 3 );
			switch ( o.type ) {

				case 'crater': fx.crater( pos, { radius, depth: o.depth ?? Math.min( 0.45, 0.14 * radius ), speed: 3 + 2.5 * Math.min( 1.5, strength ), superHit: ( o.depth ?? 0 ) > 0.22, dir: o.dir ? v( o.dir ) : null } ); break;
				case 'trench': {

					const b = end();
					fx.trench( pos, b, { radius, depth: o.depth ?? 0.22, limit: o.depth ?? 0.22, dt: o.duration ?? 0.3, heat: Math.min( 1, strength * 0.6 ) } );
					break;

				}

				case 'blast': fx.blast( pos, { radius, strength: 4 * strength, up: o.up ?? 2.2, depth: o.depth ?? 0.02 } ); break;
				case 'scuff': fx.scuff( pos, end(), { width: radius, depth: o.depth ?? 0.05, speed: 4 * strength, count: 800 * strength } ); break;
				case 'lift': fx.levitate( 'impulse' + ( liftId ++ % 4 ), () => pos, { radius, up: o.up ?? 1, duration: o.duration ?? 1.5 } ); break;

			}

		},

		groundHeight( x, z ) { return sim.groundHeight( x, z ); },
		reset() { fx.reset(); sim.reset(); },

		update( dt ) {

			// a disabled pass lets the engine skip opening the raw G-buffer pass at all
			sim.poll();
			drawPass.enabled = engine.toggles.dirt;
			for ( const c of sim.dirt.casters ) c.visible = engine.toggles.dirt;
			if ( ! engine.toggles.dirt ) return;
			reactions.update( dt );
			fx.update( dt );

		},

		/** Test support: volumes, extremes and NaNs read back from the GPU. */
		stats() { return debugStats( engine, sim ); }
	};

}
