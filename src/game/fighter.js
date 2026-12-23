// One fighter's simulation: a small state machine stepped at 60 Hz. It talks to its view only to start clips; rules never read the view.
import * as THREE from 'three/webgpu';
import { TICK, STAGE_X, GRAVITY, MAX_HP, GUARD_MAX, MAX_METER, clamp } from './constants.js';
import { MOVES, PROJECTILE, CHARACTERS } from './moves.js';

const NEUTRAL = new Set( [ 'idle', 'walk', 'crouch', 'block' ] );
const AIR = new Set( [ 'air', 'airdash' ] );

export class Fighter {

	constructor( sim, i ) {

		this.sim = sim; this.i = i;
		this.c = CHARACTERS[ i ]; this.moves = MOVES[ i ];
		this.meter = 0; this.wins = 0;
		this.reset( i ? 2.4 : - 2.4 );

	}

	reset( x ) {

		Object.assign( this, {
			x, y: 0, px: x, py: 0, vx: 0, vy: 0, facing: x > 0 ? - 1 : 1, state: 'idle', t: 0, move: null, mf: 0, contact: null,
			hp: MAX_HP, recover: MAX_HP, guard: GUARD_MAX, stun: 0, invul: 0, armor: 0, crouching: false, airJumps: 1, airDashes: 1, airShots: 1,
			combo: 0, comboDamage: 0, taken: 0, juggle: 0, juggleOut: false, wallUsed: false, bounceUsed: false, spiked: false, clip: null, tag: null,
			thrown: null, stepT: 0, sliding: false, chargeBar: 0, hop: false, shotCooldown: 0, airChain: 0
		} );

	}

	get view() { return this.sim.view( this.i ); }
	get opp() { return this.sim.fighters[ 1 - this.i ]; }
	get pad() { return this.sim.pad( this.i ); }
	get airborne() { return this.y > 0.001 || this.vy > 0; }
	get forward() { return this.facing > 0 ? 'right' : 'left'; }
	get backward() { return this.facing > 0 ? 'left' : 'right'; }
	get inNeutral() { return NEUTRAL.has( this.state ); }
	get canAct() { return NEUTRAL.has( this.state ) || AIR.has( this.state ) || ( this.state === 'land' && this.t >= 2 ) || ( this.state === 'dash' && this.t >= 3 ); }
	get reeling() { return this.state === 'hitstun' || this.state === 'launched' || this.state === 'blockstun' || this.state === 'thrown' || this.state === 'guardbreak'; }
	pos( y = 0, dx = 0 ) { return new THREE.Vector3( this.x + dx * this.facing, this.y + y, 0 ); }

	face() { if ( Math.abs( this.opp.x - this.x ) > 0.05 ) this.facing = this.opp.x > this.x ? 1 : - 1; }

	play( clip, opts ) { this.clip = clip; this.view.play( clip, opts ); }
	/** Locomotion clips only restart when they change. */
	loop( clip, fade = 0.1 ) { if ( this.clip !== clip ) this.play( clip, { loop: true, fade } ); }

	go( state ) { this.state = state; this.t = 0; }

	endMove() {

		if ( this.move ) { this.sim.emit( 'move:end', { f: this.i, move: this.move.id } ); this.move = null; }

	}

	neutral() {

		this.endMove();
		this.go( this.airborne ? 'air' : 'idle' );
		if ( this.airborne ) { this.play( 'fall', { fade: 0.12, loop: true } ); } else { this.play( 'idle', { fade: 0.1, loop: true } ); this.view.setExpression( 'neutral' ); }

	}

	// ---- actions -------------------------------------------------------------------------------

	startMove( id, data = null ) {

		const mv = data ?? this.moves[ id ];
		this.endMove();
		if ( ! this.airborne ) { this.face(); this.vx *= 0.25; }
		this.move = mv; this.mf = 0; this.contact = null; this.crouching = id === 'sweep';
		// the animation knows which limb it strikes with (the two styles differ)
		this.limb = this.view.clips?.[ mv.clip ]?.limb ?? mv.limb;
		this.go( 'attack' );
		this.armor = mv.armor ?? 0;
		this.play( mv.clip, { fade: 0.04, restart: true, loop: false, startup: mv.startup * TICK, active: mv.active * TICK, recovery: mv.recovery * TICK } );
		this.view.setExpression( mv.kind === 'light' ? 'angry' : 'shout' );
		this.sim.emit( 'move:start', { f: this.i, move: mv.id, kind: mv.kind } );

	}

	shoot() {

		const P = PROJECTILE[ this.i ];
		const air = this.airborne;
		if ( this.shotCooldown > 0 || this.sim.projectiles.some( ( p ) => p.f === this.i && p.alive ) || ( air && this.airShots <= 0 ) ) return false;
		if ( air ) { this.airShots --; this.vy = 3; this.vx *= 0.3; }
		this.startMove( 'fireball', { id: 'fireball', clip: 'fireball', kind: 'special', startup: P.startup, active: P.active, recovery: P.recovery, level: 6, air, projectile: P, box: null, limb: 'handR' } );
		return true;

	}

	teleport() {

		if ( this.meter < 0.5 ) return false;
		this.meter -= 0.5;
		this.endMove();
		this.go( 'teleport' ); this.vx = 0; this.vy = 0;
		this.play( 'teleport', { fade: 0.03, restart: true } );
		return true;

	}

	jump( short = false ) {

		this.endMove();
		this.go( 'jumpsquat' ); this.hop = short;
		this.play( 'jump', { fade: 0.05, restart: true } );

	}

	liftOff( vy, vx ) {

		this.vy = vy; this.vx = vx; this.y = Math.max( this.y, 0.002 );
		this.go( 'air' );
		this.sim.emit( 'jump', { f: this.i, pos: this.pos() } );

	}

	dash( dir ) {

		const fwd = dir === this.facing;
		this.endMove();
		this.sim.emit( this.airborne ? 'airdash' : fwd ? 'dash' : 'backdash', { f: this.i, pos: this.pos( this.airborne ? 1 : 0 ), dir: new THREE.Vector3( dir, 0, 0 ) } );
		if ( this.airborne ) {

			this.airDashes --; this.go( 'airdash' ); this.vx = dir * 11.5; this.vy = 0.6;
			this.play( 'airdash', { fade: 0.05, restart: true } );

		} else if ( fwd ) {

			this.go( 'dash' ); this.vx = dir * this.c.dash;
			this.play( 'run', { fade: 0.05, loop: true } );

		} else {

			this.go( 'backdash' ); this.vx = dir * this.c.back; this.invul = 8;
			this.play( 'backdash', { fade: 0.03, restart: true } );

		}

	}

	/** Buffered buttons to actions, in priority order. `from` is the move being cancelled, or null. */
	buttons( from = null ) {

		const pad = this.pad, air = this.airborne, down = pad.is( 'down' ), fwd = pad.is( this.forward ), sim = this.sim;
		const ok = ( level ) => ! from || level > from.level;
		if ( ! air && ok( 8 ) && this.meter >= 3 && pad.peek( 'ultimate' ) && sim.startUltimate( this ) ) { pad.take( 'ultimate' ); return true; }
		if ( ! air && ok( 7 ) && this.meter >= 1 && pad.peek( 'super' ) && sim.startSuper( this ) ) { pad.take( 'super' ); return true; }
		if ( ! from && pad.peek( 'teleport' ) && this.teleport() ) { pad.take( 'teleport' ); return true; }
		if ( ! from && ! air && pad.peek( 'light' ) && pad.peek( 'medium' ) ) { pad.take( 'light' ); pad.take( 'medium' ); this.startMove( 'throw' ); return true; }
		for ( const b of [ 'heavy', 'medium', 'light' ] ) {

			if ( ! pad.peek( b ) ) continue;
			let id;
			if ( air ) id = b === 'light' ? 'airPunch' : b === 'medium' ? 'airKick' : 'airSpike';
			else if ( b === 'light' ) id = from?.id === 'jab' ? 'cross' : 'jab';
			else if ( b === 'medium' ) id = down ? 'sweep' : fwd ? 'axekick' : 'roundhouse';
			else id = down ? 'uppercut' : 'heavy';
			const mv = this.moves[ id ];
			// Raiken may tap the air punch twice, which is what makes the air strings long
			const chain = from && id === 'airPunch' && from.id === 'airPunch' && this.i === 0 && this.airChain < 2;
			if ( ! ok( mv.level ) && ! chain ) continue;
			pad.take( b );
			if ( chain ) this.airChain ++;
			this.startMove( id );
			return true;

		}

		if ( ok( 6 ) && pad.peek( 'projectile' ) && this.shoot() ) { pad.take( 'projectile' ); return true; }
		return false;

	}

	movement() {

		const pad = this.pad;
		let dashDir = 0;
		if ( pad.take( 'dashLeft' ) ) dashDir = - 1;
		if ( pad.take( 'dashRight' ) ) dashDir = 1;
		if ( ! dashDir && pad.peek( 'dash' ) ) { pad.take( 'dash' ); dashDir = pad.is( 'left' ) ? - 1 : pad.is( 'right' ) ? 1 : this.facing; }
		if ( dashDir ) {

			if ( ! this.airborne ) { this.face(); this.dash( dashDir ); return true; }
			if ( this.airDashes > 0 && this.y > 0.35 ) { this.dash( dashDir ); return true; }

		}

		if ( pad.peek( 'up' ) ) {

			if ( ! this.airborne ) { pad.take( 'up' ); this.jump(); return true; }
			if ( this.airJumps > 0 && this.y > 0.3 ) {

				pad.take( 'up' ); this.airJumps --; this.endMove();
				this.liftOff( this.c.jump * 0.86, ( ( pad.is( 'right' ) ? 1 : 0 ) - ( pad.is( 'left' ) ? 1 : 0 ) ) * this.c.walkF * 1.3 );
				this.play( 'jump', { fade: 0.05, restart: true } );
				return true;

			}

		}

		return false;

	}

	// ---- per tick ------------------------------------------------------------------------------

	update() {

		const pad = this.pad, sim = this.sim, o = this.opp;
		this.t ++;
		if ( this.invul > 0 ) this.invul --;
		if ( this.shotCooldown > 0 ) this.shotCooldown --;
		if ( ! this.reeling && this.guard < GUARD_MAX ) this.guard = Math.min( GUARD_MAX, this.guard + 0.22 );
		if ( this.recover > this.hp && ! this.reeling ) this.recover = Math.max( this.hp, this.recover - 3 );

		switch ( this.state ) {

			case 'idle': case 'walk': case 'crouch': case 'block': this.updateNeutral(); break;

			case 'dash':
				this.face();
				// ease out, but keep running while forward stays held
				if ( this.t > 9 && pad.is( this.forward ) && Math.abs( o.x - this.x ) > 1.3 ) { this.vx = this.facing * this.c.run; this.footsteps( 9, this.c.run ); } else this.vx *= 0.86;
				if ( this.t >= 3 && ( this.buttons() || this.movement() ) ) break;
				if ( Math.abs( o.x - this.x ) < 0.95 ) this.vx *= 0.5;
				if ( this.t > 14 && Math.abs( this.vx ) < 3 ) this.neutral();
				else if ( this.t > 9 && ( pad.is( this.backward ) || pad.is( 'down' ) || pad.is( 'guard' ) ) ) this.neutral();
				break;

			case 'backdash':
				this.vx *= 0.88;
				if ( this.t >= 18 ) this.neutral();
				break;

			case 'jumpsquat':
				this.vx *= 0.7;
				if ( this.t >= 3 ) {

					const dir = ( pad.is( 'right' ) ? 1 : 0 ) - ( pad.is( 'left' ) ? 1 : 0 );
					const short = this.hop || ! pad.is( 'up' );
					this.airJumps = 1; this.airDashes = this.c.airDashes; this.airShots = 1;
					this.liftOff( short ? this.c.hop : this.c.jump, dir * this.c.walkF * 1.35 );

				}

				break;

			case 'air':
				if ( this.vy < 0 && this.clip === 'jump' ) this.loop( 'fall', 0.15 );
				if ( ! this.buttons() ) this.movement();
				break;

			case 'airdash':
				this.vy = 0.3; this.vx *= 0.955;
				if ( this.t >= 4 && this.buttons() ) break;
				if ( this.t >= 13 ) { this.vx *= 0.55; this.go( 'air' ); this.play( 'fall', { fade: 0.1, loop: true } ); }
				break;

			case 'land':
				this.vx *= 0.6;
				if ( this.t >= 2 && ( this.buttons() || this.movement() ) ) break;
				if ( this.t >= 4 ) this.neutral();
				break;

			case 'attack': this.updateAttack(); break;

			case 'charge':
				this.face();
				this.meter = Math.min( MAX_METER, this.meter + TICK * 0.62 * sim.meterRate );
				this.chargeBar += TICK * 0.62;
				if ( Math.floor( this.meter ) > Math.floor( this.meter - TICK * 0.62 * sim.meterRate ) || this.chargeBar >= 1 ) {

					this.chargeBar = 0;
					sim.emit( 'powerup', { f: this.i, pos: this.pos() } );
					sim.shake( 0.35, 0.3 );

				}

				if ( ! pad.is( 'charge' ) || this.meter >= MAX_METER || pad.peek( 'light' ) || pad.peek( 'super' ) || pad.peek( 'projectile' ) || pad.is( 'guard' ) ) this.stopCharge();
				break;

			case 'teleport':
				if ( this.t === 8 ) {

					const from = this.pos(), behind = o.x >= this.x ? 1 : - 1;
					let x = o.x + behind * 1.15;
					if ( Math.abs( x ) > STAGE_X - 0.1 ) x = o.x - behind * 1.15; // no room behind: come out in front
					this.x = this.px = x; this.y = this.py = o.airborne ? Math.max( 0, o.y - 0.2 ) : 0;
					this.face();
					sim.emit( 'teleport', { f: this.i, from, to: this.pos() } );

				}

				if ( this.t >= 11 && this.buttons() ) break;
				if ( this.t >= 18 ) this.neutral();
				break;

			case 'blockstun':
				this.vx *= 0.84;
				if ( -- this.stun <= 0 ) this.neutral();
				break;

			case 'hitstun':
				this.vx *= 0.855;
				if ( -- this.stun <= 0 ) { this.sim.comboEnd( this ); this.neutral(); }
				break;

			case 'launched':
				if ( this.stun > 0 ) this.stun --;
				// air recovery: any button once the stun has run out
				else if ( this.y > 0.6 && ! this.spiked && this.hp > 0 && ( pad.take( 'up' ) || pad.take( 'light' ) || pad.take( 'medium' ) || pad.take( 'dash' ) ) ) {

					this.sim.comboEnd( this );
					this.invul = 18; this.juggle = 0; this.vy = 5.5; this.vx = - this.facing * 3;
					this.airJumps = 0; this.go( 'air' );
					this.play( 'jump', { fade: 0.08, restart: true } );
					this.view.setExpression( 'angry' );

				}

				break;

			case 'knockdown':
				this.vx *= 0.82;
				if ( this.sliding && Math.abs( this.vx ) < 2 ) this.sliding = false;
				if ( this.hp <= 0 ) break;
				if ( this.t >= 30 ) {

					this.go( 'getup' ); this.invul = 22;
					this.play( 'getup', { fade: 0.08, restart: true } );
					// wakeup: hold back or forward to roll
					const dir = ( pad.is( 'right' ) ? 1 : 0 ) - ( pad.is( 'left' ) ? 1 : 0 );
					this.vx = dir * 5.5;

				}

				break;

			case 'getup':
				this.vx *= 0.9;
				if ( this.t >= 18 ) {

					this.face();
					// reversal: a buffered attack comes out on the first free frame, the launcher with a few invulnerable frames
					if ( pad.peek( 'heavy' ) && pad.is( 'down' ) ) this.invul = 8;
					if ( ! this.buttons() ) this.neutral();

				}

				break;

			case 'guardbreak':
				this.vx *= 0.85;
				if ( this.t >= 70 ) { this.guard = GUARD_MAX; this.neutral(); }
				break;

			case 'thrown': this.vx = 0; this.vy = 0; break;
			case 'recoil': this.vx *= 0.86; if ( -- this.stun <= 0 ) this.neutral(); break;

		}

	}

	stopCharge() {

		this.sim.emit( 'charge:stop', { f: this.i } );
		this.neutral();

	}

	footsteps( every, speed ) {

		if ( ++ this.stepT >= every ) { this.stepT = 0; this.sim.emit( 'footstep', { f: this.i, pos: this.pos( 0, 0.15 ), speed } ); }

	}

	updateNeutral() {

		const pad = this.pad, o = this.opp, sim = this.sim;
		this.face();
		if ( this.buttons() || this.movement() ) return;

		const guardBtn = pad.is( 'guard' ), down = pad.is( 'down' ), back = pad.is( this.backward ), fwd = pad.is( this.forward );
		this.crouching = down;
		if ( pad.is( 'charge' ) && this.meter < MAX_METER && ! guardBtn ) {

			this.go( 'charge' ); this.vx = 0; this.chargeBar = 0;
			this.play( 'charge', { loop: true, fade: 0.1 } ); this.view.setExpression( 'shout' );
			sim.emit( 'charge:start', { f: this.i } );
			return;

		}

		// holding back walks away until something is actually coming, then it guards
		const threat = ( o.state === 'attack' && Math.abs( o.x - this.x ) < 2.4 ) || sim.projectiles.some( ( p ) => p.alive && p.f !== this.i && Math.abs( p.pos.x - this.x ) < 3 ) || o.state === 'super';
		if ( guardBtn || ( back && threat ) ) {

			this.state = 'block'; this.vx *= 0.6;
			this.loop( down ? 'crouchBlock' : 'block', 0.05 );

		} else if ( down ) {

			this.state = 'crouch'; this.vx *= 0.5;
			this.loop( 'crouch', 0.08 );

		} else if ( fwd || back ) {

			this.state = 'walk';
			const s = fwd ? this.c.walkF : this.c.walkB;
			this.vx = ( fwd ? 1 : - 1 ) * this.facing * s;
			this.loop( fwd ? 'walkF' : 'walkB', 0.1 );
			this.footsteps( 19, s );

		} else {

			this.state = 'idle'; this.vx *= 0.55; this.stepT = 10;
			this.loop( 'idle', 0.12 );

		}

	}

	updateAttack() {

		const mv = this.move, o = this.opp, pad = this.pad, sim = this.sim;
		this.mf ++;
		const { startup, active, recovery } = mv;

		// close the last few centimetres so the limb really arrives
		if ( this.mf < startup && mv.box && ! o.invul ) {

			const dx = ( o.x - this.x ) * this.facing, left = ( startup - this.mf ) * TICK;
			if ( dx > mv.ideal && dx < mv.box[ 0 ] + o.c.half + 0.55 && Math.abs( o.y - this.y ) < 2 ) this.vx = this.facing * Math.min( 10, ( dx - mv.ideal ) / left );
			else if ( mv.lunge && this.mf > startup * 0.4 && dx > mv.ideal ) this.vx = this.facing * mv.lunge;
			else if ( ! this.airborne ) this.vx *= 0.7;
			if ( this.airborne && o.airborne && dx > - 0.4 && dx < 2 ) this.vy = clamp( ( o.y - this.y ) * 7, - 6, 7 );

		}

		if ( this.mf === startup ) {

			if ( ! this.airborne ) this.vx *= 0.25;
			sim.emit( 'move:active', { f: this.i, move: mv.id, limb: this.limb } );
			if ( mv.projectile ) sim.fire( this );
			if ( mv.drop && ! this.airborne ) sim.shake( 0.12, 0.15 );

		}

		if ( this.mf > startup && ! this.airborne ) this.vx *= 0.8;

		if ( this.mf === startup + active && ! this.contact && mv.box ) {

			sim.emit( 'whiff', { f: this.i, move: mv.id, pos: sim.limbPos( this, this.limb ) } );
			pad.buffer.forEach( ( e ) => { if ( e.t < pad.tick - 4 ) e.used = true; } );

		}

		// cancels: only on contact, only upward through the chain
		if ( this.contact && this.mf >= startup + 1 && this.mf <= startup + active + 16 ) {

			if ( this.contact === 'hit' && mv.id === 'uppercut' && pad.take( 'up' ) ) {

				this.endMove();
				this.airJumps = 1; this.airDashes = this.c.airDashes; this.airShots = 1; this.airChain = 0;
				this.liftOff( 11.2, this.facing * 1.8 );
				this.play( 'jump', { fade: 0.04, restart: true } );
				return;

			}

			if ( this.airborne && this.contact === 'hit' && this.mf >= startup + 3 && this.movement() ) return;
			if ( this.buttons( mv ) ) return;

		}

		if ( this.mf >= startup + active + recovery ) this.neutral();

	}

	// ---- physics -------------------------------------------------------------------------------

	integrate() {

		const sim = this.sim, wasAir = this.airborne;
		if ( this.state === 'cine' || this.state === 'thrown' ) return;
		this.x += this.vx * TICK;
		if ( wasAir ) {

			let g = GRAVITY;
			if ( this.state === 'launched' ) g = this.spiked ? GRAVITY * 1.4 : 19 + Math.min( 10, this.juggle * 0.9 );
			else if ( this.state === 'attack' && this.contact ) g = 16; // air stall on contact
			this.y += this.vy * TICK - g * TICK * TICK * 0.5;
			this.vy -= g * TICK;

		}

		// stage walls, with one bounce per combo for a hard-flying victim
		const lim = STAGE_X - this.c.half;
		if ( Math.abs( this.x ) > lim ) {

			const side = Math.sign( this.x );
			this.x = side * lim;
			if ( ( this.state === 'launched' || this.state === 'hitstun' ) && this.vx * side > 3.5 && ! this.wallUsed ) {

				this.wallUsed = true;
				sim.emit( 'wallbounce', { f: this.i, pos: this.pos( 1 ), dir: new THREE.Vector3( - side, 0, 0 ), speed: Math.abs( this.vx ) } );
				sim.shake( 0.6, 0.3 ); sim.stop( 70 );
				this.vx = - side * 2.6; this.vy = 7; this.y = Math.max( this.y, 0.05 ); this.stun = 34;
				this.go( 'launched' );
				this.play( 'wallSplat', { fade: 0.03, restart: true } );

			} else this.vx = 0;

		}

		if ( this.y <= 0 && this.vy <= 0 && wasAir ) this.touchGround();
		if ( this.y < 0 ) this.y = 0;

	}

	touchGround() {

		const sim = this.sim, speed = - this.vy;
		this.y = 0; this.vy = 0;
		if ( this.state === 'launched' || ( this.state === 'hitstun' && speed > 3 ) || this.state === 'ko' ) {

			if ( this.spiked && ! this.bounceUsed && this.state !== 'ko' ) {

				this.bounceUsed = true; this.spiked = false;
				sim.emit( 'groundbounce', { f: this.i, pos: this.pos(), speed } );
				sim.shake( 0.75, 0.35 ); sim.stop( 80 );
				this.vy = 8.2; this.y = 0.01; this.vx *= 0.4; this.stun = 36;
				this.play( 'launch', { fade: 0.04, restart: true } );
				return;

			}

			this.spiked = false;
			sim.emit( 'knockdown', { f: this.i, pos: this.pos(), speed } );
			sim.shake( clamp( speed / 30, 0.15, 0.6 ), 0.25 );
			if ( Math.abs( this.vx ) > 3 ) { this.sliding = true; sim.emit( 'slide', { f: this.i, pos: this.pos(), dir: new THREE.Vector3( Math.sign( this.vx ), 0, 0 ), speed: Math.abs( this.vx ) } ); }
			sim.comboEnd( this );
			if ( this.state !== 'ko' ) this.go( 'knockdown' );
			this.play( 'knockdown', { fade: 0.05, restart: true } );
			return;

		}

		this.vx *= 0.35;
		this.airJumps = 1; this.airDashes = this.c.airDashes; this.airShots = 1; this.airChain = 0;
		sim.emit( 'land', { f: this.i, pos: this.pos(), speed } );
		if ( AIR.has( this.state ) || this.state === 'attack' ) {

			this.endMove();
			this.go( 'land' );
			this.play( 'land', { fade: 0.04, restart: true } );
			this.face();

		}

	}

	/** Body used for being hit: [x0, x1, y0, y1]. */
	hurtbox( out ) {

		const h = this.c.half;
		let y0 = this.y, y1 = this.y + this.c.height;
		if ( this.crouching && ! this.airborne && ( this.state === 'crouch' || this.state === 'block' || this.state === 'blockstun' || this.state === 'attack' ) ) y1 = this.y + this.c.height * 0.62;
		else if ( this.airborne ) { y0 = this.y - 0.15; y1 = this.y + this.c.height * 0.85; }
		out[ 0 ] = this.x - h; out[ 1 ] = this.x + h; out[ 2 ] = y0; out[ 3 ] = y1;
		return out;

	}

}

export { NEUTRAL, AIR };
