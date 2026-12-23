// The 3-bar ultimate: a choreography that owns both fighters for about five and a half seconds.
// charge -> rush (this part can be guarded) -> flurry -> launch -> RAIKEN: beam from the sky / ENMA: meteor slam -> finish.
import * as THREE from 'three/webgpu';
import { TICK, STAGE_X, clamp } from './constants.js';

// the choreography's clock in ticks; the camera cuts on the same numbers
export const T = { eyes: 24, rush: 44, arrive: 56, launch: 140, finisher: 168, aim: 30, fire: 46, done: 24, apex: 32, drop: 18, impact: 14, hold: 50 };
const { rush: RUSH, arrive: ARRIVE, launch: LAUNCH, finisher: FINISHER } = T;
const smooth = ( t ) => { t = clamp( t, 0, 1 ); return t * t * ( 3 - 2 * t ); };
const lerp = ( a, b, t ) => a + ( b - a ) * t;

export class Ultimate {

	constructor( sim, a ) {

		this.sim = sim; this.a = a; this.v = a.opp; this.t = 0; this.beam = null;
		const v = this.v;
		// cancelled into from a combo: the victim is already reeling and cannot guard it
		this.guaranteed = v.state === 'hitstun' || v.state === 'launched';
		a.face();
		this.dir = a.facing;
		a.go( 'cine' ); a.vx = a.vy = 0; a.y = 0; a.invul = 9999;
		a.play( 'ultCharge', { fade: 0.08, restart: true, startup: RUSH * TICK } );
		a.view.setExpression( 'shout' );
		if ( v.state === 'charge' ) sim.emit( 'charge:stop', { f: v.i } );
		this.vy0 = v.y; this.startX = a.x;
		const c = a.c.ultimate;
		sim.emit( 'super:start', { f: a.i, name: c.name, title: c.title, tier: 2 } );
		this.beat( 'charge' );
		sim.slowmo( 0.5, 380 );
		sim.shake( 0.3, 0.8 );

	}

	beat( name ) { this.sim.emit( 'super:beat', { f: this.a.i, beat: name, pos: this.a.pos( 1.2 ) } ); }

	strike( damage, power, clip, limb, stop, extra = {} ) {

		const { sim, a, v } = this;
		const limbPos = sim.limbPos( a, limb );
		const pos = sim.contactPoint( v, limbPos );
		const hp = v.hp;
		const d = Math.round( damage * sim.rate( a ) );
		a.combo ++; a.comboDamage += d; a.comboHold = 100;
		v.hp = Math.max( 0, hp - d );
		v.recover = Math.max( v.hp, v.recover - d * 0.5 );
		if ( clip ) v.play( clip, { fade: 0.02, restart: true } );
		v.view.setFlash( WHITE, power > 0.8 ? 1 : 0.45 ); v.view.setExpression( 'hurt' ); v.view.setDamage( 1 - v.hp / 1000 );
		const dir = extra.dir ?? new THREE.Vector3( this.dir, 0.15, 0 ).normalize();
		sim.emit( 'hit', { attacker: a.i, victim: v.i, pos, dir, power, kind: 'super', move: a.c.ultimate.name, launch: !! extra.launch, counter: false, combo: a.combo, damage: d, limb } );
		sim.stats?.hit( a.i, a.c.ultimate.name, a.combo, d, false );
		sim.stop( stop );
		sim.shake( power * 0.7, 0.18 );
		return pos;

	}

	release() {

		const { sim, a } = this;
		a.invul = 0;
		sim.emit( 'super:end', { f: a.i } );
		sim.cine = null;

	}

	abort() {

		const { sim, a, v } = this;
		if ( this.beam && this.beam.phase !== 'end' ) { this.beam.phase = 'end'; this.beam.time = 0; sim.emit( 'beam:end', { b: this.beam } ); }
		this.release();
		if ( a.state === 'cine' ) a.neutral();
		if ( v.state === 'cine' ) v.neutral();

	}

	update() {

		const { sim, a, v, dir } = this;
		const t = ++ this.t;

		if ( t < RUSH ) {

			// the victim is held by the flash; a jumping one drifts back down
			v.vx = 0; v.y = Math.max( 0, v.y - 2.5 * TICK );
			return;

		}

		if ( t === RUSH ) {

			this.startX = a.x;
			this.beat( 'rush' );
			a.play( 'rushDash', { fade: 0.03, restart: true, loop: true } );
			sim.emit( 'dash', { f: a.i, pos: a.pos(), dir: new THREE.Vector3( dir, 0, 0 ) } );
			sim.shake( 0.45, 0.25 );

		}

		if ( t <= ARRIVE ) {

			const k = ( t - RUSH ) / ( ARRIVE - RUSH );
			a.x = lerp( this.startX, v.x - dir * 0.95, k * k );
			v.y = Math.max( 0, v.y - 4 * TICK );
			if ( t < ARRIVE ) return;
			const guard = ! this.guaranteed && ( v.pad.is( 'guard' ) || v.pad.is( dir > 0 ? 'right' : 'left' ) );
			if ( guard || v.y > 1.2 ) {

				if ( guard ) {

					v.go( 'idle' );
					sim.block( a, v, { damage: 60, push: 7, power: 0.8, kind: 'super', move: a.c.ultimate.name, blockstun: 26, guard: 45, chip: 0.5, hitstop: 120 } );

				}

				a.go( 'recoil' ); a.stun = 42; a.vx = - dir * 4;
				a.play( 'land', { restart: true } );
				this.release();
				return;

			}

			v.endMove();
			v.go( 'cine' ); v.vx = v.vy = 0; v.y = 0; v.facing = - dir;
			a.go( 'cine' );
			a.combo = 0; a.comboDamage = 0;
			// keep the whole sequence on stage
			const want = clamp( v.x, - STAGE_X + 5, STAGE_X - 5 );
			this.slide = want - v.x;
			this.strike( 34, 0.6, 'hitHeavy', 'handR', 90 );
			a.play( 'flurry', { fade: 0.04, restart: true, loop: true } );
			return;

		}

		if ( t < LAUNCH ) {

			const step = this.slide * ( 1 - Math.pow( 0.93, t - ARRIVE ) ) - this.slide * ( 1 - Math.pow( 0.93, t - ARRIVE - 1 ) );
			v.x += step + dir * 0.006; a.x = v.x - dir * 0.95;
			const k = t - ARRIVE;
			if ( k % 8 === 3 ) {

				const i = Math.floor( k / 8 ), clips = [ 'hitHigh', 'hitLow', 'hitHigh', 'hitHeavy' ];
				this.strike( 16, 0.32 + ( i % 3 ) * 0.08, clips[ i % 4 ], [ 'handR', 'handL', 'footR', 'handL', 'footL' ][ i % 5 ], 22 );
				if ( i === 4 ) { a.play( 'roundhouse', { fade: 0.04, restart: true, startup: 5 * TICK, active: 4 * TICK, recovery: 9 * TICK } ); }
				if ( i === 6 ) a.play( 'flurry', { fade: 0.05, restart: true, loop: true } );

			}

			if ( t === LAUNCH - 10 ) a.play( 'uppercut', { fade: 0.03, restart: true, startup: 10 * TICK, active: 5 * TICK, recovery: 20 * TICK } );
			return;

		}

		if ( t === LAUNCH ) {

			this.beat( 'launch' );
			this.strike( 40, 0.85, 'launch', 'handR', 150, { launch: true, dir: new THREE.Vector3( dir * 0.25, 1, 0 ).normalize() } );
			sim.emit( 'jump', { f: v.i, pos: v.pos() } );
			sim.slowmo( 0.35, 450 );
			this.baseX = v.x; this.ax = a.x;

		}

		if ( t < FINISHER ) {

			const k = ( t - LAUNCH ) / ( FINISHER - LAUNCH ), e = 1 - ( 1 - k ) * ( 1 - k ) * ( 1 - k );
			v.y = 3.5 * e; v.x = this.baseX + dir * 0.7 * e;
			return;

		}

		if ( a.i === 0 ) this.skyBeam( t ); else this.meteor( t );

	}

	// RAIKEN: blinks up beside the victim and empties everything into one beam
	skyBeam( t ) {

		const { sim, a, v, dir } = this;
		const FIRE = FINISHER + T.aim, END = FIRE + T.fire, DONE = END + T.done;
		if ( t === FINISHER ) {

			const from = a.pos();
			a.x = a.px = clamp( v.x - dir * 3.4, - STAGE_X + 0.4, STAGE_X - 0.4 ); a.y = a.py = 4.6;
			sim.emit( 'teleport', { f: a.i, from, to: a.pos() } );
			a.play( 'beamCharge', { fade: 0.02, restart: true, startup: ( FIRE - FINISHER ) * TICK } );
			const origin = new THREE.Vector3( a.x + dir * 0.7, a.y + 1.1, 0 );
			const aim = new THREE.Vector3( v.x, v.y + 0.9, 0 ).sub( origin ).normalize();
			this.beam = { id: sim.nextId ++, f: a.i, kind: 'ultimate', origin, dir: aim, length: 0, radius: a.c.ultimate.radius, power: 1, phase: 'charge', time: 0 };
			sim.beams.push( this.beam );
			sim.emit( 'beam:charge', { b: this.beam } );

		}

		const b = this.beam;
		v.y = Math.max( 0.1, v.y - ( t < FIRE ? 0.35 : 1.6 ) * TICK );
		if ( t === FIRE ) {

			b.phase = 'fire'; b.time = 0;
			b.dir.set( v.x, v.y + 0.9, 0 ).sub( b.origin ).normalize();
			this.beat( 'beam' );
			a.play( 'beamFire', { fade: 0.03, restart: true, loop: true } );
			sim.emit( 'beam:start', { b } );
			sim.shake( 1, 0.9 );

		}

		if ( t >= FIRE && t < END ) {

			b.length = Math.min( 20, b.length + 60 * TICK );
			v.x = clamp( v.x + dir * 0.012, - STAGE_X + 0.4, STAGE_X - 0.4 );
			b.dir.set( v.x, v.y + 0.9, 0 ).sub( b.origin ).normalize();
			if ( ( t - FIRE ) % 6 === 4 ) {

				const pos = this.strike( 24, 0.55, 'hitHeavy', 'body', 20 );
				sim.emit( 'beam:hit', { b, pos: pos.clone(), victim: v.i } );

			}

		}

		if ( t === END ) {

			b.phase = 'end'; b.time = 0;
			sim.emit( 'beam:end', { b } );
			this.beat( 'finish' );
			this.strike( 92, 1, 'launch', 'body', 180, { launch: true, dir: new THREE.Vector3( dir, - 0.5, 0 ).normalize() } );
			sim.slowmo( 0.38, 380 );
			sim.shake( 1.3, 0.7 );
			v.go( 'launched' ); v.spiked = true; v.bounceUsed = false; v.stun = 60; v.vx = dir * 4.5; v.vy = - 9; v.juggleOut = true;

		}

		if ( t > END ) {

			// the victim is back under normal physics while the attacker drops down
			v.integrate();
			a.y = Math.max( 0, a.y - ( t - END ) * 0.5 * TICK );
			if ( a.y === 0 && a.py > 0 ) { sim.emit( 'land', { f: a.i, pos: a.pos(), speed: 11 } ); a.play( 'land', { restart: true } ); }

		}

		if ( t >= DONE ) {

			a.y = 0;
			a.go( 'idle' ); a.play( 'taunt', { fade: 0.15, restart: true } ); a.go( 'recoil' ); a.stun = 24;
			this.release();

		}

	}

	// ENMA: leaps after the victim, seizes them at the apex and drives them into the ground
	meteor( t ) {

		const { sim, a, v, dir } = this;
		const APEX = FINISHER + T.apex, DROP = APEX + T.drop, IMPACT = DROP + T.impact, DONE = IMPACT + T.hold;
		if ( t === FINISHER ) {

			this.ax = a.x;
			a.play( 'jump', { fade: 0.04, restart: true } );
			sim.emit( 'jump', { f: a.i, pos: a.pos() } );
			sim.shake( 0.5, 0.3 );

		}

		if ( t <= APEX ) {

			const k = ( t - FINISHER ) / ( APEX - FINISHER ), e = 1 - ( 1 - k ) * ( 1 - k );
			a.x = lerp( this.ax, v.x - dir * 0.7, e ); a.y = 4.7 * e;
			v.y = 3.5 + 0.5 * e;
			return;

		}

		if ( t === APEX + 2 ) {

			this.beat( 'slam' );
			a.play( 'ultSlam', { fade: 0.04, restart: true, startup: ( IMPACT - APEX - 2 ) * TICK, active: 6 * TICK, recovery: 50 * TICK } );
			this.strike( 46, 0.7, 'hitHeavy', 'handR', 120 );
			sim.slowmo( 0.4, 320 );
			this.topX = v.x; this.topY = v.y; this.aTopY = a.y; this.aTopX = a.x;

		}

		if ( t <= DROP ) return;
		if ( t <= IMPACT ) {

			const k = ( t - DROP ) / ( IMPACT - DROP ), e = k * k;
			v.x = this.topX + dir * 1.8 * e; v.y = lerp( this.topY, 0.02, e );
			a.x = this.aTopX + dir * 1.55 * e; a.y = lerp( this.aTopY, 0, e );
			if ( t === IMPACT ) {

				v.y = 0; a.y = 0;
				this.strike( 185, 1, 'knockdown', 'handR', 180, { dir: new THREE.Vector3( dir * 0.2, - 1, 0 ).normalize(), launch: true } );
				sim.emit( 'groundbounce', { f: v.i, pos: v.pos(), speed: 30 } );
				sim.emit( 'land', { f: a.i, pos: a.pos(), speed: 24 } );
				sim.emit( 'knockdown', { f: v.i, pos: v.pos(), speed: 28 } );
				this.beat( 'finish' );
				sim.slowmo( 0.25, 700 );
				sim.shake( 1.4, 0.9 );

			}

			return;

		}

		if ( t === IMPACT + 24 ) a.play( 'taunt', { fade: 0.2, restart: true } );
		if ( t >= DONE ) {

			a.go( 'recoil' ); a.stun = 14; a.vx = 0;
			v.go( 'knockdown' ); v.vx = 0;
			sim.comboEnd( v );
			this.release();

		}

	}

}

const WHITE = new THREE.Color( 1, 1, 1 );
