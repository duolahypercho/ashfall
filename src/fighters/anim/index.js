// Animator: plays the clips in clips.js on the shared skeleton and fills `world` with one matrix per bone every frame.
//
//   const a = new Animator(makeSkeleton(BUILDS.raiken), { index: 0, style: 'raiken' });
//   a.root.copy(feetPosition); a.facing = 1; a.groundHeight = (x, z) => y;   // pass the raw game root: ground height is added here
//   a.play('jab', { startup: 0.09, active: 0.08, recovery: 0.2 });           // the strike pose lands exactly at `startup`
//   a.update(dt);  a.world[BONE.handR]  a.expression
//
// Layers, in order: clip sample (hips lead, chest follows) -> inertialized transition -> breathing / lean / hit springs /
// look-at -> IK with foot planting -> world matrices. Nothing allocates per frame.
import * as THREE from 'three/webgpu';
import { BONE } from '../skeleton.js';
import { C, ANGLE } from './pose.js';
import { buildClips } from './clips.js';
import { Solver } from './solver.js';

const N = C.N;
const clamp = THREE.MathUtils.clamp;

const ease = ( name, u ) => {

	switch ( name ) {

		case 'lin': return u;
		case 'in': return u * u;
		case 'acc': return u * u * ( 1.6 - 0.6 * u ); // slow out of the chamber, fastest into the target
		case 'out': return 1 - ( 1 - u ) * ( 1 - u );
		case 'snap': return 1 - ( 1 - u ) ** 4;
		default: return u * u * ( 3 - 2 * u );

	}

};

const HELD = new Set( [ 'block', 'crouchBlock', 'knockdown', 'groundbounce', 'wallSplat', 'win', 'lose', 'ultCharge', 'beamFire' ] );

// how far ahead of the hands each body part arrives during startup: hips, then chest, then shoulder and fist
const LEAD = new Float32Array( N );
LEAD.fill( 0.026, C.hips, C.sp );
LEAD.fill( 0.018, C.sp, C.ch );
LEAD.fill( 0.01, C.ch, C.hd );
const GROUPS = [ [ 0, C.sp ], [ C.sp, C.ch ], [ C.ch, C.hd ], [ C.hd, N ] ];

export class Animator {

	constructor( skeleton, { index = 0, style = index ? 'enma' : 'raiken' } = {} ) {

		this.skeleton = skeleton;
		this.index = index;
		this.style = style;
		this.root = new THREE.Vector3();
		this.facing = index ? - 1 : 1;
		this.timeScale = 1;
		this.groundHeight = () => 0;
		this.world = Array.from( { length: skeleton.count }, () => new THREE.Matrix4() );
		this.expression = 'neutral';
		this.expressionOverride = null;

		this._clips = buildClips( style );
		this.base = this._clips._base;
		delete this._clips._base;
		/** name -> { duration, strike, recover, loop, limb } */
		this.clips = {};
		for ( const [ name, c ] of Object.entries( this._clips ) ) {

			const ph = c.phases;
			this.clips[ name ] = ph
				? { duration: ph.s + ph.a + ph.r, strike: ph.s, recover: ph.r, loop: c.loop, limb: c.limb }
				: { duration: c.dur, strike: 0, recover: 0, loop: c.loop, limb: c.limb };
			c.name = name;

		}

		this.solver = new Solver( skeleton );
		this.p = this.solver.p;   // body-space joints, for tools
		this.target = new Float32Array( N );   // clip sample
		this.out = new Float32Array( N );      // after transition blending
		this.prev = new Float32Array( N );     // last frame's `out`
		this.work = new Float32Array( N );     // with procedural layers, what gets solved
		this.off0 = new Float32Array( N );
		this.offV = new Float32Array( N );
		this.times = new Float32Array( 24 );
		this.fadeT = 0;
		this.fadeDur = 0;
		this.lastDt = 0;

		this.clip = null;
		this.clipName = '';
		this.t = 0;
		this.speed = 1;
		this.phase = 0;          // locomotion cycle
		this.clock = index * 1.37;
		this.loco = { vx: 0, vy: 0, grounded: true, crouch: false, set: false };
		this.lean = 0; this.leanV = 0; this.vxs = 0; this.accel = 0;
		this.spring = new Float32Array( 8 ); // pitch, roll, yaw, push: value, velocity
		this.lookTarget = new THREE.Vector3();
		this.looking = false;
		this.lookY = 0; this.lookP = 0;
		this.lastRoot = new THREE.Vector3();
		this.lastFacing = this.facing;
		this.started = false;
		this.env = { root: this.root, facing: 1, dt: 0, ground: null, grounded: true, moving: false, plant: true };

		this.play( 'idle', { fade: 0 } );

	}

	/** Is each foot currently locked to the floor? [L, R] */
	get planted() { return [ !! this.solver.side[ 0 ].planted, !! this.solver.side[ 1 ].planted ]; }

	play( name, opts = {} ) {

		const c = this._clips[ name ];
		if ( ! c ) return false;
		// Asking again for the running clip: loops and held poses carry on (safe to call every frame). Strikes, hit reactions
		// and jumps start over (jab, jab), unless they only just began. opts.restart forces either way.
		if ( c === this.clip && ! opts.restart && ( opts.restart === false || c.loop || HELD.has( name ) || this.t < ( c.phases ? this.S : 0.05 ) ) ) {

			this.speed = opts.speed ?? this.speed;
			return true;

		}
		const from = this.clip;
		this.clip = c;
		this.clipName = name;
		this.speed = opts.speed ?? 1;
		this.loop = opts.loop ?? c.loop;
		this.t = 0;

		let fade = opts.fade ?? c.fade;
		if ( c.phases ) {

			const ph = c.phases;
			const S = this.S = Math.max( 0.02, opts.startup ?? ph.s ), A = this.A = Math.max( 0.01, opts.active ?? ph.a ), R = this.R = Math.max( 0.05, opts.recovery ?? opts.recover ?? ph.r );
			let last = - 1;
			for ( let i = 0; i < c.keys.length; i ++ ) {

				const [ tag, v ] = c.keys[ i ].at;
				let t = tag === 's' ? S * v : tag === 'h' ? S + v : tag === 'a' ? S + v : tag === 'A' ? S + A * v : tag === 'r' ? S + A + R * v : v;
				// short startups squeeze the anticipation, never the order
				if ( tag === 'h' && v < 0 ) t = Math.max( t, S * 0.62 );
				if ( t <= last ) t = last + 0.002;
				this.times[ i ] = last = t;

			}
			this.end = S + A + R;
			fade = Math.min( fade, S * 0.8 );

		} else if ( c.keys ) {

			for ( let i = 0; i < c.keys.length; i ++ ) this.times[ i ] = c.keys[ i ].at[ 1 ];
			this.end = c.dur;

		} else this.end = c.dur;

		// enter a gait on the foot that is behind, so the first step goes the right way
		if ( c.loco && ! from?.loco ) this.phase = c.name === 'walkB' ? 0.3 : 0.02;

		this._sample( 0 );
		this._transition( fade );

		if ( this.started && ( name === 'hitHigh' || name === 'hitHeavy' || name === 'hitLow' || name === 'blockHit' || name === 'launch' ) ) {

			const k = name === 'hitHeavy' || name === 'launch' ? 1 : name === 'blockHit' ? 0.45 : 0.7;
			this._kick( name === 'hitLow' ? 1.6 * k : - 2.2 * k, 0, ( this.index ? 1 : - 1 ) * 0.7 * k, - 0.5 * k );

		}
		return true;

	}

	_transition( fade ) {

		const { out, target, prev, off0, offV } = this;
		if ( ! this.started || fade <= 0 ) { this.fadeDur = 0; return; }
		// a long way to travel (off the floor, out of a tumble) gets more time, unless the clip has to snap
		if ( ! this.clip.phases && this.clip.expr !== 'hurt' ) {

			let reach = 0;
			for ( const h of [ C.HL, C.HR ] ) reach = Math.max( reach, Math.hypot( out[ h ] - target[ h ], out[ h + 1 ] - target[ h + 1 ], out[ h + 2 ] - target[ h + 2 ] ) );
			const body = Math.abs( out[ C.hips + 1 ] - target[ C.hips + 1 ] ) * 0.35 + Math.abs( out[ C.hr + 1 ] - target[ C.hr + 1 ] ) / 450;
			fade = Math.max( fade, Math.min( 0.24, Math.max( body, reach * 0.11 ) ) );

		}
		const inv = this.lastDt > 1e-4 ? 1 / this.lastDt : 0;
		for ( let i = 0; i < N; i ++ ) {

			let d = out[ i ] - target[ i ], v = ( out[ i ] - prev[ i ] ) * inv;
			if ( ANGLE[ i ] ) { d -= 360 * Math.round( d / 360 ); v = ( out[ i ] - prev[ i ] - 360 * Math.round( ( out[ i ] - prev[ i ] ) / 360 ) ) * inv; }
			// keep momentum, but never so much that the offset overshoots what it started from
			const lim = Math.abs( d ) * 2.5 / fade;
			offV[ i ] = clamp( v, - lim, lim );
			off0[ i ] = d;

		}
		this.fadeT = 0;
		this.fadeDur = fade;

	}

	/** Clip at time t into this.target. */
	_sample( t ) {

		const c = this.clip, out = this.target;
		if ( c.cyc ) {

			if ( c.loco ) c.cyc( this.phase - Math.floor( this.phase ), out, this.loco.vx < 0 ? - 1 : 1 );
			else c.cyc( t, out );
			return;

		}
		const keys = c.keys, T = this.times, n = keys.length;
		const S = c.phases ? this.S : 0;
		for ( let g = 0; g < GROUPS.length; g ++ ) {

			const [ a, b ] = GROUPS[ g ];
			let tg = t;
			if ( t < S ) tg = Math.min( S, t + LEAD[ a ] * Math.min( 1, t / ( S * 0.5 ) ) );
			let i = 0;
			while ( i < n - 1 && tg >= T[ i + 1 ] ) i ++;
			const k0 = keys[ i ].p;
			if ( i === n - 1 ) { for ( let j = a; j < b; j ++ ) out[ j ] = k0[ j ]; continue; }
			const k1 = keys[ i + 1 ].p, u = ease( keys[ i + 1 ].ease, clamp( ( tg - T[ i ] ) / ( T[ i + 1 ] - T[ i ] ), 0, 1 ) );
			for ( let j = a; j < b; j ++ ) out[ j ] = k0[ j ] + ( k1[ j ] - k0[ j ] ) * u;

		}

	}

	_expression() {

		const c = this.clip;
		let e = c.expr;
		if ( c.keys ) for ( let i = 0; i < c.keys.length; i ++ ) {

			// a key's face starts as the body leaves for it
			const k = c.keys[ i ];
			if ( k.expr && ( i === 0 || this.t > this.times[ i - 1 ] ) ) e = k.expr;

		}
		return e;

	}

	setLocomotion( { vx = 0, vy = 0, grounded = true, crouch = false } = {} ) {

		const l = this.loco;
		l.vx = vx; l.vy = vy; l.grounded = grounded; l.crouch = crouch; l.set = true;

	}

	lookAt( p ) { if ( p ) { this.lookTarget.copy( p ); this.looking = true; } else this.looking = false; }

	setExpression( e ) { this.expressionOverride = e === 'neutral' ? null : e; }

	/** Directional hit impulse on the spine. dir: world direction the fighter is pushed, power 0..1. */
	impulse( dir, power = 0.5 ) {

		const fwd = dir.x * this.facing, side = - dir.z, k = 2 + power * 5;
		this._kick( fwd * k + dir.y * power * - 2, side * k * 0.7, ( side + ( this.index ? 0.4 : - 0.4 ) ) * k * 0.5, fwd * power * 1.4 );

	}

	_kick( pitch, roll, yaw, push ) {

		const s = this.spring;
		s[ 1 ] += pitch * 90; s[ 3 ] += roll * 90; s[ 5 ] += yaw * 90; s[ 7 ] += push;

	}

	update( dt, realDt ) {

		const sdt = dt * this.timeScale;
		const rdt = realDt ?? ( dt > 0 ? dt : 1 / 60 );
		this.clock += rdt;

		if ( this.facing !== this.lastFacing || this.root.distanceToSquared( this.lastRoot ) > 1.4 ) this.solver.reset();
		this.lastFacing = this.facing;
		this.lastRoot.copy( this.root );

		const c = this.clip, l = this.loco;
		if ( sdt > 0 ) {

			this.t += sdt * ( c.loco ? 1 : this.speed );
			if ( c.loco ) {

				const nominal = c.loco.speed * ( c.name === 'walkB' ? - 1 : 1 );
				const vx = l.set && Math.abs( l.vx ) > 0.25 ? l.vx : l.set ? nominal * 0.3 : nominal;
				this.phase += vx * sdt / c.loco.cycle * this.speed;

			}
			if ( ! c.cyc && this.t >= this.end ) {

				if ( this.loop ) this.t %= this.end;
				else if ( c.then && this.t >= this.end + 0.001 ) this.play( c.then );

			}

		}

		const clip = this.clip, out = this.out;
		this._sample( this.t );
		this.prev.set( out );
		out.set( this.target );
		if ( this.fadeDur > 0 ) {

			this.fadeT += sdt;
			const u = this.fadeT / this.fadeDur;
			if ( u >= 1 ) this.fadeDur = 0;
			else {

				// cubic that starts with the old offset and its velocity, and lands flat on zero
				const u2 = u * u, u3 = u2 * u, h0 = 2 * u3 - 3 * u2 + 1, h1 = ( u3 - 2 * u2 + u ) * this.fadeDur;
				for ( let i = 0; i < N; i ++ ) out[ i ] += this.off0[ i ] * h0 + this.offV[ i ] * h1;

			}

		}
		if ( ! this.started ) this.prev.set( out );
		if ( sdt > 0 ) this.lastDt = sdt;

		this._procedural( sdt );

		const env = this.env;
		env.facing = this.facing;
		env.dt = sdt;
		env.ground = this.groundHeight;
		env.grounded = l.grounded && this.root.y < 0.03;
		env.moving = !! clip.loco || Math.abs( l.vx ) > 2.5;
		env.plant = clip.plant && ! ( Math.abs( l.vx ) > 3.5 && ! clip.loco );
		// the body rides the ground under the root, lightly smoothed; feet are placed relative to it
		const gh = this.groundHeight( this.root.x, this.root.z );
		const sv = this.solver;
		if ( ! sv.hasBase ) { sv.baseY = gh; sv.hasBase = true; } else sv.baseY += ( gh - sv.baseY ) * Math.min( 1, rdt * 30 );
		env.baseY = sv.baseY;
		sv.solve( this.work, env );
		sv.write( this.world, this.root, this.facing, this.root.y + sv.baseY );

		this.expression = this.expressionOverride ?? this._expression();
		this.started = true;

	}

	_procedural( dt ) {

		const w = this.work, c = this.clip, l = this.loco;
		w.set( this.out );

		// breathing
		const en = this.style === 'enma';
		const br = Math.sin( this.clock * ( en ? 1.7 : 2.6 ) );
		if ( c.name !== 'knockdown' ) { w[ C.ch + 1 ] += br * ( en ? - 1.4 : - 0.8 ); w[ C.HL + 1 ] += br * 0.006; w[ C.HR + 1 ] += br * 0.006; }

		// lean with acceleration
		if ( dt > 1e-5 ) {

			const prev = this.vxs;
			this.vxs += ( l.vx - this.vxs ) * Math.min( 1, dt * 18 );
			const a = ( this.vxs - prev ) / dt;
			const goal = clamp( a * 0.28, - 13, 13 );
			const h = Math.min( dt, 1 / 30 );
			this.leanV += ( ( goal - this.lean ) * 140 - this.leanV * 18 ) * h;
			this.lean += this.leanV * h;

			// hit springs, stiff and under-damped
			const s = this.spring;
			for ( let n = Math.ceil( dt / ( 1 / 120 ) ), i = 0, step = dt / n; i < n; i ++ ) for ( let k = 0; k < 8; k += 2 ) {

				s[ k + 1 ] += ( - s[ k ] * 300 - s[ k + 1 ] * 17 ) * step;
				s[ k ] += s[ k + 1 ] * step;

			}

		}
		if ( l.grounded ) { w[ C.hr + 1 ] += this.lean * 0.5; w[ C.sp + 1 ] += this.lean * 0.4; w[ C.hips + 2 ] += this.lean * 0.003; }

		const [ pitch, , roll, , yaw, , push ] = this.spring;
		w[ C.sp + 1 ] += pitch * 0.45; w[ C.ch + 1 ] += pitch * 0.55; w[ C.hd + 1 ] += pitch * 0.9;
		w[ C.sp + 2 ] += roll * 0.5; w[ C.ch + 2 ] += roll * 0.5; w[ C.hd + 2 ] += roll * 0.6;
		w[ C.ch ] += yaw * 0.7; w[ C.hd ] += yaw * 0.8;
		w[ C.hips + 2 ] += clamp( push, - 0.2, 0.2 );
		w[ C.HL + 1 ] -= pitch * 0.004; w[ C.HR + 1 ] -= pitch * 0.004;

		// held at contact: shudder on real time
		if ( this.timeScale === 0 ) {

			const t = this.clock * 190;
			const hurt = c.expr === 'hurt' ? 1 : 0.25;
			w[ C.hips ] += Math.sin( t ) * 0.011 * hurt;
			w[ C.ch ] += Math.sin( t * 1.31 ) * 1.8 * hurt;
			w[ C.hd + 2 ] += Math.sin( t * 0.83 ) * 2.4 * hurt;

		}

		// head (and so the eyes) follow the target within what a neck can do
		let ly = 0, lp = 0;
		if ( this.looking && c.look > 0 ) {

			const hy = this.p[ BONE.head ].y + this.root.y;
			const dz = ( this.lookTarget.x - this.root.x ) * this.facing - this.p[ BONE.head ].z;
			const dx = - ( this.lookTarget.z - this.root.z ) - this.p[ BONE.head ].x;
			const dy = this.lookTarget.y - hy - this.solver.baseY;
			const yawDeg = Math.atan2( dx, dz ) * 180 / Math.PI;
			// behind us: do not wring the neck after it
			const w0 = c.look * clamp( ( 140 - Math.abs( yawDeg ) ) / 50, 0, 1 );
			ly = clamp( yawDeg, - 55, 55 ) * w0;
			lp = clamp( - Math.atan2( dy, Math.hypot( dx, dz ) ) * 180 / Math.PI, - 38, 32 ) * w0;

		}
		const k = 1 - Math.exp( - Math.max( dt, 0 ) * 12 );
		this.lookY += ( ly - this.lookY ) * k; this.lookP += ( lp - this.lookP ) * k;
		w[ C.hd ] += this.lookY; w[ C.hd + 1 ] += this.lookP;

	}

}

