// Gameplay events -> particle effects.
import * as THREE from 'three/webgpu';
import { SHAPE, TYPE, COLOR, V } from './effects.js';

const UP = new THREE.Vector3( 0, 1, 0 );

export function bindReactions( engine, ctx, fx ) {

	const ev = engine.events, { DUST, DUST_PALE, DUST_DARK, HELL_SMOKE } = fx.colors;
	const p = new THREE.Vector3(), q = new THREE.Vector3(), d = new THREE.Vector3();
	const charging = [ null, null ], trails = [], dashes = [ null, null ];
	const beams = new Map();

	const view = ( f ) => ctx.fighters?.views[ f ];
	const tint = ( f ) => ( f === 1 ? COLOR.ENMA : COLOR.RAIKEN );
	const ground = ( pos, y = 0.14 ) => new THREE.Vector3( pos.x, y, pos.z );

	/** Point between the hands (or the chest when a module has none). */
	function hands( f, out ) {

		const v = view( f );
		if ( ! v ) return out.set( 0, 1, 0 );
		v.getPoint( 'handL', out ); v.getPoint( 'handR', q );
		return out.add( q ).multiplyScalar( 0.5 );

	}

	// ---- contact --------------------------------------------------------------------------------
	ev.on( 'hit', ( e ) => {

		const power = e.power ?? 0.4, dir = d.copy( e.dir ?? UP ).normalize(), color = tint( e.attacker );
		fx.sparkCone( e.pos, dir, { count: 40 + power * power * 620, speed: 7 + power * 13, spread: 0.3 + power * 0.12, tint: COLOR.HOT, size: 0.006 + power * 0.005 } );
		fx.sparkCone( e.pos, dir, { count: 14 + power * 120, speed: 6 + power * 9, spread: 0.55, tint: color, life: 0.35 } );
		fx.sparkCone( e.pos, q.copy( dir ).negate(), { count: 6 + power * 40, speed: 5 + power * 5, spread: 0.8, life: 0.3 } );
		if ( power > 0.3 ) fx.puff( e.pos, { dir, spread: 0.45, count: 2 + power * 6, speed: 2 + power * 4, size: 0.14 + power * 0.22, life: 0.6, color: DUST_PALE, density: 0.55, buoy: 0.4 } );
		if ( power >= 0.55 ) {

			fx.flakes( e.pos, dir, { count: 10 + power * 24, speed: 6 + power * 5 } );
			fx.embers( e.pos, { count: 30 + power * 60, speed: 4, radius: 0.15, tint: color } );
			if ( e.pos.y < 2.2 ) fx.dustRing( ground( e.pos ), { radius: 0.35, speed: 3 + power * 6, size: 0.22 + power * 0.18, count: 14 + power * 22, life: 1.0, density: 0.8 } );

		}
		fx.push( e.pos, 1.5 + power * 2.5, 3 + power * 7, q.copy( dir ).multiplyScalar( power * 4 ) );

	} );

	ev.on( 'block', ( e ) => {

		// flat, wide fan of blue-white sparks standing across the blow
		// the fan's plane leans toward the camera, so it reads as a wide ellipse and not as a line
		const lean = q.set( Math.sign( e.dir?.x || 1 ) * 0.62, 0.05, 0.75 ).normalize();
		fx.sparks( { pos: e.pos, dir: lean, shape: SHAPE.FAN, spread: 0.25, radius: 0.06, count: 90 + ( e.power ?? 0.4 ) * 260, speed: [ 3, 12 ], life: [ 0.12, 0.42 ], size: [ 0.0065 ], type: TYPE.SPARK, tint: COLOR.BLOCK, upBias: 0.4 } );
		fx.puff( ground( e.pos ), { count: 6, speed: 1.8, size: 0.25, life: 0.7, density: 0.7, upBias: 0.3 } );
		fx.push( e.pos, 1.8, 4 );

	} );

	ev.on( 'clash', ( e ) => {

		const power = e.power ?? 0.8;
		if ( e.hold ) { fx.sparks( { pos: e.pos, spread: 1, count: 240, radius: 0.08, speed: [ 3, 12 ], life: [ 0.15, 0.5 ], size: [ 0.008 ], type: TYPE.SPARK, tint: COLOR.HOT } ); fx.push( e.pos, 2.5, 4 ); return; }
		fx.sparks( { pos: e.pos, spread: 1, count: 500 + power * 500, radius: 0.08, speed: [ 4, 17 ], life: [ 0.18, 0.75 ], size: [ 0.008 ], type: TYPE.SPARK, tint: COLOR.HOT } );
		fx.sparkCone( e.pos, UP, { count: 120, spread: 1, speed: 9, tint: COLOR.BLOCK } );
		fx.flakes( e.pos, UP, { count: 30 } );
		fx.dustRing( ground( e.pos ), { radius: 0.4, speed: 7 + power * 3, size: 0.45, count: 44, life: 1.4 } );
		fx.push( e.pos, 4, 10 );

	} );

	// ---- motion ---------------------------------------------------------------------------------
	const dashStart = ( e, back ) => {

		const sign = ( e.dir?.x ?? 1 ) >= 0 ? 1 : - 1, travel = back ? - sign * ( view( e.f )?.facing ?? sign ) : sign;
		fx.puff( ground( e.pos, 0.18 ), { dir: d.set( - travel, 0.35, 0 ), spread: 0.55, count: 12, speed: 3.4, size: 0.42, life: 1.0, density: 0.85 } );
		fx.sparks( { pos: ground( e.pos, 0.05 ), dir: d, spread: 0.5, count: 24, speed: [ 1, 5 ], life: [ 0.3, 0.9 ], size: [ 0.006 ], type: TYPE.EMBER, tint: COLOR.HOT } );
		dashes[ e.f ] = { t: 0, last: new THREE.Vector3().copy( e.pos ) };

	};

	ev.on( 'dash', ( e ) => dashStart( e, false ) );
	ev.on( 'backdash', ( e ) => dashStart( e, true ) );
	ev.on( 'airdash', ( e ) => { fx.puff( e.pos, { dir: d.copy( e.dir ?? UP ).negate(), spread: 0.5, count: 6, speed: 3, size: 0.3, life: 0.5, density: 0.45, color: DUST_PALE, variant: V.WISP } ); fx.push( e.pos, 1.6, 4 ); } );
	ev.on( 'footstep', ( e ) => fx.puff( ground( e.pos, 0.09 ), { count: 4, speed: 1.1, size: 0.2 + Math.min( 0.12, ( e.speed ?? 4 ) * 0.008 ), life: 0.75, density: 0.75, upBias: 0.15 } ) );
	ev.on( 'jump', ( e ) => fx.dustRing( ground( e.pos ), { radius: 0.25, speed: 3.4, size: 0.24, count: 18, life: 0.9, density: 0.85 } ) );

	const impact = ( e, gain ) => {

		const s = Math.min( 1.4, ( e.speed ?? 6 ) / 14 ) * gain;
		fx.dustRing( ground( e.pos ), { radius: 0.2 + s * 0.35, speed: 2.5 + s * 9, size: 0.2 + s * 0.4, count: 16 + s * 44, life: 0.9 + s * 0.7 } );
		if ( s > 0.55 ) {

			fx.puff( ground( e.pos, 0.3 ), { count: 6 + s * 10, speed: 2 + s * 3, size: 0.3 + s * 0.4, life: 1.6, color: DUST_DARK, upBias: s * 2 } );
			fx.embers( ground( e.pos ), { count: 30 * s, speed: 4, radius: 0.5 } );

		}

	};

	ev.on( 'land', ( e ) => impact( e, 0.75 ) );
	ev.on( 'knockdown', ( e ) => impact( e, 1.05 ) );
	ev.on( 'groundbounce', ( e ) => impact( e, 1.1 ) );
	ev.on( 'wallbounce', ( e ) => { fx.puff( e.pos, { count: 16, speed: 4, size: 0.5, life: 1.3 } ); fx.sparkCone( e.pos, e.dir ?? UP, { count: 120, spread: 0.8 } ); } );
	ev.on( 'slide', ( e ) => fx.puff( ground( e.pos ), { dir: d.set( - Math.sign( e.dir?.x ?? 1 ), 0.5, 0 ), spread: 0.5, count: 7, speed: 3, size: 0.32, life: 0.9 } ) );
	ev.on( 'teleport', ( e ) => {

		for ( const at of [ e.from, e.to ] ) {

			p.copy( at ).setY( at.y + 1 );
			fx.puff( p, { count: 7, speed: 1.6, size: 0.36, life: 0.55, density: 0.55, color: e.f === 1 ? HELL_SMOKE : DUST_PALE, radius: 0.3, variant: V.WISP } );
			fx.sparks( { pos: p, spread: 1, count: 70, radius: 0.35, speed: [ 1, 5 ], life: [ 0.2, 0.55 ], size: [ 0.007 ], type: TYPE.SPARK, tint: tint( e.f ) } );
			fx.dustRing( ground( at ), { radius: 0.2, speed: 3, size: 0.2, count: 14, life: 0.7, density: 0.7 } );

		}

	} );

	// ---- energy ---------------------------------------------------------------------------------
	ev.on( 'charge:start', ( e ) => { charging[ e.f ] = { t: 0, pulse: 0, acc: {} }; } );
	ev.on( 'charge:stop', ( e ) => {

		if ( ! charging[ e.f ] ) return;
		charging[ e.f ] = null;
		release( e.f, 0.7 );

	} );

	function release( f, power ) {

		hands( f, p );
		fx.sparks( { pos: p, spread: 1, count: 130 + power * 260, radius: 0.12, speed: [ 4, 8 + power * 8 ], life: [ 0.2, 0.6 ], size: [ 0.008 ], type: TYPE.SPARK, tint: tint( f ) } );
		if ( f === 1 ) fx.puff( p, { count: 6, speed: 2.5, size: 0.4, life: 1.1, color: HELL_SMOKE, density: 0.8, spread: 1 } );

	}

	ev.on( 'powerup', ( e ) => {

		const at = ground( e.pos );
		fx.dustRing( at, { radius: 0.6, speed: 13, size: 0.46, count: 54, life: 1.6, density: 0.85 } );
		fx.dustRing( at, { radius: 0.3, speed: 5, size: 0.25, count: 18, life: 1.2, density: 0.6 } );
		fx.embers( at, { count: 220, speed: 7, radius: 0.9, tint: tint( e.f ), upBias: 2.5 } );
		fx.sparkCone( p.copy( at ).setY( 0.9 ), UP, { count: 190, spread: 0.85, speed: 13, tint: tint( e.f ), life: 0.6 } );
		fx.push( p, 6, 12 );

	} );

	// ---- projectiles ----------------------------------------------------------------------------
	ev.on( 'projectile:spawn', ( e ) => { trails.push( { p: e.p, last: new THREE.Vector3().copy( e.p.pos ), acc: 0 } ); release( e.p.f, 0.2 ); } );
	ev.on( 'projectile:hit', ( e ) => fx.explosion( e.pos, 0.3 + ( e.p.power ?? 0.5 ) * ( e.blocked ? 0.2 : 0.6 ), e.p.f === 1 ? 2 : 1 ) );

	// ---- beams ----------------------------------------------------------------------------------
	ev.on( 'beam:charge', ( e ) => { beams.set( e.b.id, { b: e.b, hit: null, charge: 0, acc: {} } ); } );
	ev.on( 'beam:start', ( e ) => {

		const o = beams.get( e.b.id ) ?? { b: e.b, hit: null, acc: {} };
		beams.set( e.b.id, o );
		release( e.b.f, 1 );
		fx.dustRing( ground( e.b.origin ), { radius: 0.5, speed: 9, size: 0.5, count: 40, life: 1.4 } );
		fx.push( e.b.origin, 5, 10 );

	} );
	ev.on( 'beam:hit', ( e ) => {

		const o = beams.get( e.b.id );
		if ( o ) o.hit = new THREE.Vector3().copy( e.pos );
		fx.explosion( e.pos, 1, e.b.f === 1 ? 2 : 1 );

	} );
	ev.on( 'beam:end', ( e ) => {

		const o = beams.get( e.b.id );
		if ( o?.hit ) fx.explosion( o.hit, 0.8, 0 );
		beams.delete( e.b.id );

	} );

	// ---- supers ---------------------------------------------------------------------------------
	ev.on( 'super:start', ( e ) => { fx.dustRing( ground( view( e.f )?.root.position ?? p.set( 0, 0, 0 ) ), { radius: 0.4, speed: 5, size: 0.35, count: 30, life: 1.6, density: 0.8 } ); } );
	ev.on( 'super:beat', ( e ) => {

		const tintId = e.f === 1 ? 2 : 1;
		if ( e.beat === 'slam' || e.beat === 'finish' ) {

			const victim = view( 1 - e.f )?.root.position ?? e.pos;
			fx.column( ground( victim, 0.2 ), { power: 1.15, duration: 1.5, tint: tintId } );

		} else if ( e.beat === 'launch' ) {

			fx.dustRing( ground( e.pos ), { radius: 0.4, speed: 10, size: 0.45, count: 50, life: 1.5 } );
			fx.embers( ground( e.pos ), { count: 120, speed: 6, radius: 0.6, tint: tint( e.f ), upBias: 3 } );

		}

	} );

	ev.on( 'match:reset', () => ctx.particles?.reset() );
	fx.onClear = () => {

		charging[ 0 ] = charging[ 1 ] = null;
		dashes[ 0 ] = dashes[ 1 ] = null;
		trails.length = 0;
		beams.clear();

	};

	// ---- continuous emitters --------------------------------------------------------------------
	const take = ( acc, key, rate, dt ) => { const v = ( acc[ key ] ?? 0 ) + rate * dt; const n = Math.floor( v ); acc[ key ] = v - n; return n; };

	fx.onUpdate = ( dt ) => {

		// motes home in on the hands even after the charge ends
		for ( let f = 0; f < 2; f ++ ) if ( view( f ) ) fx.attractor( f, hands( f, p ), 1 );

		for ( let f = 0; f < 2; f ++ ) {

			const c = charging[ f ];
			if ( c && view( f ) ) {

				c.t += dt; c.pulse -= dt;
				const root = view( f ).root.position, k = Math.min( 1, c.t * 1.4 );
				hands( f, p );
				fx.sparks( { pos: p, shape: SHAPE.SHELL, radius: 1.8, count: take( c.acc, 'mote', 260 * k + 40, dt ), type: TYPE.MOTE | ( f << 8 ), tint: tint( f ), speed: [ 0.8, 2.6 ], life: [ 0.5, 1.0 ], size: [ f === 1 ? 0.016 : 0.01 ] } );
				fx.smoke( { pos: ground( root, 0.14 ), shape: SHAPE.SPIRAL, radius: 1.8, count: take( c.acc, 'spiral', 52 * k, dt ), speed: [ 3.6, 5 ], life: [ 0.7, 1.2 ], size: [ 0.14, 0.4 ], drag: 1.1, buoy: 0.8, variant: V.WISP, color: DUST_PALE, density: 1.2, upBias: 0.6 } );
				fx.embers( ground( root, 0.05 ), { count: take( c.acc, 'ember', 50 * k, dt ), speed: 1.2, radius: 1.0, tint: tint( f ), upBias: 1.8 } );
				if ( f === 1 ) fx.smoke( { pos: p, dir: UP, spread: 0.5, radius: 0.12, count: take( c.acc, 'soot', 12 * k, dt ), speed: [ 0.4, 1.2 ], life: [ 0.5, 1.0 ], size: [ 0.1, 0.3 ], drag: 2, buoy: 1.4, variant: V.WISP, color: HELL_SMOKE, density: 0.85, heat: 0 } );
				if ( c.pulse <= 0 ) {

					c.pulse = 0.34;
					fx.dustRing( ground( root ), { radius: 0.45, speed: 4 + k * 3, size: 0.2 + k * 0.08, count: 22, life: 0.85, density: 0.75 } );

				}

			}

			const ds = dashes[ f ];
			if ( ds && view( f ) ) {

				ds.t += dt;
				const root = view( f ).root.position, moved = Math.hypot( root.x - ds.last.x, root.z - ds.last.z );
				if ( ds.t > 0.32 || root.y > 0.5 ) dashes[ f ] = null;
				else if ( moved > 0.22 && moved < 4 ) {

					const n = Math.min( 8, Math.floor( moved / 0.22 ) ), sign = Math.sign( root.x - ds.last.x ) || 1;
					// low trail that rolls backwards and rises
					fx.smoke( { pos: ground( ds.last, 0.14 ), line: d.set( root.x - ds.last.x, 0, root.z - ds.last.z ), shape: SHAPE.LINE, radius: 0.1, dir: q.set( - sign, 0.45, 0 ), spread: 0.25, count: n * 3, speed: [ 0.5, 3 ], life: [ 0.7, 1.4 ], size: [ 0.18, 0.56 ], drag: 3, buoy: 0.75, variant: V.ROLL, color: DUST, density: 0.95 } );
					ds.last.copy( root );
					fx.push( p.copy( root ).setY( 0.8 ), 1.6, 3, q.set( sign * 3, 0, 0 ) );

				}

			}

		}

		for ( let i = trails.length - 1; i >= 0; i -- ) {

			const t = trails[ i ], pos = t.p.pos;
			if ( ! t.p.alive ) { trails.splice( i, 1 ); continue; }
			const moved = pos.distanceTo( t.last );
			if ( moved < 0.05 || moved > 4 ) { if ( moved > 4 ) t.last.copy( pos ); continue; }
			t.acc += moved;
			const n = Math.floor( t.acc / 0.11 );
			t.acc -= n * 0.11;
			d.copy( pos ).sub( t.last );
			const enma = t.p.f === 1;
			fx.smoke( { pos: t.last, line: d, shape: SHAPE.LINE, radius: 0.03, spread: 1, count: n, speed: [ 0.05, 0.4 ], life: [ 0.2, 0.45 ], size: [ 0.05, 0.16 ], drag: 2, buoy: 0.5, variant: V.PUFF, color: enma ? HELL_SMOKE : fx.colors.STORM_SMOKE, density: enma ? 0.65 : 0.3, heat: enma ? 0.25 : 0, glow: enma ? 2 : 1 } );
			fx.sparks( { pos: t.last, line: d, shape: SHAPE.LINE, radius: t.p.radius ?? 0.2, spread: 1, count: n * 3, speed: [ 0.3, 2.4 ], life: [ 0.15, 0.5 ], size: [ 0.0065 ], type: enma ? TYPE.EMBER : TYPE.SPARK, tint: tint( t.p.f ) } );
			fx.push( pos, 1.2, 2 );
			t.last.copy( pos );

		}

		for ( const o of beams.values() ) {

			const b = o.b;
			if ( b.phase === 'charge' && view( b.f ) ) {

				hands( b.f, p );
				fx.sparks( { pos: p, shape: SHAPE.SHELL, radius: 2.1, count: take( o.acc, 'mote', 320, dt ), type: TYPE.MOTE | ( b.f << 8 ), tint: tint( b.f ), speed: [ 1, 3 ], life: [ 0.45, 0.9 ], size: [ 0.008 ] } );
				fx.smoke( { pos: ground( view( b.f ).root.position, 0.14 ), shape: SHAPE.SPIRAL, radius: 1.5, count: take( o.acc, 'spiral', 26, dt ), speed: [ 2.4, 4 ], life: [ 0.6, 1 ], size: [ 0.1, 0.26 ], drag: 1.7, buoy: 0.5, variant: V.WISP, color: DUST_PALE, density: 0.8, upBias: 0.5 } );

			} else if ( b.phase === 'fire' && b.length > 0.5 ) {

				const len = b.length, dir = b.dir;
				const end = o.hit ?? p.copy( b.origin ).addScaledVector( dir, len );
				const reach = o.hit ? Math.min( len, o.hit.distanceTo( b.origin ) ) : len;
				d.copy( dir ).multiplyScalar( reach ); d.y = 0;
				// dust walls torn up along both sides of the path
				for ( const side of [ - 1, 1 ] ) {

					const from = ground( b.origin, 0.15 );
					from.z += side * ( 0.45 + b.radius );
					// the wall behind the beam towers, the near one stays low so the fighters read
					fx.smoke( { pos: from, line: d, shape: SHAPE.LINE, radius: 0.12, dir: q.set( dir.x * 0.35, side > 0 ? 0.4 : 0.85, side * 0.6 ), spread: 0.22, count: take( o.acc, 'wall' + side, reach * ( side > 0 ? 3.5 : 6 ), dt ), speed: [ 1.5, side > 0 ? 3.5 : 6 ], life: [ 0.7, 1.4 ], size: [ 0.14, side > 0 ? 0.24 : 0.55 ], drag: 3, buoy: 0.35, variant: V.PUFF, color: DUST, density: side > 0 ? 0.55 : 0.85 } );

				}

				fx.sparks( { pos: b.origin, line: q.copy( dir ).multiplyScalar( reach ), shape: SHAPE.LINE, radius: b.radius * 0.9, dir, spread: 0.45, count: take( o.acc, 'ember', 420, dt ), speed: [ 2, 9 ], life: [ 0.4, 1.3 ], size: [ 0.01 ], type: TYPE.EMBER, tint: tint( b.f ) } );
				fx.sparks( { pos: end, dir: q.copy( dir ).negate(), spread: 0.85, radius: 0.2, count: take( o.acc, 'spray', 320, dt ), speed: [ 2, 16 ], life: [ 0.15, 0.8 ], size: [ 0.007 ], type: TYPE.SPARK, tint: tint( b.f ) } );
				fx.smoke( { pos: end, dir: UP, spread: 0.9, radius: 0.35, count: take( o.acc, 'boom', 10, dt ), speed: [ 1, 3.2 ], life: [ 0.45, 0.95 ], size: [ 0.2, 0.52 ], drag: 3.5, buoy: 0.9, variant: V.BALL, color: b.f === 1 ? HELL_SMOKE : fx.colors.STORM_SMOKE, density: 0.85, heat: 1.1, glow: b.f === 1 ? 2 : 1 } );
				fx.push( end, 3, 4 );

			}

		}

	};

}
