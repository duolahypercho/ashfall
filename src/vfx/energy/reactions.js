// Gameplay events to effects: impact compositions, movement lines, charge and power-up states.
import * as THREE from 'three/webgpu';
import { SPRITE } from './kit.js';
import { FACE, PAL_RGB, PAL_HOT } from './fx.js';

const POINTS = [ 'head', 'handL', 'handR', 'elbowL', 'elbowR', 'footL', 'footR', 'kneeL', 'kneeR', 'chest', 'pelvis' ];

export function createReactions( kit, api ) {

	const { engine, ctx, view, shapes, decals, lights, bolts, trails, aura, ghosts, beams, projectiles } = kit;
	const on = ( type, fn ) => engine.events.on( type, ( p ) => { if ( engine.toggles.energy ) fn( p ); } );
	const a = new THREE.Vector3(), b = new THREE.Vector3(), c = new THREE.Vector3(), d = new THREE.Vector3(), n = new THREE.Vector3();
	const charging = [ 0, 0 ], chargeTick = [ 0, 0 ], arcTick = [ 0, 0 ], echo = [ 0, 0 ], echoTick = [ 0, 0 ];
	const chargeLight = [ null, null ];
	const rnd = ( k = 1 ) => ( Math.random() - 0.5 ) * 2 * k;

	/** The hit burst: one big star, a white core, a fast ring, needles biased along the blow, a few shards. */
	function impact( pos, dir, power, pal, { counter = false, kind = 'light' } = {} ) {

		const sup = kind === 'super' || kind === 'ultimate', heavy = power > 0.5 || sup;
		const S = ( 0.56 + power * 1.0 ) * ( counter ? 1.3 : 1 ) * ( sup ? 1.12 : 1 );
		const life = 0.13 + power * 0.1;
		const ang = view.angle( dir );
		// the flash: stretched across the blow, two to three frames
		shapes.core( pos, S * ( sup ? 0.8 : 1.15 ), 0.05 + power * 0.03, pal, { ang: ang + Math.PI / 2, squash: 0.55, intensity: 0.9 + power * 0.6 } );
		shapes.star( pos, S, life, pal, { ang, spikes: heavy ? 14 : 10, bias: 1.1 } );
		if ( heavy ) shapes.star( pos, S * 0.62, life * 1.15, pal, { ang: ang + 0.4, spikes: 9, bias: 0.3, pull: 0.65 } );
		shapes.ring( pos, S * 1.3, 0.11 + power * 0.07, pal, { thick: 0.035 + power * 0.04, pull: 0.5, squash: 0.82, ang: ang + Math.PI / 2 } );
		// tapered needles, mostly along the direction the victim is sent
		const count = Math.round( 5 + power * 9 );
		for ( let i = 0; i < count; i ++ ) {

			const back = i % 4 === 3;
			const t = ang + ( back ? Math.PI : 0 ) + rnd( back ? 0.7 : 0.55 );
			d.copy( view.right ).multiplyScalar( Math.cos( t ) ).addScaledVector( view.up, Math.sin( t ) );
			a.copy( pos ).addScaledVector( d, S * 0.35 );
			b.copy( d ).multiplyScalar( ( 7 + Math.random() * 10 ) * ( 0.6 + power ) * ( back ? 0.55 : 1 ) );
			shapes.needle( a, b, S * ( 0.35 + Math.random() * ( back ? 0.3 : 0.75 ) ), 0.016 + power * 0.028, life * ( 0.8 + Math.random() * 0.5 ), pal, { drag: 11, pull: 0.5 } );

		}

		for ( let i = 0; i < ( heavy ? 7 : 3 ); i ++ ) {

			d.copy( dir ).multiplyScalar( 2 + Math.random() * 4 );
			d.x += rnd( 2.5 ); d.y += 1 + Math.random() * 3.5; d.z += rnd( 1.5 );
			shapes.shard( pos, d, 0.035 + power * 0.04, 0.22 + Math.random() * 0.2, pal );

		}

		if ( heavy ) {

			// air ring punched out behind the victim, and a lens ripple
			a.copy( pos ).addScaledVector( dir, 0.35 );
			n.set( dir.x, dir.y, 0.7 );
			shapes.ring( a, S * 0.9, 0.18, pal, { normal: n, thick: 0.08 } );
			shapes.heat( pos, S * 2.2, 0.24, 0.022 + power * 0.02 );

		} else shapes.heat( pos, S * 1.5, 0.14, 0.012 );

		if ( pal === 0 && power > 0.3 ) for ( let i = 0; i < 2 + power * 3; i ++ ) {

			const t = ang + rnd( 2.2 );
			d.copy( view.right ).multiplyScalar( Math.cos( t ) ).addScaledVector( view.up, Math.sin( t ) );
			a.copy( pos ).addScaledVector( view.fwd, - 0.45 );
			b.copy( a ).addScaledVector( d, S * ( 0.9 + Math.random() * 0.8 ) );
			bolts.add( a, b, { pal, width: 0.03 + power * 0.03, life: life * 0.6, branches: 1 } );

		}

		if ( pal === 1 && power > 0.3 ) for ( let i = 0; i < 3 + power * 4; i ++ ) {

			const t = ang + rnd( 2.0 );
			d.copy( view.right ).multiplyScalar( Math.cos( t ) ).addScaledVector( view.up, Math.sin( t ) );
			a.copy( pos ).addScaledVector( d, S * 0.4 );
			const s = shapes.add( SPRITE.TONGUE, a, life * 1.3, pal );
			s.face = FACE.AXIS; s.vel.copy( d ).multiplyScalar( 4 + power * 4 ); s.dir.copy( d ); s.drag = 7; s.sx0 = S * 0.3; s.sx1 = S * 0.62; s.sy0 = S * 0.24; s.sy1 = S * 0.12; s.pull = 0.45;

		}

		if ( sup ) {

			for ( let i = 0; i < 2; i ++ ) shapes.needle( pos, a.copy( view.right ).multiplyScalar( i ? - 1 : 1 ).addScaledVector( view.up, i ? 0.35 : 0.55 ).multiplyScalar( 0.01 ), S * 3, 0.05, 0.14, pal, { drag: 0 } );
			decals.add( 0, pos, 5, 0.4, pal, { r0: 0.3 } );

		}

		a.copy( pos ); a.z += 0.6;
		lights.flash( a, PAL_HOT[ pal ], 45 + power * 130 * ( counter ? 1.3 : 1 ), 6 + power * 5, 0.14 + power * 0.14 );

	}

	function block( p ) {

		const pal = p.attacker ?? 0;
		a.copy( p.pos ).addScaledVector( p.dir, - 0.16 );
		n.subVectors( view.pos, a ).normalize().addScaledVector( p.dir, - 0.85 ).normalize();
		// the barrier takes the defender's colour
		const s = shapes.add( SPRITE.PLATE, a, 0.27, p.victim ?? 1 - pal );
		s.face = FACE.PLANE; s.dir.copy( n ); s.sx0 = 0.5; s.sx1 = 0.66; s.sy0 = 0.62; s.sy1 = 0.8; s.pull = 0.5; s.ang = rnd( 0.15 );
		shapes.core( a, 0.34 + p.power * 0.3, 0.05, 2, { pull: 0.7 } );
		shapes.ring( a, 1.0, 0.14, p.victim ?? 0, { normal: n, thick: 0.08, pull: 0.45 } );
		const ang = view.angle( p.dir ) + Math.PI;
		for ( let i = 0; i < 10; i ++ ) {

			const t = ang + rnd( 1.25 );
			d.copy( view.right ).multiplyScalar( Math.cos( t ) ).addScaledVector( view.up, Math.sin( t ) );
			shapes.needle( a, b.copy( d ).multiplyScalar( 8 + Math.random() * 8 ), 0.25 + Math.random() * 0.4, 0.018, 0.14, pal, { drag: 12, pull: 0.55 } );

		}

		for ( let i = 0; i < 4; i ++ ) shapes.shard( a, b.set( - p.dir.x * 3 + rnd( 2 ), 1.5 + rnd( 2 ), rnd( 1.5 ) ), 0.04, 0.3, p.victim ?? 0 );
		shapes.heat( a, 1.2, 0.18, 0.02 );
		lights.flash( b.copy( a ).setZ( a.z + 0.6 ), PAL_HOT[ p.victim ?? 0 ], 60 + p.power * 60, 7, 0.16 );

	}

	function clash( p ) {

		const pos = p.pos, P = p.power ?? 0.8, k = ( p.size ?? 1 ) * ( p.hold ? 0.6 : 1 );
		shapes.core( pos, ( 1.8 * P + 0.5 ) * k, 0.075, 2, { intensity: 1.4, squash: 0.8 } );
		for ( let i = 0; i < 2; i ++ ) {

			const s = shapes.add( SPRITE.SLASH, pos, 0.24, i );
			s.ang = i ? Math.PI * 0.27 : Math.PI * 0.73; s.sx0 = s.sx1 = ( 2.2 * P + 0.5 ) * k; s.sy0 = s.sy1 = ( 0.9 * P + 0.2 ) * k; s.p0 = i ? 0.14 : - 0.14; s.pull = 0.9;
			shapes.ring( pos, ( 1.4 + i * 1.0 ) * k, 0.2 + i * 0.07, i, { thick: 0.09, pull: 0.5 } );

		}

		shapes.star( pos, ( 1.2 * P + 0.3 ) * k, 0.2, 0, { ang: 0.5, spikes: 9, pull: 0.4 } );
		shapes.star( pos, ( 0.9 * P + 0.2 ) * k, 0.2, 1, { ang: 0.1, spikes: 8, pull: 0.45 } );
		for ( let i = 0; i < ( p.hold ? 12 : 22 ); i ++ ) {

			const t = Math.random() * Math.PI * 2;
			d.copy( view.right ).multiplyScalar( Math.cos( t ) ).addScaledVector( view.up, Math.sin( t ) );
			shapes.needle( pos, b.copy( d ).multiplyScalar( ( 9 + Math.random() * 12 ) * k ), ( 0.4 + Math.random() ) * k, 0.035, 0.24, i & 1, { drag: 9 } );

		}

		shapes.heat( pos, 4 * k, 0.35, 0.045 );
		if ( ! p.hold ) decals.add( 0, pos, 4.5, 0.45, 2, { r0: 0.3 } );
		lights.flash( a.copy( pos ).setZ( pos.z + 0.8 ), [ 0.8, 0.85, 1 ], p.hold ? 130 : 320, 14, 0.3 );

	}

	// ---- movement ------------------------------------------------------------------------------

	function speedLines( f, pos, dir, count = 14 ) {

		for ( let i = 0; i < count; i ++ ) {

			a.set( pos.x - dir.x * ( 0.1 + Math.random() * 0.9 ), pos.y + 0.12 + Math.random() * 1.7, pos.z + rnd( 0.35 ) );
			b.copy( dir ).multiplyScalar( 3 + Math.random() * 5 );
			const s = shapes.needle( a, b, 0.5 + Math.random() * 1.1, 0.012 + Math.random() * 0.022, 0.16 + Math.random() * 0.12, i % 3 ? 2 : f, { drag: 7 } );
			s.alpha = 0.85; s.delay = Math.random() * 0.07;

		}

	}

	function dashFx( p, strength = 1 ) {

		const f = p.f, dir = c.copy( p.dir ).normalize();
		speedLines( f, p.pos, dir, Math.round( 14 * strength ) );
		a.set( p.pos.x, p.pos.y + 0.95, p.pos.z );
		// wake: two rings stretched across the path, thrown backward
		for ( let i = 0; i < 2; i ++ ) {

			b.copy( a ).addScaledVector( dir, i * 0.35 - 0.15 );
			const s = shapes.ring( b, 1.05 - i * 0.35, 0.16 + i * 0.04, i ? f : 2, { normal: n.set( dir.x, 0, 0.45 ), thick: 0.07 } );
			s.alpha = 0.75; s.delay = i * 0.03;

		}

		if ( p.pos.y < 0.3 ) decals.add( 0, p.pos, 1.8 * strength, 0.3, 2, { r0: 0.2 } );
		lights.flash( a, PAL_RGB[ f ], 22, 5, 0.18 );
		echo[ f ] = 0.2 * strength; echoTick[ f ] = 0;

	}

	function snapshot( f, alpha = 1 ) {

		const v = ctx.fighters?.views?.[ f ];
		if ( ! v ) return;
		if ( ! ghosts.snapshot( v, alpha ) ) aura.ghost( f, alpha );

	}

	function teleport( p ) {

		const f = p.f;
		snapshot( f, 1 ); // the view has not moved yet: this is the pose it left behind
		for ( const [ at, delay ] of [ [ p.from, 0 ], [ p.to, 0.045 ] ] ) {

			a.set( at.x, at.y + 1.0, at.z );
			const s = shapes.add( SPRITE.SLICES, a, 0.2, f );
			s.sx0 = 0.75; s.sx1 = delay ? 0.55 : 1.05; s.sy0 = 1.7; s.sy1 = 1.3; s.p0 = delay ? - 1 : 1; s.delay = delay; s.pull = 0.4;
			shapes.ring( a.set( at.x, at.y + 0.9, at.z ), 1.2, 0.18, f, { normal: n.set( 0, 1, 0.22 ), thick: 0.1 } ).delay = delay;
			shapes.core( a, 0.75, 0.06, f, { squash: 2.2 } ).delay = delay;
			decals.add( 0, at, 1.6, 0.3, f, { r0: 0.2, delay } );

		}

		lights.flash( a.set( p.to.x, p.to.y + 1, p.to.z + 0.5 ), PAL_HOT[ f ], 70, 7, 0.22 );
		echo[ f ] = 0;

	}

	function landing( p, scale, pal ) {

		decals.add( 0, p.pos, 1.0 + scale * 1.6, 0.28 + scale * 0.12, 2, { r0: 0.15, intensity: 0.55 + scale * 0.3 } );
		if ( scale > 0.8 ) decals.add( 1, p.pos, 0.7 + scale * 0.7, 2.6, pal, { intensity: 0.7, hot: 0.5 } );

	}

	function slam( p, scale = 1 ) {

		// the ground breaks in the colour of whoever did the slamming
		const pal = 1 - ( p.f ?? 0 );
		decals.add( 0, p.pos, 3.5 * scale, 0.45, pal, { r0: 0.3 } );
		decals.add( 1, p.pos, 1.5 + scale * 0.9, 4, pal, { intensity: 1, hot: 1.3 } );
		a.set( p.pos.x, 0.5, p.pos.z + 0.4 );
		shapes.heat( a, 2.6 * scale, 0.3, 0.025 );
		lights.flash( a, PAL_HOT[ pal ], 90 * scale, 8, 0.3 );
		for ( let i = 0; i < 10; i ++ ) {

			b.set( rnd( 7 ), 2 + Math.random() * 6, rnd( 3 ) );
			shapes.shard( a, b, 0.05, 0.3 + Math.random() * 0.25, pal );

		}

	}

	function powerup( p ) {

		const f = p.f;
		a.set( p.pos.x, p.pos.y + 1.0, p.pos.z );
		shapes.core( a, 2.0, 0.085, f, { intensity: 1.4, squash: 1.4 } );
		shapes.star( a, 2.1, 0.26, f, { spikes: 18, pull: - 0.3 } );
		shapes.ring( a, 3.0, 0.3, f, { thick: 0.09, pull: 0.4 } );
		shapes.heat( a, 4.5, 0.45, 0.04 );
		decals.add( 0, p.pos, 6, 0.55, f, { r0: 0.4 } );
		decals.add( 1, p.pos, 2.6, 4, f, { hot: 1.6 } );
		for ( let i = 0; i < 26; i ++ ) {

			const t = i / 26 * Math.PI * 2 + rnd( 0.1 );
			d.copy( view.right ).multiplyScalar( Math.cos( t ) ).addScaledVector( view.up, Math.sin( t ) );
			b.copy( a ).addScaledVector( d, 0.6 );
			shapes.needle( b, c.copy( d ).multiplyScalar( 10 + Math.random() * 8 ), 0.7 + Math.random(), 0.03, 0.26, f, { drag: 7 } );

		}

		if ( f === 0 ) for ( let i = 0; i < 7; i ++ ) {

			const x = rnd( 2.2 );
			bolts.add( a, b.set( p.pos.x + x, Math.random() < 0.6 ? 0.04 : 1 + Math.random() * 1.8, p.pos.z + rnd( 1 ) ), { pal: 0, width: 0.075, life: 0.12 + Math.random() * 0.18, branches: 2 } );

		}

		lights.flash( a, PAL_HOT[ f ], 240, 13, 0.55, { flicker: 0.35 } );

	}

	// ---- subscriptions --------------------------------------------------------------------------

	on( 'hit', ( p ) => impact( p.pos, p.dir, p.power, p.attacker, { counter: p.counter, kind: p.kind } ) );
	on( 'block', block );
	on( 'clash', clash );
	on( 'move:active', ( p ) => trails.start( p.f, p.limb, ctx.game?.state?.players?.[ p.f ]?.move?.kind ?? kindOf( p.move ), p.move ) );
	on( 'move:start', ( p ) => { moveKind[ p.move ] = p.kind; } );
	const moveKind = {};
	const kindOf = ( move ) => moveKind[ move ] ?? 'light';
	on( 'move:end', ( p ) => trails.end( p.f ) );

	on( 'projectile:spawn', ( e ) => projectiles.spawn( e.p ) );
	on( 'projectile:hit', ( e ) => {

		const p = e.p;
		a.copy( p.vel ).normalize();
		if ( e.blocked ) block( { pos: e.pos, dir: a, power: p.power, attacker: p.f, victim: 1 - p.f } );
		else impact( e.pos, a, Math.max( 0.55, p.power ), p.f, { kind: 'special' } );
		shapes.ring( e.pos, 1.8, 0.22, p.f, { normal: n.set( a.x, 0, 0.6 ), thick: 0.14 } );
		decals.add( 0, e.pos, 2.4, 0.35, p.f, { r0: 0.2 } );

	} );
	on( 'projectile:end', ( e ) => projectiles.remove( e.p ) );

	on( 'beam:charge', ( e ) => beams.charge( e.b ) );
	on( 'beam:start', ( e ) => beams.charge( e.b ) );
	on( 'beam:hit', ( e ) => beams.hitAt( e.b, e.victim ) );

	on( 'super:start', ( e ) => {

		beams.superStart( e.f );
		const v = ctx.fighters.views[ e.f ];
		v.getPoint( 'head', a );
		// the glint before the storm
		shapes.core( a, 1.1, 0.12, e.f, { squash: 0.12, intensity: 1.4, pull: 1 } );
		shapes.core( a, 0.55, 0.12, e.f, { ang: Math.PI / 2, squash: 0.14, intensity: 1.4, pull: 1.05 } );
		v.getPoint( 'chest', a );
		shapes.ring( a, 2.6, 0.3, e.f, { thick: 0.025, pull: 0.3 } );
		lights.flash( a, PAL_HOT[ e.f ], 120, 10, 0.45 );

	} );
	on( 'super:beat', ( e ) => {

		const v = ctx.fighters.views[ e.f ];
		if ( e.beat === 'slam' ) {

			const other = ctx.fighters.views[ 1 - e.f ];
			beams.erupt( other.root.position, e.f );

		} else if ( e.beat === 'launch' || e.beat === 'rush' ) {

			v.getPoint( 'chest', a );
			decals.add( 0, e.pos, 3.5, 0.4, e.f, { r0: 0.3 } );
			shapes.ring( a, 2.0, 0.25, e.f, { thick: 0.12 } );
			echo[ e.f ] = 0.55; echoTick[ e.f ] = 0;

		} else { v.getPoint( 'chest', a ); shapes.ring( a, 2.2, 0.3, e.f, { thick: 0.06 } ); }

	} );
	on( 'super:end', () => beams.superEnd() );

	on( 'charge:start', ( p ) => {

		charging[ p.f ] = 0.001;
		const v = ctx.fighters.views[ p.f ];
		decals.add( 1, v.root.position, 2.0, 5, p.f, { hot: 2.6, intensity: 0.85 } );

	} );
	on( 'charge:stop', ( p ) => { charging[ p.f ] = 0; chargeLight[ p.f ]?.remove(); chargeLight[ p.f ] = null; } );
	on( 'powerup', powerup );

	on( 'dash', ( p ) => dashFx( p ) );
	on( 'airdash', ( p ) => dashFx( p, 1.1 ) );
	on( 'backdash', ( p ) => dashFx( p, 0.75 ) );
	on( 'teleport', teleport );
	on( 'jump', ( p ) => landing( p, 0.35, p.f ) );
	on( 'land', ( p ) => landing( p, Math.min( 1, ( p.speed ?? 6 ) / 14 ), p.f ) );
	on( 'knockdown', ( p ) => slam( p, 0.9 ) );
	on( 'groundbounce', ( p ) => slam( p, 1.3 ) );
	on( 'slide', ( p ) => speedLines( p.f, p.pos, c.copy( p.dir ).normalize(), 5 ) );
	on( 'wallbounce', ( p ) => {

		a.copy( p.pos ); a.y += 1;
		impact( a, b.copy( p.dir ).normalize(), 0.7, 1 - p.f, { kind: 'heavy' } );
		shapes.ring( a, 2.2, 0.3, 1 - p.f, { normal: n.set( b.x, 0, 0.35 ), thick: 0.12 } );

	} );

	const clear = () => {

		charging[ 0 ] = charging[ 1 ] = 0; echo[ 0 ] = echo[ 1 ] = 0; chargeLight[ 0 ] = chargeLight[ 1 ] = null;
		api.clear();

	};

	engine.events.on( 'match:reset', clear );
	engine.events.on( 'round:start', clear );

	// ---- continuous states ----------------------------------------------------------------------

	return {

		impact,
		snapshot,

		update( dt ) {

			const views = ctx.fighters?.views;
			if ( ! views ) return;
			for ( let f = 0; f < 2; f ++ ) {

				const v = views[ f ], L = aura.level[ f ];

				if ( echo[ f ] > 0 ) {

					echo[ f ] -= dt; echoTick[ f ] -= dt;
					if ( echoTick[ f ] <= 0 ) { echoTick[ f ] = 0.05; snapshot( f, 0.8 ); }

				}

				// arcs crawling over a charged RAIKEN, loose flames off ENMA
				arcTick[ f ] -= dt;
				if ( L > 0.25 && arcTick[ f ] <= 0 ) {

					arcTick[ f ] = 0.2 - 0.16 * L + Math.random() * 0.05;
					v.getPoint( POINTS[ Math.random() * POINTS.length | 0 ], a );
					if ( f === 0 ) {

						if ( L > 0.7 && Math.random() < 0.4 ) b.set( a.x + rnd( 1.3 ), 0.03, a.z + rnd( 0.8 ) );
						else v.getPoint( POINTS[ Math.random() * POINTS.length | 0 ], b );
						if ( a.distanceToSquared( b ) < 0.04 ) b.y += 0.5;
						a.z += 0.14; b.z += 0.14;
						bolts.add( a, b, { pal: 0, width: 0.016 + 0.03 * L, life: 0.08 + 0.05 * Math.random(), jitter: 0.22, branches: L > 0.6 ? 2 : 0 } );

					} else if ( L > 0.45 ) {

						a.x += rnd( 0.2 ); a.z += 0.1;
						const s = shapes.add( SPRITE.TONGUE, a, 0.3 + Math.random() * 0.15, 1 );
						s.face = FACE.AXIS; s.vel.set( rnd( 0.8 ), 2.6 + Math.random() * 2.5 * L, 0 ); s.dir.copy( s.vel ); s.sx0 = 0.15 * L; s.sx1 = 0.3 * L; s.sy0 = 0.11 * L; s.sy1 = 0.05; s.pull = - 0.25;

					}

				}

				if ( charging[ f ] > 0 ) {

					charging[ f ] += dt;
					const t = Math.min( 1, charging[ f ] / 1.2 );
					a.copy( engine.fighterAura[ f ].pos );
					chargeLight[ f ] ??= lights.hold( a, PAL_HOT[ f ], 1, 9, { flicker: 0.35 } );
					chargeLight[ f ].pos.set( a.x, a.y + 0.6, a.z - 0.7 ); chargeLight[ f ].intensity = 3 + 8 * t;
					chargeTick[ f ] -= dt;
					if ( chargeTick[ f ] <= 0 ) {

						chargeTick[ f ] = 0.07;
						// lines of energy ripping upward around the body
						for ( let i = 0; i < 2; i ++ ) {

							b.set( v.root.position.x + rnd( 1.0 ), Math.random() * 0.9, v.root.position.z + rnd( 0.6 ) );
							shapes.needle( b, c.set( 0, 5 + Math.random() * 7, 0 ), 0.3 + Math.random() * 0.7 * t, 0.014, 0.22, f, { drag: 2, pull: 0 } );

						}

						if ( Math.random() < 0.3 ) decals.add( 0, v.root.position, 2.6, 0.35, f, { r0: 0.2, intensity: 0.5 } );
						if ( Math.random() < 0.5 * t ) shapes.shard( b.set( v.root.position.x + rnd( 1.2 ), 0.05, v.root.position.z + rnd( 0.7 ) ), c.set( 0, 3 + Math.random() * 3, 0 ), 0.03, 0.5, 2 );
						shapes.heat( a, 1.8, 0.2, 0.012 * t, false );

					}

				}

			}

		}

	};

}
