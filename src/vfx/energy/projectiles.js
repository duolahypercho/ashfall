// RAIKEN's storm orb and ENMA's flame javelin, following the live projectile objects.
import * as THREE from 'three/webgpu';
import { SPRITE, RIBBON, hash } from './kit.js';
import { FACE, PAL_HOT, PAL_RGB } from './fx.js';

const N = 16;

export class Projectiles {

	constructor( kit ) {

		this.kit = kit;
		this.list = [];
		this.pts = Array.from( { length: N }, () => new THREE.Vector3() );
		this.dir = new THREE.Vector3(); this.side = new THREE.Vector3(); this.U = new THREE.Vector3(); this.V = new THREE.Vector3();
		this.p = new THREE.Vector3(); this.q = new THREE.Vector3();
		this.time = 0;

	}

	spawn( p ) {

		const { shapes, lights } = this.kit, pal = p.f;
		this.dir.copy( p.vel ).normalize();
		this.list.push( { p, age: 0, tick: 0, seed: Math.random(), start: p.pos.clone(), light: lights.hold( p.pos, PAL_HOT[ pal ], 14, 7, { flicker: 0.3 } ) } );
		// launch: flash, a ring stood across the flight path, backward spray
		shapes.core( p.pos, 0.75, 0.1, pal, { pull: 0.9 } );
		shapes.ring( p.pos, 1.0, 0.18, pal, { normal: this.q.set( this.dir.x, 0, 0.55 ), thick: 0.16 } );
		for ( let i = 0; i < 9; i ++ ) {

			const a = ( Math.random() - 0.5 ) * 2.4;
			this.q.copy( this.dir ).multiplyScalar( - Math.cos( a ) * 6 );
			this.q.y += Math.sin( a ) * 6;
			shapes.needle( p.pos, this.q, 0.35 + Math.random() * 0.45, 0.035, 0.16, pal, { drag: 9 } );

		}

		lights.flash( p.pos, PAL_HOT[ pal ], 80, 8, 0.15 );

	}

	remove( p ) {

		const i = this.list.findIndex( ( r ) => r.p === p );
		if ( i >= 0 ) { this.list[ i ].light.remove(); this.list.splice( i, 1 ); }

	}

	clear() { for ( const r of this.list ) r.light.remove(); this.list.length = 0; }

	update( dt ) {

		this.time += dt;
		const { view, sprites, ribbons, bolts, shapes, distort } = this.kit;
		for ( let i = this.list.length - 1; i >= 0; i -- ) {

			const r = this.list[ i ], p = r.p;
			if ( ! p.alive ) { this.remove( p ); continue; }
			const pal = p.f, pos = p.pos, size = p.radius / 0.22;
			this.dir.copy( p.vel ).normalize();
			this.side.crossVectors( this.dir, this.q.subVectors( view.pos, pos ) ).normalize();
			r.light.pos.copy( pos );
			this.kit.glow.add( pos, this.p.copy( pos ).addScaledVector( this.dir, p.kind === 'spear' ? - 0.9 : - 0.3 ), p.radius * 0.9, PAL_RGB[ pal ], 7 );
			const travelled = pos.distanceTo( r.start ), born = Math.min( 1, r.age / 0.08 );
			r.tick -= dt;

			if ( p.kind === 'spear' ) {

				const L = 1.05 * size * ( 0.55 + 0.45 * born ), W = 0.44 * size;
				this.p.copy( pos ).addScaledVector( this.dir, - L * 0.55 );
				this.U.copy( this.dir ).multiplyScalar( L ); this.V.copy( this.side ).multiplyScalar( W );
				sprites.push( SPRITE.SPEAR, this.p, this.U, this.V, 0, r.seed, pal, 1, 0, 0, 1, 0.2 );
				// two twisting tails of fire
				for ( let k = 0; k < 2; k ++ ) {

					const len = Math.min( travelled + 0.2, 2.4 );
					for ( let j = 0; j < N; j ++ ) {

						const u = j / ( N - 1 );
						this.pts[ j ].copy( pos ).addScaledVector( this.dir, - 0.5 - u * len ).addScaledVector( this.side, Math.sin( u * 8 - this.time * 30 + k * Math.PI ) * ( 0.06 + u * 0.3 ) );
						this.pts[ j ].y += u * u * 0.3;

					}

					ribbons.begin( RIBBON.FIRE, pal, 1, k * 0.43 );
					ribbons.line( view, this.pts, N, ( u ) => 0.3 * size * ( 1 - u ) + 0.02 );

				}

				if ( r.tick <= 0 ) {

					r.tick = 0.045;
					this.p.copy( pos ).addScaledVector( this.dir, - 0.7 ).addScaledVector( this.side, ( Math.random() - 0.5 ) * 0.4 );
					const s = shapes.add( SPRITE.TONGUE, this.p, 0.28, pal );
					s.face = FACE.AXIS; s.vel.set( - this.dir.x * 1.5, 1.6 + Math.random(), 0 ); s.dir.set( - this.dir.x, 0.5, 0 ); s.sx0 = 0.3; s.sx1 = 0.45; s.sy0 = 0.16; s.sy1 = 0.08;

				}

			} else {

				const R = 0.8 * size * ( 0.4 + 0.6 * born );
				// squash and stretch along the flight direction
				this.U.copy( this.dir ).multiplyScalar( R * 1.12 ); this.V.copy( this.side ).multiplyScalar( R * 0.94 );
				sprites.push( SPRITE.ORB, pos, this.U, this.V, 0, r.seed, pal, 1, 0, 0, 1, 0.25 );
				// trailing ribbons corkscrewing behind
				const len = Math.min( travelled + 0.15, 2.2 );
				for ( let k = 0; k < 3; k ++ ) {

					for ( let j = 0; j < N; j ++ ) {

						const u = j / ( N - 1 ), a = u * 7 - this.time * 26 + k * 2.094;
						// storm, not spring: the wave is kicked sideways by a fresh zigzag every two frames
						const kink = ( hash( j + k * 31, Math.floor( this.time * 30 ) ) - 0.5 ) * 0.22 * Math.min( 1, u * 4 );
						this.pts[ j ].copy( pos ).addScaledVector( this.dir, - 0.1 - u * len * ( 1 - k * 0.24 ) ).addScaledVector( this.side, ( Math.sin( a ) * ( 0.12 + 0.09 * k ) * ( 1 - u * 0.4 ) + kink + ( k - 1 ) * 0.1 ) * size );
						this.pts[ j ].z += Math.cos( a ) * 0.16 * size;

					}

					ribbons.begin( RIBBON.ENERGY, pal, 1, k * 0.31 );
					ribbons.line( view, this.pts, N, ( u ) => ( 0.25 - k * 0.07 ) * size * ( 1 - u ) + 0.008 );

				}

				if ( r.tick <= 0 ) {

					r.tick = 0.055;
					const a = Math.random() * Math.PI * 2, l = 0.45 + Math.random() * 0.45;
					this.p.copy( pos ).addScaledVector( view.right, Math.cos( a ) * 0.18 ).addScaledVector( view.up, Math.sin( a ) * 0.18 );
					this.q.copy( pos ).addScaledVector( view.right, Math.cos( a ) * l - this.dir.x * 0.3 ).addScaledVector( view.up, Math.sin( a ) * l );
					bolts.add( this.p, this.q, { pal, width: 0.035, life: 0.085, branches: 1 } );

				}

			}

			distort.push( 2, pos, this.U.copy( view.right ).multiplyScalar( 0.75 * size ), this.V.copy( view.up ).multiplyScalar( 0.75 * size ), 0, r.seed, 0, 0.012 );
			r.age += dt;

		}

	}

}
