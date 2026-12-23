// The 1-bar super: a charged beam. It runs beside the fighters' own state machines, so two of them can meet and clash.
import * as THREE from 'three/webgpu';
import { TICK, clamp } from './constants.js';

const FREEZE = 24, CHARGE = 50, FIRE = 68, EVERY = 8, RECOVER = 26, REACH = 22, GROW = 55;

export class BeamSuper {

	constructor( sim, f ) {

		this.sim = sim; this.f = f; this.t = 0; this.hits = 0; this.fireT = 0; this.clash = false; this.landed = false;
		f.face();
		f.go( 'super' ); f.vx = 0;
		f.invul = FREEZE + 6;
		f.play( 'beamCharge', { fade: 0.05, restart: true, startup: CHARGE * TICK, active: FIRE * TICK, recovery: RECOVER * TICK } );
		f.view.setExpression( 'shout' );
		const c = f.c.super;
		const answering = !! sim.supers[ 1 - f.i ];
		this.beam = { id: sim.nextId ++, f: f.i, kind: 'super', origin: this.muzzle( new THREE.Vector3() ), dir: new THREE.Vector3( f.facing, 0, 0 ), length: 0, radius: c.radius, power: 0.8, phase: 'charge', time: 0 };
		sim.beams.push( this.beam );
		sim.emit( 'super:start', { f: f.i, name: c.name, title: c.title, tier: 1 } );
		sim.emit( 'super:beat', { f: f.i, beat: 'charge', pos: f.pos( 1.2 ) } );
		sim.emit( 'beam:charge', { b: this.beam } );
		// an answering beam gets no freeze of its own: the other one is already on its way
		if ( ! answering ) { sim.freeze.owner = f.i; sim.freeze.t = FREEZE; sim.slowmo( 0.45, 420 ); }
		else {

			// catch up so both fire together, and stay safe until then
			const left = sim.supers[ 1 - f.i ].beam.phase === 'fire' ? 8 : clamp( CHARGE - sim.supers[ 1 - f.i ].t, 8, 30 );
			this.t = CHARGE - left; f.invul = left + 4;

		}
		sim.shake( 0.25, 0.3 );

	}

	muzzle( out ) { const f = this.f; return out.set( f.x + f.facing * 0.85, f.y + ( f.i ? 1.28 : 1.2 ), 0 ); }

	end( abort = false ) {

		const sim = this.sim, f = this.f, b = this.beam;
		if ( sim.supers[ f.i ] !== this ) return;
		sim.supers[ f.i ] = null;
		b.phase = 'end'; b.time = 0;
		sim.emit( 'beam:end', { b } );
		sim.emit( 'super:end', { f: f.i } );
		if ( sim.freeze.owner === f.i ) sim.freeze.t = 0;
		if ( f.state === 'super' ) {

			if ( abort ) f.neutral();
			else { f.go( 'recoil' ); f.stun = RECOVER; f.play( 'idle', { fade: 0.3, loop: true } ); }

		}

	}

	update() {

		const sim = this.sim, f = this.f, b = this.beam;
		if ( f.state !== 'super' || f.hp <= 0 ) return this.end( true );
		this.t ++;
		this.muzzle( b.origin );
		if ( this.t === CHARGE ) {

			b.phase = 'fire'; b.time = 0;
			f.play( 'beamFire', { fade: 0.04, restart: true, loop: true } );
			sim.emit( 'super:beat', { f: f.i, beat: 'beam', pos: b.origin.clone() } );
			sim.emit( 'beam:start', { b } );
			sim.shake( 0.85, 0.5 ); sim.stop( 90 );

		}

		if ( b.phase !== 'fire' ) return;
		this.fireT ++;
		if ( ! this.clash ) b.length = Math.min( REACH, b.length + GROW * TICK );
		if ( this.fireT % 6 === 0 ) sim.shake( 0.3, 0.12 );
		if ( this.fireT >= FIRE ) this.end();

	}

	strike() {

		const sim = this.sim, f = this.f, b = this.beam, v = f.opp;
		if ( sim.supers[ f.i ] !== this || b.phase !== 'fire' ) return;
		const dir = b.dir.x, ahead = ( v.x - b.origin.x ) * dir;
		// the beam eats projectiles
		for ( const p of sim.projectiles ) {

			const a = ( p.pos.x - b.origin.x ) * dir;
			if ( p.f !== f.i && p.alive && a > 0 && a < b.length && Math.abs( p.pos.y - b.origin.y ) < b.radius + p.radius ) sim.killProjectile( p, null, false );

		}

		if ( this.clash || this.fireT % EVERY !== 1 || this.hits >= f.c.super.hits ) return;
		if ( ahead < - 1.0 || ahead > b.length + v.c.half ) return;
		if ( v.y > b.origin.y + b.radius || v.y + ( v.crouching ? 1.15 : v.c.height ) < b.origin.y - b.radius ) return;
		// while being hit by the beam the victim cannot slip out of it
		if ( ! this.landed && ! sim.canHit( v ) ) return;
		if ( v.state === 'cine' || v.state === 'ko' || v.state === 'knockdown' && ! this.landed ) return;
		const n = f.c.super.hits, last = this.hits === n - 1 || this.fireT + EVERY >= FIRE;
		const pos = new THREE.Vector3( v.x - dir * v.c.half * 0.6, clamp( b.origin.y, v.y + 0.3, v.y + v.c.height - 0.2 ), 0 );
		const o = { damage: f.c.super.damage / n * 1.3, hitstun: 26, blockstun: 16, push: last ? 8 : 2.4, power: last ? 1 : 0.55, kind: 'super', move: f.c.super.name, pos, limb: 'body', hitstop: last ? 170 : 35, juggle: 1, fromX: b.origin.x - dir, noCounter: this.hits > 0, ranged: true, height: 'mid', minScale: 0.5, launch: last ? { vx: 7.5, vy: 6.5 } : v.airborne ? { vx: 1.6, vy: 2.6 } : null, guard: 9, lethalChip: last };
		this.hits ++;
		if ( ! this.landed && sim.blocks( v, o.fromX, 'mid' ) || v.state === 'blockstun' && ! this.landed ) sim.block( f, v, o );
		else { this.landed = true; v.juggleOut = false; sim.hit( f, v, o ); }
		sim.emit( 'beam:hit', { b, pos: pos.clone(), victim: v.i } );

	}

}

/** Two opposing beams meet: the meeting point is pushed back and forth by button mashing, then the stronger one breaks through. */
export function clashBeams( sim ) {

	const [ A, B ] = sim.supers;
	if ( ! A || ! B ) { if ( sim.clashState ) sim.clashState = null; return; }
	const a = A.beam, b = B.beam;
	if ( a.phase !== 'fire' || b.phase !== 'fire' ) {

		// keep the first beam from finishing before the answer arrives
		for ( const s of [ A, B ] ) if ( s.beam.phase === 'fire' && ( s === A ? B : A ).beam.phase === 'charge' ) s.fireT = Math.min( s.fireT, 30 );
		return;

	}

	const gap = ( b.origin.x - a.origin.x ) * a.dir.x;
	if ( a.dir.x === b.dir.x || gap <= 0.2 || a.length + b.length < gap ) return;
	let c = sim.clashState;
	if ( ! c ) {

		c = sim.clashState = { t: 0, p: 0.5 };
		A.clash = B.clash = a.clash = b.clash = true;
		sim.slowmo( 0.4, 600 ); sim.stop( 120 );
		sim.stats?.count( 'clash', 'beam' );

	}

	c.t ++;
	for ( const [ s, sign ] of [ [ A, 1 ], [ B, - 1 ] ] ) {

		const pad = s.f.pad;
		for ( const k of [ 'light', 'medium', 'heavy', 'super' ] ) if ( pad.take( k ) ) c.p += sign * 0.025;
		s.fireT = 20;

	}

	c.p = clamp( c.p + ( sim.rng() - 0.5 ) * 0.025, 0.14, 0.86 );
	// the sway is only for show: summed into the score it would always favour player 1
	const p = c.p + Math.sin( c.t * 0.11 ) * 0.036 * Math.max( 0, 1 - c.t / 95 );
	a.length = gap * p; b.length = gap * ( 1 - p );
	const pos = new THREE.Vector3( a.origin.x + a.dir.x * a.length, ( a.origin.y + b.origin.y ) / 2, 0 );
	const size = clamp( gap / 5, 0.5, 1 );
	if ( c.t % 7 === 1 ) { sim.emit( 'clash', { pos, power: 1, size, hold: c.t > 1 } ); sim.shake( 0.6, 0.2 ); }
	sim.clashPos = pos;
	if ( c.t >= 95 ) {

		const win = c.p >= 0.5 ? A : B, lose = win === A ? B : A;
		win.clash = win.beam.clash = false; win.fireT = 26; win.beam.length = Math.abs( gap ); win.hits = Math.min( win.hits, win.f.c.super.hits - 4 );
		lose.end( true );
		sim.clashState = null;
		sim.emit( 'clash', { pos, power: 1, size, hold: false } ); sim.shake( 1, 0.4 ); sim.stop( 140 );

	}

}
