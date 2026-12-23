// Game events -> dirt.
import * as THREE from 'three/webgpu';

export function createReactions( engine, ctx, sim, fx ) {

	const on = ( type, fn ) => engine.events.on( type, ( p ) => { if ( engine.toggles.dirt || type === 'match:reset' ) fn( p ); } );
	const view = ( f ) => ctx.fighters?.views?.[ f ];
	const rootOf = ( f ) => view( f )?.root.position;
	const beams = new Set(), trails = new Map();
	const v = () => new THREE.Vector3();

	// dashes and slides keep carving for a moment, following the feet
	const trail = ( f, pos, dir, seconds, o ) => {

		const d = v().set( dir.x, 0, dir.z ).normalize();
		fx.scuff( v().copy( pos ).addScaledVector( d, - 0.15 ), v().copy( pos ).addScaledVector( d, 0.55 ), o );
		trails.set( f, { last: v().copy( pos ).addScaledVector( d, 0.55 ), t: seconds, o } );

	};

	on( 'dash', ( e ) => trail( e.f, e.pos, e.dir, 0.28, { width: 0.25, depth: 0.11, speed: 4.8, count: 2200 } ) );
	on( 'backdash', ( e ) => trail( e.f, e.pos, e.dir, 0.3, { width: 0.23, depth: 0.095, speed: 4.2, count: 1700 } ) );
	on( 'slide', ( e ) => trail( e.f, e.pos, e.dir, 0.4, { width: 0.32, depth: 0.11, speed: 4.4, count: 1600 } ) );

	on( 'footstep', ( e ) => fx.footprint( e.pos, view( e.f )?.facing ?? 1, Math.min( 1, ( e.speed ?? 3 ) / 9 ) ) );
	on( 'jump', ( e ) => { if ( e.pos.y < 0.3 ) fx.footprint( e.pos, 1, 0.8 ); } );
	on( 'land', ( e ) => fx.land( e.pos, e.speed ?? 5 ) );
	on( 'teleport', ( e ) => { if ( e.to.y < 0.5 ) fx.land( e.to, 4 ); if ( e.from.y < 0.5 ) fx.land( e.from, 3 ); } );

	on( 'hit', ( e ) => {

		const root = rootOf( e.victim );
		if ( e.kind === 'super' || ( e.power ?? 0 ) < 0.5 || ! root || root.y > 0.6 ) return;
		fx.dent( root, { radius: 0.45 + e.power * 0.35, depth: 0.05 + e.power * 0.045, speed: 2.4 + e.power * 1.5, dir: e.dir } );

	} );
	const bounce = ( e ) => {

		const speed = e.speed ?? 12;
		if ( speed > 18 ) fx.slam( e.pos );
		else fx.crater( e.pos, { radius: Math.min( 1.8, 1.05 + speed * 0.045 ), depth: 0.19, speed: 4.2 + Math.min( 1.4, speed * 0.08 ) } );

	};

	on( 'knockdown', bounce );
	on( 'groundbounce', bounce );
	on( 'wallbounce', ( e ) => { if ( e.pos.y < 1.8 ) fx.dent( e.pos, { radius: 0.65, speed: 3.2, dir: e.dir?.clone().negate() } ); } );

	on( 'super:beat', ( e ) => {

		if ( e.beat !== 'slam' && e.beat !== 'finish' ) return;
		// the hole belongs under whoever is being driven into the ground
		const other = rootOf( 1 - e.f );
		const pos = other && Math.abs( other.x - e.pos.x ) < 4 ? other : e.pos;
		fx.slam( pos );

	} );

	on( 'projectile:hit', ( e ) => { if ( e.pos.y < 2.0 ) fx.dent( e.pos, { radius: 0.62, depth: 0.09, speed: 3.6, heat: 0.45 } ); } );
	on( 'clash', ( e ) => { if ( e.pos.y < 2.0 ) fx.blast( e.pos, { radius: 0.9, strength: ( e.hold ? 1.4 : 4.5 ) * ( e.power ?? 1 ) } ); } );

	on( 'charge:start', ( e ) => { const r = rootOf( e.f ); if ( r ) fx.levitate( 'charge' + e.f, () => rootOf( e.f ) ); } );
	on( 'charge:stop', ( e ) => fx.stop( 'charge' + e.f ) );
	on( 'super:end', ( e ) => fx.stop( 'charge' + e.f ) );
	on( 'powerup', ( e ) => { fx.stop( 'charge' + e.f ); fx.powerup( e.pos ); } );

	on( 'beam:start', ( e ) => beams.add( e.b ) );
	on( 'beam:end', ( e ) => beams.delete( e.b ) );

	on( 'match:reset', () => { beams.clear(); trails.clear(); fx.reset(); sim.reset(); } );

	const a = v(), b = v();
	return {
		update( dt ) {

			for ( const beam of beams ) {

				if ( beam.phase !== 'fire' ) { if ( beam.phase === 'end' ) beams.delete( beam ); continue; }
				// only a beam that runs low enough scorches the ground
				if ( beam.origin.y > 2.4 || beam.length < 1 ) continue;
				a.copy( beam.origin ).addScaledVector( beam.dir, 0.5 );
				b.copy( beam.origin ).addScaledVector( beam.dir, beam.length );
				const ultimate = beam.kind === 'ultimate';
				fx.trench( a, b, { radius: Math.max( 0.42, beam.radius * 1.2 ), depth: ultimate ? 0.45 : 0.3, limit: ultimate ? 0.45 : 0.32, dt, throwSpeed: ultimate ? 5.2 : 4.4 } );

			}

			for ( const [ f, t ] of trails ) {

				const p = rootOf( f );
				t.t -= dt;
				if ( ! p || t.t <= 0 ) { trails.delete( f ); continue; }
				const moved = Math.hypot( p.x - t.last.x, p.z - t.last.z );
				if ( p.y < 0.25 && moved > 0.45 && moved < 3 ) {

					fx.scuff( t.last, p, { ...t.o, count: t.o.count * 0.5 } );
					t.last.copy( p );

				}

			}

		}
	};

}
