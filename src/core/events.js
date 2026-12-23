// Event bus. Gameplay emits, every presentation system (VFX, dirt, post, HUD, audio) subscribes in its own reactions file.
// All positions are THREE.Vector3 in world metres, `f` is a fighter index (0 or 1).
//
// MATCH    'match:intro' {}                         'round:start' {round}            'round:fight' {round}
//          'round:end' {winner, perfect, ko}        'match:end' {winner}             'match:reset' {}
// MOVES    'move:start' {f, move, kind}             'move:active' {f, move, limb}    'move:end' {f, move}
//          limb: 'handL'|'handR'|'footL'|'footR'|'body'       kind: 'light'|'medium'|'heavy'|'special'|'super'|'throw'
// CONTACT  'hit' {attacker, victim, pos, dir, power, kind, move, launch, counter, combo, damage, limb}
//          power 0..1 (light ~0.2, heavy ~0.6, super 1). dir = unit vector the victim is pushed along.
//          'block' {attacker, victim, pos, dir, power, kind}       'whiff' {f, move, pos}      'clash' {pos, power, hold?, size?}  (hold: a small pulse of a beam clash under way; size: 0..1 of the usual)
// MOTION   'footstep' {f, pos, speed}   'jump' {f, pos}   'land' {f, pos, speed}   'dash' {f, pos, dir}   'backdash' {f, pos, dir}
//          'airdash' {f, pos, dir}      'teleport' {f, from, to}
//          'knockdown' {f, pos, speed}  'groundbounce' {f, pos, speed}  'wallbounce' {f, pos, dir, speed}  'slide' {f, pos, dir, speed}
// ENERGY   'charge:start' {f}   'charge:stop' {f}   'powerup' {f, pos}
//          'projectile:spawn' {p}   'projectile:hit' {p, pos, victim|null, blocked}   'projectile:end' {p}
//             p = {id, f, kind:'orb'|'wave'|'spear', pos, vel, radius, power, alive}   live object, read p.pos every frame
//          'beam:charge' {b}   'beam:start' {b}   'beam:hit' {b, pos, victim}   'beam:end' {b}
//             b = {id, f, kind:'super'|'ultimate', origin, dir, length, radius, power, phase:'charge'|'fire'|'end', time}   live object
// SUPER    'super:start' {f, name, title, tier}   'super:beat' {f, beat, pos}   'super:end' {f}
//             tier 1 = super (1 bar), 2 = ultimate (3 bars). beat = choreography label, for example 'charge','rush','launch','slam','beam','finish'
// TIME     'hitstop' {ms}   'slowmo' {scale, ms}
// CAMERA   'camera:cut' {}  (temporal passes reset their history)   'shake' {amp, dur}
// UI       'ui:confirm' {}  'ui:move' {}  'setting' {key, value}

export class EventBus {

	constructor() { this.map = new Map(); this.any = new Set(); this.log = []; }

	on( type, fn ) {

		if ( type === '*' ) { this.any.add( fn ); return () => this.any.delete( fn ); }
		if ( ! this.map.has( type ) ) this.map.set( type, new Set() );
		this.map.get( type ).add( fn );
		return () => this.map.get( type ).delete( fn );

	}

	emit( type, payload = {} ) {

		const set = this.map.get( type );
		if ( set ) for ( const fn of set ) { try { fn( payload, type ); } catch ( e ) { console.error( `[events] handler for "${ type }" failed`, e ); } }
		for ( const fn of this.any ) { try { fn( payload, type ); } catch ( e ) { console.error( e ); } }
		this.log.push( type );
		if ( this.log.length > 200 ) this.log.shift();

	}

}
