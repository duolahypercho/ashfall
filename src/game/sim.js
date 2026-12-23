// The match simulation: one tick = 1/60 s. Owns the fighters, projectiles, beams, contact resolution and the time effects.
import * as THREE from 'three/webgpu';
import { TICK, STAGE_X, MAX_GAP, MAX_METER, MAX_HP, JUGGLE_LIMIT, makeRng, clamp } from './constants.js';
import { PROJECTILE } from './moves.js';
import { Fighter } from './fighter.js';
import { BeamSuper, clashBeams } from './supers.js';
import { Ultimate } from './ultimate.js';

const UNHITTABLE = new Set( [ 'knockdown', 'getup', 'ko', 'cine', 'intro', 'win', 'lose' ] );
const GUARDABLE = new Set( [ 'idle', 'walk', 'crouch', 'block', 'blockstun', 'land', 'charge' ] );
const REELING = new Set( [ 'hitstun', 'launched', 'thrown', 'guardbreak' ] );

const BOX = [ 0, 0, 0, 0 ];
const tmpA = new THREE.Vector3();

export class Sim {

	constructor( engine, ctx, seed = 1 ) {

		this.engine = engine; this.ctx = ctx;
		this.rng = makeRng( seed );
		this.tick = 0; this.nextId = 1;
		this.pads = null;             // set by the game: ( i ) => Pad
		this.projectiles = []; this.beams = []; this.supers = [ null, null ]; this.cine = null;
		this.freeze = { owner: - 1, t: 0 };
		this.hitstop = 0; this.justStopped = false;
		this.slow = { scale: 1, t: 0 };
		this.meterRate = 1; this.damageRate = 1; this.comeback = 0; this.training = false;
		this.stats = null;
		this.fighters = [ null, null ];
		this.fighters[ 0 ] = new Fighter( this, 0 );
		this.fighters[ 1 ] = new Fighter( this, 1 );

	}

	view( i ) { return this.ctx.fighters.views[ i ]; }
	pad( i ) { return this.pads( i ); }
	emit( type, p ) { this.engine.events.emit( type, p ); }

	stop( ms ) {

		if ( ms / 1000 > this.hitstop ) { this.hitstop = ms / 1000; this.justStopped = true; }
		this.emit( 'hitstop', { ms } );

	}

	slowmo( scale, ms ) { this.slow.scale = scale; this.slow.t = ms / 1000; this.emit( 'slowmo', { scale, ms } ); }
	shake( amp, dur ) { this.emit( 'shake', { amp, dur } ); }

	clearActions() {

		for ( let i = 0; i < 2; i ++ ) if ( this.supers[ i ] ) this.supers[ i ].end( true );
		if ( this.cine ) this.cine.abort();
		for ( const p of this.projectiles ) { p.alive = false; this.emit( 'projectile:end', { p } ); }
		this.projectiles.length = 0;
		this.freeze.t = 0;

	}

	reset( gap = 4.8, x = 0 ) {

		this.clearActions();
		this.beams.length = 0;
		this.hitstop = 0; this.slow.t = 0;
		this.fighters.forEach( ( f, i ) => {

			f.reset( x + ( i ? gap / 2 : - gap / 2 ) );
			f.face(); f.play( 'idle', { loop: true, fade: 0 } );
			f.view.setFlash( BLACK, 0 ); f.view.setDamage( 0 ); f.view.setExpression( 'neutral' ); f.view.setAura( 0 );

		} );

	}

	// ---- geometry -------------------------------------------------------------------------------

	limbPos( f, limb ) {

		if ( ! limb || limb === 'body' ) return f.pos( f.c.height * 0.6, 0.4 );
		return f.view.getPoint( limb, new THREE.Vector3() );

	}

	/** Where a blow from `limb` meets the victim's body. */
	contactPoint( v, limbPoint ) {

		const h = v.c.half * 0.55, out = new THREE.Vector3();
		out.set( clamp( limbPoint.x, v.x - h, v.x + h ), clamp( limbPoint.y, v.y + 0.12, v.y + v.c.height - 0.08 ), limbPoint.z * 0.5 );
		return out;

	}

	boxHits( a, v, box ) {

		const x0 = a.facing > 0 ? a.x - 0.15 : a.x - box[ 0 ], x1 = a.facing > 0 ? a.x + box[ 0 ] : a.x + 0.15;
		v.hurtbox( BOX );
		return x1 >= BOX[ 0 ] && x0 <= BOX[ 1 ] && a.y + box[ 2 ] >= BOX[ 2 ] && a.y + box[ 1 ] <= BOX[ 3 ];

	}

	canHit( v ) { return v.invul <= 0 && ! v.juggleOut && ! UNHITTABLE.has( v.state ) && v.state !== 'teleport'; }

	blocks( v, fromX, height ) {

		if ( height === 'throw' || v.airborne || ! GUARDABLE.has( v.state ) || v.hp <= 0 ) return false;
		const pad = v.pad, back = fromX > v.x ? 'left' : 'right';
		if ( ! pad.is( 'guard' ) && ! pad.is( back ) && v.state !== 'blockstun' ) return false;
		const low = pad.is( 'down' );
		return height === 'low' ? low : height === 'overhead' ? ! low : true;

	}

	// ---- contact --------------------------------------------------------------------------------

	// attract mode keeps rounds close: whoever is behind hits harder
	rate( a ) { return this.damageRate * a.opp.c.taken * ( 1 + this.comeback * Math.max( 0, a.opp.hp - a.hp ) / MAX_HP ); }

	block( a, v, o ) {

		const kind = o.kind, chip = o.chip ?? ( kind === 'special' ? 0.12 : kind === 'super' ? 0.18 : 0 );
		const dirX = o.fromX !== undefined ? ( v.x >= o.fromX ? 1 : - 1 ) : a.facing;
		if ( chip ) v.hp = Math.max( this.training ? 1 : ( o.lethalChip ? 0 : 1 ), v.hp - o.damage * chip * this.damageRate );
		v.guard -= o.guard ?? 10;
		v.face();
		v.endMove();
		v.go( 'blockstun' ); v.stun = o.blockstun ?? 14;
		v.vx = dirX * ( o.push ?? 4 );
		v.crouching = v.pad.is( 'down' );
		v.play( v.crouching ? 'crouchBlock' : 'blockHit', { fade: 0.02, restart: true } );
		// against the wall the pushback goes to the attacker instead
		if ( ! o.ranged && Math.abs( v.x ) > STAGE_X - v.c.half - 0.05 && ! a.airborne ) a.vx -= dirX * ( o.push ?? 4 ) * 0.9;
		v.meter = Math.min( MAX_METER, v.meter + 0.04 * this.meterRate );
		a.meter = Math.min( MAX_METER, a.meter + ( o.meter ?? 0.08 ) * 0.5 * this.meterRate );
		const pos = o.pos ?? this.contactPoint( v, v.pos( 1.25 ) );
		pos.x = v.x - dirX * v.c.half * 0.8;
		this.emit( 'block', { attacker: a.i, victim: v.i, pos, dir: new THREE.Vector3( dirX, 0, 0 ), power: o.power ?? 0.3, kind } );
		this.stats?.count( 'block', o.move );
		if ( v.guard <= 0 ) {

			v.guard = 0;
			v.go( 'guardbreak' ); v.vx = dirX * 3;
			v.play( 'guardBreak', { fade: 0.03, restart: true } );
			v.view.setExpression( 'hurt' );
			v.tag = { text: 'GUARD BREAK', t: 0 };
			this.stop( 130 ); this.shake( 0.6, 0.3 );
			this.stats?.count( 'guardbreak', 'guardbreak' );

		} else this.stop( Math.min( 90, ( o.hitstop ?? 60 ) * 0.75 ) );
		this.shake( ( o.power ?? 0.3 ) * 0.3, 0.14 );

	}

	/**
	 * o: damage, hitstun, push, power, kind, move, pos, limb, launch {vx,vy}, knockdown, spike, hitstop, meter, juggle, minScale, fromX, noCounter, ranged, height
	 */
	hit( a, v, o ) {

		const dirX = o.fromX !== undefined ? ( v.x >= o.fromX ? 1 : - 1 ) : a.facing;
		const attacking = v.state === 'attack' && v.move;
		const counter = ! o.noCounter && !! attacking && v.mf < v.move.startup + v.move.active;
		const punish = ! o.noCounter && !! attacking && ! counter;

		// armour: take the hit, keep swinging
		if ( attacking && v.armor > 0 && v.mf >= 2 && v.mf <= v.move.startup + 2 && o.kind !== 'throw' && o.kind !== 'super' ) {

			v.armor --;
			v.hp = Math.max( 1, v.hp - o.damage * 0.55 * this.damageRate );
			v.view.setFlash( ARMOR, 1 );
			this.emit( 'hit', { attacker: a.i, victim: v.i, pos: o.pos, dir: new THREE.Vector3( dirX, 0.1, 0 ).normalize(), power: o.power * 0.7, kind: o.kind, move: o.move, launch: false, counter: false, combo: 1, damage: o.damage * 0.55, limb: o.limb } );
			this.stop( o.hitstop ?? 80 ); this.shake( o.power * 0.4, 0.18 );
			this.stats?.count( 'armor', o.move );
			return;

		}

		const already = REELING.has( v.state );
		if ( ! already ) {

			this.flushCombo( a );
			v.juggle = 0; v.wallUsed = false; v.bounceUsed = false; v.spiked = false;

		}

		a.combo ++; a.comboHold = 100;
		const scale = clamp( 1 - Math.max( 0, a.combo - 2 ) * 0.085, o.minScale ?? 0.25, 1 );
		const damage = Math.round( o.damage * scale * ( counter ? 1.25 : 1 ) * this.rate( a ) );
		a.comboDamage += damage;
		v.hp = Math.max( 0, v.hp - damage );
		v.recover = Math.max( v.hp, Math.min( v.recover, v.hp + damage * 0.6 ) );
		const gain = ( o.meter ?? 0.08 );
		if ( o.kind !== 'super' ) a.meter = Math.min( MAX_METER, a.meter + gain * this.meterRate );
		v.meter = Math.min( MAX_METER, v.meter + ( o.damage / 900 ) * this.meterRate );

		if ( v.state === 'charge' ) this.emit( 'charge:stop', { f: v.i } );
		const wasAir = v.airborne;
		v.endMove();
		v.armor = 0; v.crouching = false;
		let launch = o.launch ?? null;
		const air = wasAir || !! launch || o.knockdown || v.hp <= 0 || o.spike;
		if ( air ) {

			v.juggle += o.juggle ?? 1;
			if ( v.juggle > JUGGLE_LIMIT && o.kind !== 'super' ) v.juggleOut = true;
			v.go( 'launched' );
			v.stun = o.hitstun + ( counter ? 8 : 0 );
			v.y = Math.max( v.y, 0.02 );
			v.spiked = !! o.spike && wasAir;
			if ( v.hp <= 0 ) { v.vx = dirX * 6.5; v.vy = 6; } else if ( v.spiked ) { v.vx = dirX * 2; v.vy = - 15; } else if ( launch ) { v.vx = dirX * launch.vx; v.vy = launch.vy; } else if ( o.knockdown ) { v.vx = dirX * 1.8; v.vy = 3.4; } else {

				// air hits pop the victim up a little so the string can continue
				v.vx = dirX * ( o.push ?? 4 ) * ( o.power > 0.55 ? 1.5 : 0.45 ); v.vy = Math.max( 4.6 - v.juggle * 0.18, 2.4 );

			}

		} else {

			v.go( 'hitstun' );
			v.stun = o.hitstun + ( counter ? 8 : 0 );
			v.vx = dirX * ( o.push ?? 4 ) * ( counter ? 1.15 : 1 );
			if ( Math.abs( v.x ) > STAGE_X - v.c.half - 0.05 && ! o.ranged && ! a.airborne ) a.vx -= dirX * ( o.push ?? 4 ) * 0.85;

		}

		if ( ! a.airborne ) { /* grounded attackers stay planted */ } else if ( a.state === 'attack' ) { a.vy = Math.max( a.vy, o.spike ? 3 : 3.8 ); a.vx *= 0.6; }
		v.facing = - dirX;

		const clip = air ? 'launch' : o.height === 'low' ? 'hitLow' : o.power >= 0.55 ? 'hitHeavy' : 'hitHigh';
		v.play( clip, { fade: 0.02, restart: true } );
		v.view.setFlash( counter ? COUNTER : WHITE, 1 );
		v.view.setExpression( 'hurt' );
		v.view.setDamage( 1 - v.hp / MAX_HP );

		const dir = new THREE.Vector3( dirX, v.spiked ? - 1.2 : launch ? 0.95 : air ? 0.35 : 0.08, 0 ).normalize();
		const power = Math.min( 1, o.power + ( counter ? 0.1 : 0 ) );
		this.emit( 'hit', { attacker: a.i, victim: v.i, pos: o.pos, dir, power, kind: o.kind, move: o.move, launch: air && ( !! launch || v.spiked ), counter, combo: a.combo, damage, limb: o.limb } );
		this.stats?.hit( a.i, o.move, a.combo, damage, counter );
		if ( counter ) { a.tag = { text: 'COUNTER', t: 0 }; this.stats?.count( 'counter', o.move ); } else if ( punish && o.power > 0.3 ) a.tag = { text: 'PUNISH', t: 0 };
		this.stop( ( o.hitstop ?? 60 ) + ( counter ? 45 : 0 ) );
		this.shake( power * ( o.kind === 'super' ? 0.55 : 0.62 ), 0.12 + power * 0.2 );
		if ( counter && power > 0.4 ) this.slowmo( 0.45, 260 );
		if ( v.hp <= 0 && ! this.cine ) v.juggleOut = true;

	}

	/** Records a finished combo. */
	flushCombo( a ) {

		if ( a.combo > 0 ) this.stats?.combo( a.i, a.combo, a.comboDamage );
		a.combo = 0; a.comboDamage = 0;

	}

	comboEnd( v ) {

		v.juggleOut = false; v.juggle = 0;
		const a = v.opp;
		if ( a.combo > 0 ) { this.stats?.combo( a.i, a.combo, a.comboDamage ); a.lastCombo = a.combo; a.combo = 0; a.comboDamage = 0; }

	}

	// ---- moves ----------------------------------------------------------------------------------

	resolveAttacks() {

		let n = 0;
		for ( const a of this.fighters ) {

			const mv = a.move, v = a.opp;
			if ( a.state !== 'attack' || ! mv?.box || a.contact ) continue;
			if ( a.mf < mv.startup || a.mf >= mv.startup + mv.active || ! this.canHit( v ) || ! this.boxHits( a, v, mv.box ) ) continue;
			if ( mv.height === 'throw' && ( v.airborne || REELING.has( v.state ) || v.state === 'blockstun' || v.state === 'jumpsquat' ) ) continue;
			pending[ n ++ ] = a;

		}

		// decide both before applying, so that simultaneous blows trade
		const guarded = [ false, false ], mvs = [ pending[ 0 ]?.move, pending[ 1 ]?.move ], points = [];
		for ( let k = 0; k < n; k ++ ) {

			const a = pending[ k ], v = a.opp;
			guarded[ k ] = this.blocks( v, a.x, mvs[ k ].height );
			const limb = this.limbPos( a, a.limb );
			points[ k ] = this.contactPoint( v, limb );
			this.stats?.reach( mvs[ k ].id, limb.distanceTo( points[ k ] ) );

		}

		for ( let k = 0; k < n; k ++ ) {

			const a = pending[ k ], v = a.opp, mv = mvs[ k ];
			if ( mv.height === 'throw' ) { this.grab( a, v ); continue; }
			const o = { damage: mv.damage, hitstun: mv.hitstun, blockstun: mv.blockstun, push: mv.push, power: mv.power, kind: mv.kind, move: mv.id, pos: points[ k ], limb: a.limb, launch: mv.launch, knockdown: mv.knockdown, spike: mv.spike, hitstop: mv.hitstop, meter: mv.meter, juggle: mv.juggle, guard: mv.guard, chip: mv.chip, height: mv.height };
			a.contact = guarded[ k ] ? 'block' : 'hit';
			if ( guarded[ k ] ) this.block( a, v, o ); else this.hit( a, v, o );

		}

	}

	grab( a, v ) {

		a.contact = 'hit';
		if ( v.state === 'charge' ) this.emit( 'charge:stop', { f: v.i } );
		v.endMove();
		v.go( 'thrown' ); v.vx = 0;
		v.play( 'hitHeavy', { fade: 0.05, restart: true } );
		a.thrown = { t: 0 };
		this.stop( 60 );
		this.stats?.count( 'grab', 'throw' );

	}

	updateThrow( a ) {

		const v = a.opp;
		if ( ! a.thrown ) return;
		if ( v.state !== 'thrown' || a.state !== 'attack' ) { a.thrown = null; if ( v.state === 'thrown' ) v.neutral(); return; }
		const t = ++ a.thrown.t;
		if ( t <= 8 && v.pad.take( 'light' ) && v.pad.take( 'medium' ) ) {

			// throw escape
			a.thrown = null;
			const pos = a.pos( 1.2, 0.5 );
			this.emit( 'clash', { pos, power: 0.45 } ); this.stop( 90 ); this.shake( 0.35, 0.2 );
			for ( const f of [ a, v ] ) { f.endMove(); f.go( 'recoil' ); f.stun = 18; f.vx = - f.facing * 5; f.play( 'blockHit', { restart: true, fade: 0.02 } ); }
			this.stats?.count( 'tech', 'throw' );
			return;

		}

		v.x += ( a.x + a.facing * 0.8 - v.x ) * 0.3;
		if ( t === 20 ) {

			a.thrown = null;
			const pos = v.pos( 1.1 );
			this.hit( a, v, { damage: a.moves.throw.damage, hitstun: 30, push: 6, power: 0.7, kind: 'throw', move: 'throw', pos, limb: 'handR', launch: { vx: 5.5, vy: 6.5 }, hitstop: 110, meter: 0.2, noCounter: true, minScale: 1 } );

		}

	}

	// ---- projectiles ----------------------------------------------------------------------------

	fire( a ) {

		const P = PROJECTILE[ a.i ];
		const pos = a.pos( a.airborne ? 0.9 : P.height - ( a.i ? 0.15 : 0.05 ), 0.85 );
		const vel = new THREE.Vector3( a.facing * P.speed, a.airborne ? Math.min( 0, P.up - 2 ) : P.up, 0 );
		if ( P.gravity && ! a.airborne ) {

			// lob it so that it comes down on where the opponent stands
			const reach = Math.max( 0.3, Math.abs( a.opp.x - pos.x ) );
			vel.x = a.facing * clamp( reach * 1.5 + 4, 7, 13 );
			const time = reach / Math.abs( vel.x );
			vel.y = clamp( ( a.opp.y + 1.0 - pos.y + 0.5 * P.gravity * time * time ) / time, -1.5, 4.5 );

		}
		const p = { id: this.nextId ++, f: a.i, kind: P.kind, pos, vel, radius: P.radius, power: P.power, alive: true, age: 0, data: P };
		this.projectiles.push( p );
		a.shotCooldown = P.startup + 30;
		this.emit( 'projectile:spawn', { p } );
		this.stats?.count( 'projectile', P.kind );

	}

	killProjectile( p, victim, blocked ) {

		if ( ! p.alive ) return;
		p.alive = false;
		this.emit( 'projectile:hit', { p, pos: p.pos.clone(), victim, blocked } );
		this.emit( 'projectile:end', { p } );

	}

	updateProjectiles() {

		const list = this.projectiles;
		for ( const p of list ) {

			if ( ! p.alive ) continue;
			p.age += TICK;
			p.vel.y -= p.data.gravity * TICK;
			p.pos.addScaledVector( p.vel, TICK );
			const owner = this.fighters[ p.f ], v = owner.opp;
			for ( const q of list ) {

				if ( q === p || ! q.alive || q.f === p.f || q.pos.distanceTo( p.pos ) > p.radius + q.radius + 0.15 ) continue;
				const pos = tmpA.copy( p.pos ).lerp( q.pos, 0.5 ).clone();
				this.killProjectile( p, null, false ); this.killProjectile( q, null, false );
				this.emit( 'clash', { pos, power: 0.75 } ); this.stop( 80 ); this.shake( 0.45, 0.25 );
				this.stats?.count( 'clash', 'projectile' );
				break;

			}

			if ( ! p.alive ) continue;
			v.hurtbox( BOX );
			const inside = p.pos.x + p.radius > BOX[ 0 ] && p.pos.x - p.radius < BOX[ 1 ] && p.pos.y + p.radius > BOX[ 2 ] && p.pos.y - p.radius < BOX[ 3 ];
			if ( inside && this.canHit( v ) ) {

				const D = p.data, o = { damage: D.damage, hitstun: D.hitstun, blockstun: D.blockstun, push: D.push, power: D.power, kind: 'special', move: p.kind, pos: p.pos.clone(), limb: 'body', hitstop: D.hitstop, meter: 0.1, juggle: 2, fromX: p.pos.x - p.vel.x * 0.2, noCounter: false, ranged: true, height: 'mid', guard: 14 };
				const guarded = this.blocks( v, o.fromX, 'mid' );
				this.killProjectile( p, v.i, guarded );
				if ( guarded ) this.block( owner, v, o ); else this.hit( owner, v, o );

			} else if ( p.pos.y < p.radius * 0.5 ) { this.shake( 0.2, 0.2 ); this.killProjectile( p, null, false ); } else if ( p.age > p.data.life || Math.abs( p.pos.x ) > STAGE_X + 1.5 ) { p.alive = false; this.emit( 'projectile:end', { p } ); }

		}

		for ( let i = list.length - 1; i >= 0; i -- ) if ( ! list[ i ].alive ) list.splice( i, 1 );

	}

	// ---- supers ---------------------------------------------------------------------------------

	startSuper( f ) {

		if ( this.cine || this.supers[ f.i ] || f.airborne || f.hp <= 0 ) return false;
		f.meter -= 1;
		f.endMove();
		this.supers[ f.i ] = new BeamSuper( this, f );
		this.stats?.count( 'super', f.c.super.name );
		return true;

	}

	startUltimate( f ) {

		if ( this.cine || this.supers[ 0 ] || this.supers[ 1 ] || f.airborne || f.hp <= 0 ) return false;
		const v = f.opp;
		if ( v.hp <= 0 || UNHITTABLE.has( v.state ) || v.y > 2.2 ) return false;
		f.meter -= 3;
		f.endMove();
		this.cine = new Ultimate( this, f );
		this.stats?.count( 'ultimate', f.c.ultimate.name );
		return true;

	}

	// ---- tick -----------------------------------------------------------------------------------

	separate() {

		const [ a, b ] = this.fighters;
		const solid = ( f ) => f.state !== 'thrown' && f.state !== 'teleport' && f.state !== 'ko' && f.state !== 'cine';
		let dx = b.x - a.x;
		const min = a.c.half + b.c.half;
		if ( solid( a ) && solid( b ) && Math.abs( dx ) < min && Math.abs( a.y - b.y ) < 1.25 ) {

			const sign = dx > 0.001 ? 1 : dx < - 0.001 ? - 1 : a.facing;
			const push = ( min - Math.abs( dx ) ) * sign;
			a.x -= push * 0.5; b.x += push * 0.5;
			// whoever is pinned against a wall stays there, the other one moves out
			for ( const [ p, q, s ] of [ [ a, b, sign ], [ b, a, - sign ] ] ) {

				const lim = STAGE_X - p.c.half;
				if ( Math.abs( p.x ) > lim ) { p.x = Math.sign( p.x ) * lim; q.x = p.x + s * min; }

			}

		}

		dx = b.x - a.x;
		if ( Math.abs( dx ) > MAX_GAP ) {

			const over = ( Math.abs( dx ) - MAX_GAP ) * Math.sign( dx ) * 0.5;
			a.x += over; b.x -= over;

		}

	}

	step() {

		this.tick ++;
		const F = this.fighters;
		for ( const f of F ) { f.px = f.x; f.py = f.y; f.pad.sample( this.tick ); if ( f.tag && ++ f.tag.t > 60 ) f.tag = null; }

		if ( this.cine ) this.cine.update();
		else if ( this.freeze.t > 0 ) {

			// super flash: only the caster moves
			this.freeze.t --;
			this.supers[ this.freeze.owner ]?.update();
			// what the frozen player presses during the flash is still there when it ends
			for ( const e of F[ 1 - this.freeze.owner ].pad.buffer ) if ( ! e.used ) e.t ++;

		} else {

			for ( const f of F ) f.update();
			for ( const s of this.supers ) s?.update();
			for ( const f of F ) f.integrate();
			this.separate();
			for ( const f of F ) this.updateThrow( f );
			this.resolveAttacks();
			this.updateProjectiles();
			clashBeams( this );
			for ( const s of this.supers ) s?.strike();

		}

		for ( const f of F ) {

			f.pad.after();
			if ( f.combo > 0 && f.opp.state !== 'hitstun' && f.opp.state !== 'launched' && f.opp.state !== 'thrown' && ! this.cine && ! this.supers[ f.i ] && -- f.comboHold <= 70 ) this.flushCombo( f );
			if ( this.training ) {

				f.meter = MAX_METER;
				if ( f.inNeutral && f.opp.inNeutral ) { f.hp = Math.min( MAX_HP, f.hp + 12 ); f.recover = f.hp; }
				f.hp = Math.max( 1, f.hp );

			}

		}

		for ( const b of this.beams ) b.time += TICK;
		for ( let i = this.beams.length - 1; i >= 0; i -- ) if ( this.beams[ i ].phase === 'end' && this.beams[ i ].time > 0.4 ) this.beams.splice( i, 1 );

	}

}

const pending = [ null, null ];
const WHITE = new THREE.Color( 1, 1, 1 ), BLACK = new THREE.Color( 0, 0, 0 ), COUNTER = new THREE.Color( 1, 0.35, 0.2 ), ARMOR = new THREE.Color( 1, 0.7, 0.2 );
