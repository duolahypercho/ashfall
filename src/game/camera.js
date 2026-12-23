// Camera director: a spring-framed fight camera, trauma shake and zoom punch, and hard-cut shots for supers, ultimates, intro, KO and victory.
import * as THREE from 'three/webgpu';
import { clamp } from './constants.js';
import { T as CUE } from './ultimate.js';

const lerp = ( a, b, t ) => a + ( b - a ) * t;
const smooth = ( t ) => { t = clamp( t, 0, 1 ); return t * t * ( 3 - 2 * t ); };
const out3 = ( t ) => 1 - Math.pow( 1 - clamp( t, 0, 1 ), 3 );

/** Exact critically damped step: never overshoots and is stable for any dt. */
class Spring {

	constructor( w ) { this.w = w; this.x = 0; this.v = 0; }
	snap( x ) { this.x = x; this.v = 0; }
	step( goal, dt ) {

		const w = this.w, e = Math.exp( - w * dt ), d = this.x - goal, k = ( this.v + w * d ) * dt;
		this.x = goal + ( d + k ) * e;
		this.v = ( this.v - w * k ) * e;
		return this.x;

	}

}

export class Director {

	constructor( engine, sim ) {

		this.engine = engine; this.sim = sim; this.cam = engine.camera;
		this.sx = new Spring( 9 ); this.sy = new Spring( 7 ); this.st = new Spring( 8 ); this.sd = new Spring( 5.5 );
		this.pos = new THREE.Vector3(); this.tgt = new THREE.Vector3(); this.tmp = new THREE.Vector3(); this.fov = 34; this.roll = 0;
		this.trauma = 0; this.punch = 0; this.time = 0;
		this.title = true; this.aside = 1;
		this.shot = null; this.shotId = null; this.fresh = true;
		const ev = engine.events;
		ev.on( 'shake', ( e ) => { this.trauma = Math.min( 1, Math.max( this.trauma, e.amp * 0.7 ) + e.amp * 0.12 ); } );
		ev.on( 'hit', ( e ) => { if ( e.power >= 0.55 ) this.punch = Math.max( this.punch, ( e.power - 0.4 ) * 1.3 ); } );
		ev.on( 'super:start', ( e ) => { if ( e.tier === 1 ) this.superCharge( e.f ); else this.stopShot(); } );
		ev.on( 'super:beat', ( e ) => { if ( e.beat === 'beam' && this.shot?.kind === 'charge' ) this.superFire( e.f ); } );
		ev.on( 'super:end', ( e ) => { if ( ( this.shot?.kind === 'charge' || this.shot?.kind === 'fire' ) && this.shot.f === e.f ) this.stopShot(); } );

	}

	announceCut() {

		this.engine.resetHistory = true;
		this.engine.events.emit( 'camera:cut', {} );

	}

	/** shot: { kind, dur, at( t ) } where at() fills this.pos / this.tgt and sets fov and roll. */
	play( kind, dur, at, f = - 1 ) {

		this.shot = { kind, dur, at, t: 0, f };
		this.announceCut();

	}

	stopShot() {

		if ( ! this.shot ) return;
		this.shot = null;
		this.fresh = true;
		this.announceCut();

	}

	face( i ) { const f = this.sim.fighters[ i ]; return { x: f.x, y: f.y, d: f.facing, h: f.c.height }; }

	superCharge( i ) {

		this.play( 'charge', 3, ( t ) => {

			// aim below the real head: someone standing in a crater would otherwise sink behind the banner
			const f = this.face( i ), k = out3( t / 1.1 ), aim = this.headOf( this.sim.fighters[ i ] ).y - 0.2, y = aim - f.h * 0.74;
			this.pos.set( f.x + f.d * lerp( 2.0, 1.25, k ), Math.max( 0.3, y + lerp( 0.75, 1.15, k ) ), lerp( 2.7, 1.9, k ) );
			this.tgt.set( f.x + f.d * 0.22, aim, 0 );
			this.fov = lerp( 34, 29, k ); this.roll = - f.d * 0.07;

		}, i );

	}

	superFire( i ) {

		this.play( 'fire', 0.8, ( t ) => {

			const f = this.face( i ), k = out3( t / 0.8 );
			this.pos.set( f.x - f.d * lerp( 2.4, 3.1, k ), f.y + lerp( 1.5, 1.75, k ), lerp( 3.4, 4.3, k ) );
			this.tgt.set( f.x + f.d * 2.6, f.y + 1.1, 0 );
			this.fov = 40; this.roll = f.d * 0.05;

		}, i );

	}

	intro() {

		this.play( 'intro', 3.4, ( t ) => {

			if ( t < 1.5 ) {

				const k = smooth( t / 1.5 ), a = lerp( - 0.95, - 0.12, k ), r = lerp( 17, 6.2, k );
				this.pos.set( Math.sin( a ) * r, lerp( 6.5, 1.3, k ), Math.cos( a ) * r );
				this.tgt.set( 0, lerp( 0.6, 1.1, k ), 0 );
				this.fov = lerp( 42, 34, k ); this.roll = 0;

			} else {

				const i = t < 2.45 ? 0 : 1, f = this.face( i ), k = ( t - ( i ? 2.45 : 1.5 ) ) / 0.95;
				this.pos.set( f.x + f.d * lerp( 1.7, 1.45, k ), lerp( 1.25, 1.4, k ), lerp( 2.1, 1.85, k ) );
				this.tgt.set( f.x, f.h * 0.77, 0 );
				this.fov = 31; this.roll = ( i ? 1 : - 1 ) * 0.04;
				if ( this.shotId !== i ) { this.shotId = i; this.announceCut(); }

			}

		} );
		this.shotId = null;

	}

	ko( victim ) {

		const side = this.sim.fighters[ victim ].facing;
		this.play( 'ko', 2.6, ( t ) => {

			const f = this.sim.fighters[ victim ], k = out3( t / 2.6 );
			// low, from the side the blow came from, so the victim flies toward the lens and past it
			this.pos.set( f.x + side * lerp( 2.6, 1.2, k ) - side * 0.6, lerp( 0.42, 0.9, k ), lerp( 3.4, 4.0, k ) + f.y * 0.7 );
			this.tgt.set( f.x, f.y * 0.95 + lerp( 1.0, 0.65, k ), 0 );
			this.fov = lerp( 30, 36, k ); this.roll = side * lerp( 0.14, 0.05, k );

		} );

	}

	win( i ) {

		this.play( 'win', 1e9, ( t ) => {

			const f = this.face( i ), k = out3( t / 3 );
			this.pos.set( f.x + f.d * lerp( 2.3, 1.4, k ), lerp( 0.65, 1.05, k ), lerp( 3.8, 3.1, k ) );
			this.tgt.set( f.x - f.d * 0.12, f.h * 0.66, 0 );
			this.fov = 31; this.roll = - f.d * 0.04;

		} );

	}

	headOf( f ) { return f.view.getPoint( 'head', this.tmp ); }

	/** The ultimate is cut like a short film. Shots follow the choreography's own clock, so hitstop holds them too. */
	cineShot( c ) {

		const a = c.a, v = c.v, d = c.dir, t = c.t, m = ( a.x + v.x ) / 2, P = this.pos, T = this.tgt, raiken = a.i === 0;
		let id, from, fov = 34, roll = 0;
		const k = ( s, len ) => clamp( ( t - s ) / len, 0, 1 );
		if ( t < CUE.eyes ) {

			id = 'orbit'; const u = smooth( k( 0, CUE.eyes ) ), an = lerp( 1.25, 0.45, u ), r = lerp( 4.6, 3.4, u );
			P.set( a.x + d * Math.sin( an ) * r, lerp( 0.35, 0.8, u ), Math.cos( an ) * r ); T.set( a.x, 1.08, 0 ); fov = 34; roll = - d * 0.06;

		} else if ( t < CUE.rush ) {

			id = 'eyes'; const u = out3( k( CUE.eyes, CUE.rush - CUE.eyes ) );
			const h = this.headOf( a );
			P.set( h.x + d * lerp( 1.35, 1.0, u ), h.y - 0.08, lerp( 1.5, 1.18, u ) ); T.set( h.x + d * 0.02, h.y - 0.04, 0 ); fov = 30; roll = d * 0.1;

		} else if ( t < CUE.arrive ) {

			id = 'rush';
			P.set( a.x - d * 2.1, 1.45, 2.7 ); T.set( a.x + d * 1.4, 1.05, 0 ); fov = 44; roll = - d * 0.08;

		} else if ( t < CUE.arrive + 30 ) {

			id = 'flurryA'; const u = k( CUE.arrive, 30 );
			P.set( m - d * 0.5, 1.15, lerp( 3.9, 3.4, u ) ); T.set( m, 1.15, 0 ); fov = 34; roll = d * 0.05;

		} else if ( t < CUE.arrive + 57 ) {

			id = 'flurryB'; const u = k( CUE.arrive + 30, 27 );
			P.set( v.x + d * lerp( 2.3, 1.8, u ), 0.45, lerp( 2.7, 2.4, u ) ); T.set( m, 1.25, 0 ); fov = 40; roll = - d * 0.13;

		} else if ( t < CUE.launch ) {

			id = 'flurryC'; const u = k( CUE.arrive + 57, 27 );
			P.set( a.x - d * lerp( 1.9, 1.4, u ), 2.05, lerp( 2.8, 2.4, u ) ); T.set( v.x, 1.05, 0 ); fov = 36; roll = d * 0.08;

		} else if ( t < CUE.finisher ) {

			id = 'launch';
			P.set( m - d * 1.5, 0.3, 3.9 ); T.set( v.x, 0.9 + v.y * 0.72, 0 ); fov = 44; roll = - d * 0.09;

		} else if ( raiken ) {

			const F = CUE.finisher, fire = F + CUE.aim, end = fire + CUE.fire;
			if ( t < fire ) {

				id = 'aim'; const u = out3( k( F, CUE.aim ) );
				P.set( a.x + d * lerp( 1.9, 1.3, u ), a.y + lerp( 0.7, 1.1, u ), lerp( 2.5, 1.9, u ) ); T.set( a.x + d * 0.1, a.y + 1.25, 0 ); fov = 33; roll = d * 0.14;

			} else if ( t < end ) {

				id = 'skybeam'; const u = k( fire, CUE.fire ), mx = ( a.x + v.x ) / 2;
				const top = Math.max( a.y, v.y ) + 1.9, low = Math.min( a.y, v.y, 1 ), cy = ( top + low ) / 2;
				P.set( mx - d * lerp( 2.6, 1.2, u ), cy - lerp( 1.5, 0.9, u ), Math.max( 7.4, ( top - low + 0.9 ) / 0.7, Math.abs( a.x - v.x ) + 2.5 ) - u * 0.6 ); T.set( mx, cy, 0 ); fov = 40; roll = - d * 0.05;

			} else if ( t < end + 14 ) {

				id = 'impact';
				P.set( v.x - d * 1.9, Math.max( 0.35, v.y * 0.5 ), 3.5 ); T.set( v.x, v.y + 0.8, 0 ); fov = 32; roll = d * 0.12;

			} else {

				id = 'after'; const u = smooth( k( end + 14, 34 ) );
				P.set( m, lerp( 1.0, 2.1, u ), Math.max( lerp( 6.0, 8.6, u ), Math.abs( a.x - v.x ) * 1.25 + 2.5 ) ); T.set( m, Math.max( lerp( 1.0, 1.3, u ), ( a.y + v.y ) * 0.5 + 0.8 ), 0 ); fov = 35;

			}

		} else if ( t < CUE.finisher + CUE.apex ) {

			id = 'leap';
			const top = Math.max( a.y, v.y ) + 1.9, low = Math.min( a.y, v.y ), cy = ( top + low ) / 2;
			P.set( v.x - d * 2.2, Math.max( 0.3, cy - 1.9 ), Math.max( 4.4, ( top - low ) / 0.66 ) ); T.set( ( a.x + v.x ) / 2, cy, 0 ); fov = 42; roll = d * 0.1;

		} else if ( t < CUE.finisher + CUE.apex + CUE.drop ) {

			id = 'apex'; const u = out3( k( CUE.finisher + CUE.apex, CUE.drop ) );
			P.set( v.x + d * lerp( 1.7, 1.0, u ), v.y + lerp( 2.0, 1.7, u ), lerp( 5.0, 4.1, u ) ); T.set( v.x - d * 0.35, v.y + 0.95, 0 ); fov = 36; roll = - d * 0.16;

		} else if ( t < CUE.finisher + CUE.apex + CUE.drop + CUE.impact ) {

			id = 'dive';
			P.set( v.x + d * 2.4, 1.3, 5.4 ); T.set( v.x - d * 0.4, Math.max( 1.1, v.y + 0.5 ), 0 ); fov = 40; roll = d * 0.07;

		} else if ( t < CUE.finisher + CUE.apex + CUE.drop + CUE.impact + 32 ) {

			id = 'crater'; const u = out3( k( CUE.finisher + CUE.apex + CUE.drop + CUE.impact, 32 ) );
			P.set( v.x + d * lerp( 2.0, 2.8, u ), lerp( 0.3, 0.55, u ), lerp( 3.2, 4.4, u ) ); T.set( v.x, 0.85, 0 ); fov = 38; roll = - d * lerp( 0.14, 0.04, u );

		} else {

			id = 'after'; const u = smooth( k( CUE.finisher + CUE.apex + CUE.drop + CUE.impact + 32, 18 ) );
			P.set( v.x, lerp( 1.0, 2.6, u ), lerp( 5.5, 8.2, u ) ); T.set( v.x - d * 0.4, 0.95, 0 ); fov = 35;

		}

		this.fov = fov; this.roll = roll;
		if ( id !== this.shotId ) { this.shotId = id; this.announceCut(); }

	}

	/** The fight framing: both fighters in view, low and close when they are, tilting up after anyone airborne. */
	framing( dt, A, B ) {

		// lead a rising fighter a little, so that the spring is not left behind by a launch
		const [ fa, fb ] = this.sim.fighters;
		const gap = Math.abs( A.x - B.x ), loFeet = Math.min( A.y, B.y ), hiFeet = Math.max( A.y + Math.max( 0, fa.vy ) * 0.12, B.y + Math.max( 0, fb.vy ) * 0.12 );
		const clash = this.sim.clashState;
		let cx = ( A.x + B.x ) / 2;
		if ( clash && this.sim.clashPos ) cx = lerp( cx, this.sim.clashPos.x, 0.6 );
		const beams = this.sim.supers[ 0 ] || this.sim.supers[ 1 ];
		const top = hiFeet + 1.95;
		const ty = 1.06 + Math.max( 0, hiFeet - 0.35 ) * 0.52 + loFeet * 0.2;
		const wide = Math.tan( 17 * Math.PI / 180 ) * this.cam.aspect * ( 1 - 0.3 * this.aside );         // half width of the picture per metre of distance, less beside the logo
		let dist = Math.max( 5.1 + Math.max( 0, gap - 2 ) * 0.34, ( gap / 2 + 0.95 ) / wide, ( top + 0.2 - ty ) / 0.3, loFeet < 0.3 ? ( ty + 0.12 ) / 0.3 : 0 );
		if ( beams ) dist *= 1.07;
		const cy = 0.98 + Math.min( 0.45, gap * 0.05 ) + hiFeet * 0.14 + loFeet * 0.3;
		if ( this.fresh ) { this.sx.snap( cx ); this.sy.snap( cy ); this.st.snap( ty ); this.sd.snap( dist ); }
		// the pull-back must not lag behind a fast separation, the push-in may take its time
		this.sd.w = dist > this.sd.x ? 12 : 3.6;
		this.st.w = ty > this.st.x ? 12 : 7;
		const x = this.sx.step( cx, dt ), y = this.sy.step( cy, dt ), t = this.st.step( ty, dt );
		let d = this.sd.step( dist, dt );
		// the springs lag behind a body thrown across the stage, but nobody leaves the picture
		const need = ( Math.max( Math.abs( A.x - x ), Math.abs( B.x - x ) ) + 0.8 ) / wide;
		if ( d < need ) this.sd.x = d += ( need - d ) * ( 1 - Math.exp( - dt * 20 ) );
		this.pos.set( x + Math.sin( this.time * 0.23 ) * 0.12, y, d );
		this.tgt.set( x, t, 0 );
		this.fov = 34; this.roll = 0;

	}

	/** A, B: interpolated display positions of the fighters. */
	update( realDt, A, B, preset, frozen ) {

		const cam = this.cam;
		if ( ! frozen ) {

			this.time += realDt;
			this.trauma = Math.max( 0, this.trauma - realDt * 1.9 );
			this.punch *= Math.exp( - realDt * 7 );

		}

		if ( preset ) {

			const mid = ( A.x + B.x ) / 2;
			const P = preset.pos ? [ preset.pos, preset.target, preset.fov ?? 34 ] : PRESETS[ preset ] ?? PRESETS.side; // { pos, target, fov } relative to the midpoint
			if ( preset === 'face' ) {

				const f = this.sim.fighters[ 0 ];
				cam.position.set( A.x + f.facing * 1.55, A.y + 1.58, 1.3 );
				cam.lookAt( A.x, A.y + 1.52, 0 );

			} else {

				cam.position.set( mid + P[ 0 ][ 0 ], P[ 0 ][ 1 ], P[ 0 ][ 2 ] );
				cam.lookAt( mid + P[ 1 ][ 0 ], P[ 1 ][ 1 ], P[ 1 ][ 2 ] );

			}

			cam.fov = P[ 2 ];
			this.fresh = true;
			return;

		}

		if ( frozen && ! this.fresh ) return;
		// a clash belongs to both fighters: leave the first one's shot on the flash
		if ( this.sim.clashState && ( this.shot?.kind === 'charge' || this.shot?.kind === 'fire' ) ) this.stopShot();
		if ( this.sim.cine ) { this.shot = null; this.cineShot( this.sim.cine ); this.fresh = true; this.inCine = true; } else {

			if ( this.inCine ) { this.inCine = false; this.shotId = null; this.fresh = true; if ( ! this.shot ) this.announceCut(); }
			if ( this.shot ) {

				const s = this.shot;
				s.t += realDt;
				s.at( s.t );
				if ( this.shot === s && s.t >= s.dur ) { this.shot = null; this.fresh = true; this.announceCut(); } else this.fresh = true;

			}

			if ( ! this.shot ) {

				this.framing( realDt, A, B );
				this.fresh = false;

			}

		}

		// shake: smooth noise, both axes of translation and rotation, strength = trauma squared-ish
		const k = Math.pow( this.trauma, 1.6 ), s = this.time;
		const n = ( a, b, p ) => Math.sin( s * a + p ) * 0.62 + Math.sin( s * b + p * 2.7 ) * 0.38;
		const near = clamp( this.pos.distanceTo( this.tgt ) / 6, 0.3, 1.4 );
		cam.position.copy( this.pos );
		cam.position.x += n( 47, 83, 1 ) * k * 0.16 * near;
		cam.position.y += n( 53, 71, 4 ) * k * 0.14 * near;
		cam.position.y = Math.max( 0.24, cam.position.y );
		cam.position.z = Math.max( 0.9, cam.position.z - this.punch * 0.22 * near );
		cam.lookAt( this.tgt.x, this.tgt.y, this.tgt.z );
		cam.rotateZ( this.roll + n( 37, 61, 2 ) * k * 0.035 );
		cam.rotateX( n( 43, 67, 3 ) * k * 0.016 );
		cam.rotateY( n( 41, 59, 5 ) * k * 0.016 );
		cam.fov = this.fov - this.punch * 2.6;
		this.aside += ( ( this.title ? 1 : 0 ) - this.aside ) * ( this.fresh ? 1 : 1 - Math.exp( - realDt * 4 ) );
		if ( this.aside > 0.001 ) cam.translateX( - 0.104 * cam.aspect * this.pos.distanceTo( this.tgt ) * this.aside ); // the logo owns the left third

	}

}

// offsets from the point between the fighters: position, target, fov
const PRESETS = {
	side: [ [ 0, 1.7, 7.6 ], [ 0, 1.15, 0 ], 34 ], close: [ [ 0.4, 1.35, 3.6 ], [ 0.1, 1.2, 0 ], 34 ], low: [ [ - 2.6, 0.35, 4.6 ], [ 0.4, 0.8, 0 ], 40 ], top: [ [ 0, 9, 8 ], [ 0, 0, 0 ], 36 ],
	wide: [ [ 0, 3.2, 17 ], [ 0, 2.2, 0 ], 36 ], ground: [ [ 0.6, 0.42, 2.2 ], [ 0, 0.0, 0 ], 36 ], face: [ [ 0, 0, 0 ], [ 0, 0, 0 ], 28 ]
};
