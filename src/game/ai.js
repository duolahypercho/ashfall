// The computer opponent. It plays through a Pad like a person does, sees the opponent a reaction time late, and runs combo routes off real contact.
import { TICK, STAGE_X } from './constants.js';

export const LEVELS = [
	{ name: 'easy', delay: 26, block: 0.22, combo: 0.3, aggr: 0.4, antiAir: 0.15, punish: 0.2, think: 24 },
	{ name: 'normal', delay: 19, block: 0.45, combo: 0.65, aggr: 0.55, antiAir: 0.4, punish: 0.45, think: 17 },
	{ name: 'hard', delay: 14, block: 0.7, combo: 0.9, aggr: 0.68, antiAir: 0.65, punish: 0.75, think: 12 },
	{ name: 'brutal', delay: 10, block: 0.85, combo: 0.97, aggr: 0.78, antiAir: 0.85, punish: 0.9, think: 8 }
];
// attract mode: a lot of offence and just enough defence
export const SHOW = { name: 'show', delay: 16, block: 0.34, combo: 0.98, aggr: 0.85, antiAir: 0.55, punish: 0.75, think: 10 };

// steps: button, optional direction held with it
const L = { b: 'light' }, M = { b: 'medium' }, H = { b: 'heavy' }, UPPER = { b: 'heavy', d: 'down' }, SWEEP = { b: 'medium', d: 'down' }, AXE = { b: 'medium', d: 'fwd' };
const UP = { b: 'up' }, SHOT = { b: 'projectile' }, SUPER = { b: 'super', cost: 1 }, ULT = { b: 'ultimate', cost: 3 };

const ROUTES = [
	// RAIKEN: long strings
	[
		{ w: 3, s: [ L, L, M, H, SHOT ] },
		{ w: 5, s: [ L, L, M, UPPER, UP, L, L, M, H ] },
		{ w: 3, s: [ M, UPPER, UP, L, M, H ] },
		{ w: 2, s: [ L, L, M, H, SUPER ] },
		{ w: 2, s: [ L, L, UPPER, UP, L, L, H ] },
		{ w: 1, s: [ SWEEP, SHOT ] },
		{ w: 1, s: [ AXE ] },
		{ w: 2, s: [ L, L, M, ULT ] }
	],
	// ENMA: shorter, heavier
	[
		{ w: 3, s: [ L, M, H ] },
		{ w: 4, s: [ L, M, UPPER, UP, L, M, H ] },
		{ w: 3, s: [ H, SHOT ] },
		{ w: 2, s: [ L, L, M, H, SUPER ] },
		{ w: 2, s: [ M, UPPER, UP, M, H ] },
		{ w: 2, s: [ SWEEP ] },
		{ w: 2, s: [ AXE ] },
		{ w: 2, s: [ L, M, H, ULT ] }
	]
];
const AIR_ROUTE = [ L, M, H ];

export class AI {

	constructor( sim, i ) {

		this.sim = sim; this.i = i;
		this.level = SHOW;
		this.hist = Array.from( { length: 64 }, () => ( {} ) );
		this.reset();

	}

	reset() {

		this.route = null; this.intent = 'approach'; this.intentT = 0; this.guardT = 0; this.guardLow = false;
		this.seen = - 1; this.seenShot = - 1; this.seenBeam = null; this.quiet = 0; this.mood = 'rush'; this.moodT = 0; this.meterT = 0; this.plan = null;
		for ( const h of this.hist ) h.state = 'idle';

	}

	get me() { return this.sim.fighters[ this.i ]; }
	chance( p ) { return this.sim.rng() < p; }
	rand( a, b ) { return a + this.sim.rng() * ( b - a ); }

	observe() {

		const o = this.me.opp, h = this.hist[ this.sim.tick % 64 ];
		h.state = o.state; h.x = o.x; h.y = o.y; h.move = o.move?.id ?? null; h.mf = o.mf; h.id = o.move ? this.sim.tick - o.mf : - 1;
		h.startup = o.move?.startup ?? 0; h.recovery = o.move?.recovery ?? 0; h.active = o.move?.active ?? 0; h.height = o.move?.height ?? 'mid';
		return this.hist[ ( this.sim.tick - this.level.delay + 640 ) % 64 ];

	}

	update() {

		const sim = this.sim, me = this.me, o = me.opp, pad = sim.pad( this.i ), L_ = this.level;
		const past = this.observe();
		const dx = o.x - me.x, dist = Math.abs( dx ), fwd = dx >= 0 ? 'right' : 'left', back = dx >= 0 ? 'left' : 'right';
		const hold = ( ...on ) => { for ( const a of [ 'left', 'right', 'up', 'down', 'guard', 'charge' ] ) if ( on.includes( a ) ) pad.held.add( a ); else pad.held.delete( a ); };
		this.quiet ++;
		if ( o.reeling || me.reeling || sim.projectiles.length || sim.beams.length || sim.cine ) this.quiet = 0;
		if ( this.meterT > 0 ) this.meterT --;
		if ( sim.cine ) {

			// the only choice during an ultimate is whether to guard the rush
			if ( sim.cine.v === me ) { if ( sim.cine.t === 30 ) this.guardUlt = this.chance( L_.block * 0.55 ); hold( ...( this.guardUlt && sim.cine.t > 56 && sim.cine.t < 72 ? [ 'guard' ] : [] ) ); }
			return;

		}

		if ( o.state === 'ko' || me.state === 'ko' || me.hp <= 0 || o.hp <= 0 ) { hold(); return; }

		// ---- forced situations
		const clash = sim.clashState && sim.supers[ this.i ];
		if ( clash ) { if ( this.chance( 0.1 + L_.aggr * 0.1 ) ) pad.press( 'light' ); return; }
		if ( me.state === 'thrown' ) { hold(); if ( me.t === 5 && this.chance( L_.block * 0.6 ) ) { pad.press( 'light' ); pad.press( 'medium' ); } return; }
		if ( me.state === 'launched' ) { hold(); this.route = null; if ( me.stun === 0 && this.chance( L_.block * 0.06 ) ) pad.press( 'up' ); return; }
		if ( me.state === 'knockdown' || me.state === 'getup' ) {

			this.route = null;
			if ( me.state === 'knockdown' && me.t === 28 ) this.wake = sim.rng();
			const w = this.wake ?? 1;
			if ( w < 0.2 ) hold( back ); else if ( w < 0.3 ) hold( fwd ); else if ( w < 0.3 + L_.aggr * 0.25 && me.state === 'getup' && me.t === 14 ) { hold( 'down' ); pad.press( 'heavy' ); } else hold( ...( w > 0.75 ? [ 'guard' ] : [] ) );
			return;

		}

		if ( me.state === 'hitstun' || me.state === 'guardbreak' ) { this.route = null; hold(); return; }

		// ---- running a combo
		if ( this.route && this.runRoute( pad, hold, fwd, dist ) ) return;

		// ---- defence, on information that is `delay` frames old
		if ( past.state === 'attack' && past.id !== this.seen && past.move !== 'fireball' && Math.abs( past.x - me.x ) < 2.6 ) {

			this.seen = past.id;
			const already = this.guardT > 0 || me.state === 'blockstun';
			if ( this.chance( already ? Math.min( 0.95, L_.block * 1.5 ) : L_.block ) ) {

				this.guardT = Math.max( 16, past.startup + past.active + 14 - L_.delay );
				const right = this.chance( 0.35 + L_.block * 0.6 );
				this.guardLow = past.height === 'low' ? right : past.height === 'overhead' ? ! right : this.chance( 0.25 );

			} else if ( this.chance( 0.12 ) && dist < 1.8 ) pad.press( this.chance( 0.6 ) ? 'dash' : 'teleport' );

		}

		if ( me.state === 'blockstun' ) { if ( this.guardT < 4 && this.chance( L_.block ) ) this.guardT = 10; }
		if ( this.guardT > 0 ) {

			this.guardT --;
			hold( ...( this.guardLow ? [ 'guard', 'down' ] : [ 'guard' ] ) );
			return;

		}

		// projectiles
		const shot = sim.projectiles.find( ( p ) => p.alive && p.f !== this.i && ( me.x - p.pos.x ) * p.vel.x > 0 );
		if ( shot ) {

			const eta = Math.abs( shot.pos.x - me.x ) / Math.abs( shot.vel.x );
			if ( shot.id !== this.seenShot && shot.age > L_.delay * TICK * 0.6 && eta < 0.55 ) {

				this.seenShot = shot.id;
				const r = sim.rng();
				if ( r < L_.block * 0.5 ) this.guardT = Math.ceil( eta * 60 ) + 6, this.guardLow = false;
				else if ( r < 0.62 ) { hold( fwd ); pad.press( 'up' ); this.intent = 'jumpin'; this.intentT = 40; return; }
				else if ( r < 0.75 ) { hold(); pad.press( 'projectile' ); return; }
				else if ( r < 0.84 && me.meter >= 0.5 ) { pad.press( 'teleport' ); return; }

			}

		}

		// an incoming super: answer it, get behind it, or hold on
		const beam = sim.supers[ 1 - this.i ];
		if ( beam && this.seenBeam !== beam && beam.t >= 30 ) {

			this.seenBeam = beam;
			const r = sim.rng();
			if ( me.meter >= 1 && r < ( L_ === SHOW ? 0.6 : L_.punish * 0.45 ) ) { hold(); pad.press( 'super' ); return; }
			if ( r < 0.72 && me.meter >= 0.5 ) { this.plan = { t: sim.tick + 26, a: 'teleport' }; } else this.guardT = 90, this.guardLow = false;

		}

		if ( this.plan && sim.tick >= this.plan.t ) { pad.press( this.plan.a ); this.plan = null; this.intent = 'poke'; this.intentT = 30; return; }
		if ( beam && this.plan ) { hold(); return; }

		if ( ! me.canAct && me.state !== 'charge' ) return;

		// teleported in: strike at once
		if ( me.state === 'teleport' ) { if ( me.t >= 9 ) this.startRoute( pad, hold, fwd, dist ); return; }

		// ---- in the air
		if ( me.airborne ) {

			if ( dist < 1.9 && Math.abs( o.y - me.y ) < 1.5 && this.chance( 0.3 ) ) { this.route = { s: AIR_ROUTE, i: 0, wait: 0 }; this.runRoute( pad, hold, fwd, dist ); } else if ( dist > 3 && me.vy < 2 && this.chance( 0.015 * L_.aggr ) ) pad.press( this.chance( 0.5 ) ? 'dash' : 'projectile' );
			return;

		}

		// ---- anti-air
		if ( past.y > 0.45 && dist < 2.1 && o.y > 0.3 && o.y < 2.4 && ! o.reeling && this.chance( L_.antiAir * 0.22 ) ) { hold( 'down' ); pad.press( 'heavy' ); this.route = null; return; }
		// ---- whiff punish
		if ( past.state === 'attack' && past.mf > past.startup + past.active && o.state === 'attack' && ! o.contact && o.mf > o.move.startup && dist < 3.2 && this.chance( L_.punish * 0.3 ) ) {

			if ( dist > 1.6 ) { pad.press( 'dash' ); hold( fwd ); this.intent = 'poke'; this.intentT = 25; } else this.startRoute( pad, hold, fwd, dist );
			return;

		}

		// ---- meter
		const free = ! o.reeling && o.state !== 'knockdown' && o.state !== 'getup' && o.y < 1;
		const eager = L_ === SHOW ? 1 : L_.aggr * 0.5;
		if ( me.meter >= 3 && free && dist < 6 && o.state !== 'block' && this.meterT === 0 && this.chance( 0.03 * eager ) ) { hold(); pad.press( 'ultimate' ); this.meterT = 90; return; }
		if ( me.meter >= 1 && me.meter < 3 && free && dist > 2 && dist < 9 && this.meterT === 0 && this.chance( ( o.state === 'attack' ? 0.03 : 0.0045 ) * eager * ( this.mood === 'zone' ? 2 : 1 ) ) ) { hold(); pad.press( 'super' ); this.meterT = 260; return; }

		// ---- director: keep the fight moving
		if ( L_ === SHOW && this.quiet > 75 && this.chance( 0.08 ) ) {

			this.quiet = 0;
			const r = sim.rng();
			if ( r < 0.3 && me.meter >= 0.5 ) { pad.press( 'teleport' ); return; }
			if ( r < 0.65 ) { pad.press( 'dash' ); hold( fwd ); this.intent = 'poke'; this.intentT = 40; return; }
			if ( r < 0.8 ) { hold( fwd ); pad.press( 'up' ); this.intent = 'jumpin'; this.intentT = 40; return; }
			hold(); pad.press( 'projectile' ); return;

		}

		if ( -- this.moodT <= 0 ) {

			const r = sim.rng();
			this.mood = r < L_.aggr * 0.7 ? 'rush' : r < 0.82 ? 'zone' : 'patient';
			this.moodT = Math.floor( this.rand( 240, 560 ) );

		}

		if ( -- this.intentT <= 0 ) this.think( dist, o );
		this.act( pad, hold, fwd, back, dist, o );

	}

	think( dist, o ) {

		const me = this.me, L_ = this.level, sim = this.sim, r = sim.rng();
		this.intentT = Math.floor( this.rand( L_.think, L_.think * 3 ) );
		if ( o.state === 'knockdown' || o.state === 'getup' ) {

			// wake-up pressure, or take the time to power up
			this.intent = me.meter < 2 && r < 0.35 ? 'charge' : r < 0.75 ? 'approach' : 'retreat';
			if ( this.intent === 'charge' ) this.intentT = 50;
			return;

		}

		const zone = this.mood === 'zone';
		if ( dist > 4.2 ) {

			if ( me.meter < ( zone ? 2.4 : 1.4 ) && r < ( zone ? 0.32 : 0.14 ) ) { this.intent = 'charge'; this.intentT = Math.floor( this.rand( 50, 130 ) ); } else if ( r < ( zone ? 0.6 : 0.28 ) ) this.intent = 'shoot';
			else if ( r < 0.8 ) this.intent = 'dashin';
			else if ( r < 0.9 && me.meter >= 0.5 ) this.intent = 'teleport';
			else this.intent = 'jumpin';

		} else if ( dist > 1.8 ) {

			if ( zone && r < 0.35 ) this.intent = 'shoot';
			else if ( r < L_.aggr * 0.45 ) this.intent = 'dashin';
			else if ( r < L_.aggr * 0.68 ) this.intent = 'jumpin';
			else if ( r < L_.aggr * 0.68 + 0.22 ) this.intent = 'approach';
			else if ( r < L_.aggr * 0.68 + 0.34 ) this.intent = 'poke';
			else this.intent = ( this.mood === 'patient' || zone ) && dist < 3.2 ? 'retreat' : 'dashin';

		} else {

			if ( r < L_.aggr ) this.intent = 'attack';
			else if ( r < L_.aggr + 0.07 ) this.intent = 'throw';
			else if ( r < L_.aggr + 0.13 ) this.intent = 'retreat';
			else this.intent = 'wait';

		}

	}

	act( pad, hold, fwd, back, dist, o ) {

		const me = this.me;
		const cornered = Math.abs( me.x ) > STAGE_X - 1.6 && Math.sign( me.x ) === ( back === 'right' ? 1 : - 1 );
		switch ( this.intent ) {

			case 'approach':
				hold( fwd );
				if ( dist < 1.6 ) this.intentT = 0;
				break;
			case 'dashin':
				hold( fwd ); if ( me.state !== 'dash' && dist > 2.2 ) pad.press( 'dash' );
				if ( dist < 1.9 ) { if ( this.chance( 0.75 ) ) this.startRoute( pad, hold, fwd, dist ); this.intentT = 0; }
				break;
			case 'jumpin':
				hold( fwd, 'up' ); if ( ! me.airborne && me.state !== 'jumpsquat' && dist < 4.5 ) { pad.press( 'up' ); this.intent = 'approach'; }
				break;
			case 'retreat':
				if ( cornered ) { hold( fwd ); pad.press( me.meter >= 0.5 && this.chance( 0.4 ) ? 'teleport' : 'up' ); this.intent = 'jumpin'; break; }
				hold( back ); if ( this.intentT === 8 && this.chance( 0.3 ) ) pad.press( 'dash' );
				break;
			case 'charge':
				if ( dist < 2.8 || me.meter >= 3 ) { this.intentT = 0; hold(); } else hold( 'charge' );
				break;
			case 'shoot':
				hold(); if ( me.shotCooldown === 0 ) pad.press( 'projectile' ); this.intent = 'wait'; this.intentT = 24;
				break;
			case 'teleport':
				hold(); pad.press( 'teleport' ); this.intent = 'wait'; this.intentT = 20;
				break;
			case 'poke':
				if ( dist < 2.1 ) { this.startRoute( pad, hold, fwd, dist ); this.intentT = 0; } else hold( fwd );
				break;
			case 'attack':
				if ( dist > 1.7 ) hold( fwd ); else { this.startRoute( pad, hold, fwd, dist ); this.intentT = 0; }
				break;
			case 'throw':
				if ( dist > 1.0 ) hold( fwd ); else { hold(); pad.press( 'light' ); pad.press( 'medium' ); this.intent = 'wait'; this.intentT = 30; }
				break;
			default:
				hold( ...( this.chance( 0.5 ) && o.state === 'attack' ? [ 'guard' ] : [] ) );

		}

	}

	startRoute( pad, hold, fwd, dist ) {

		const me = this.me;
		if ( dist > 2.0 || me.airborne ) return;
		const list = ROUTES[ this.i ].filter( ( r ) => me.meter + 0.2 >= ( r.s[ r.s.length - 1 ].cost ?? 0 ) );
		// when the bar is full the route that spends it comes first
		for ( const r of list ) r.p = r.w * ( r.s[ r.s.length - 1 ].cost ? ( this.level === SHOW ? 3 : 1.4 ) : 1 );
		let total = list.reduce( ( a, r ) => a + r.p, 0 ) * this.sim.rng(), pick = list[ 0 ];
		for ( const r of list ) if ( ( total -= r.p ) <= 0 ) { pick = r; break; }
		this.route = { s: pick.s, i: 0, wait: 0 };
		this.runRoute( pad, hold, fwd, dist );

	}

	/** Presses the next button of a route when the previous one has connected. Returns true while the route owns the controls. */
	runRoute( pad, hold, fwd, dist ) {

		const me = this.me, o = me.opp, r = this.route;
		if ( ++ r.wait > 55 ) { this.route = null; return false; }
		const step = r.s[ r.i ], prev = r.s[ r.i - 1 ];
		const dirs = step?.d === 'down' ? [ 'down' ] : step?.d === 'fwd' ? [ fwd ] : [];
		if ( r.pressed ) {

			// keep the direction held until the move actually starts
			const started = step.b === 'up' ? me.airborne || me.state === 'jumpsquat' : step.b === 'super' ? !! this.sim.supers[ this.i ] : me.move && me.move !== r.from;
			if ( started ) { r.i ++; r.wait = 0; r.pressed = false; r.from = null; if ( r.i >= r.s.length ) { this.route = null; return false; } return true; }
			hold( ...dirs );
			if ( r.wait > 26 ) { this.route = null; return false; }
			return true;

		}

		hold( ...dirs );
		let ready = false;
		if ( r.i === 0 ) ready = me.canAct;
		else if ( prev.b === 'up' ) ready = me.airborne && me.state === 'air' && dist < 2.1 && Math.abs( o.y - me.y ) < 1.5;
		else if ( me.state === 'attack' && me.contact && me.mf > me.move.startup ) {

			// blocked strings are not finished into thin air
			if ( me.contact === 'block' && ( step.b === 'up' || step.cost || this.chance( 0.5 ) ) ) { this.route = null; return false; }
			if ( ! this.chance( this.level.combo ) ) { this.route = null; return false; }
			ready = true;

		} else if ( me.state !== 'attack' && me.state !== 'super' && r.wait > 3 ) { this.route = null; return false; }

		if ( ready ) {

			r.from = me.move; r.pressed = true; r.wait = 0;
			pad.press( step.b );

		}

		return true;

	}

}
