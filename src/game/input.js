// Input: rebindable keys and gamepads feed one Pad per player. The AI drives its own Pads through the same calls, so both paths are exercised by the same tests.
import { BUFFER } from './constants.js';

export const ACTIONS = [ 'left', 'right', 'up', 'down', 'light', 'medium', 'heavy', 'projectile', 'super', 'ultimate', 'charge', 'guard', 'teleport', 'dash' ];

export const DEFAULT_MAP = [
	{ left: 'KeyA', right: 'KeyD', up: 'KeyW', down: 'KeyS', light: 'KeyJ', medium: 'KeyK', heavy: 'KeyL', projectile: 'KeyU', super: 'KeyI', ultimate: 'KeyO', charge: 'Space', guard: 'KeyH', teleport: 'KeyE', dash: 'ShiftLeft' },
	{ left: 'ArrowLeft', right: 'ArrowRight', up: 'ArrowUp', down: 'ArrowDown', light: 'Numpad1', medium: 'Numpad2', heavy: 'Numpad3', projectile: 'Numpad4', super: 'Numpad5', ultimate: 'Numpad6', charge: 'Numpad0', guard: 'NumpadDecimal', teleport: 'Numpad7', dash: 'NumpadAdd' }
];

// standard gamepad mapping
const PAD_BUTTONS = { 0: 'projectile', 1: 'heavy', 2: 'light', 3: 'medium', 4: 'guard', 5: 'super', 6: 'charge', 7: 'ultimate', 10: 'dash', 11: 'teleport', 12: 'up', 13: 'down', 14: 'left', 15: 'right' };

export class Pad {

	constructor() {

		this.held = new Set();
		this.pending = [];             // presses that arrived since the last tick
		this.releases = [];            // taps: released after one tick has seen them
		this.buffer = [];
		this.lastDir = { left: - 99, right: - 99 };
		this.tick = 0;

	}

	hold( action, on = true ) {

		if ( on ) { if ( ! this.held.has( action ) ) { this.held.add( action ); this.pending.push( action ); } } else this.held.delete( action );

	}

	/** A tap: down now, up after the next tick. Only presses ever trigger actions, so releasing a button can never fire one. */
	press( action ) {

		const was = this.held.has( action );
		this.pending.push( action );
		this.held.add( action );
		if ( ! was ) this.releases.push( action );

	}

	sample( tick ) {

		this.tick = tick;
		for ( const a of this.pending ) {

			this.buffer.push( { a, t: tick, used: false } );
			if ( a === 'left' || a === 'right' ) {

				if ( tick - this.lastDir[ a ] <= 14 ) { this.buffer.push( { a: a === 'left' ? 'dashLeft' : 'dashRight', t: tick, used: false } ); this.lastDir[ a ] = - 99; } else this.lastDir[ a ] = tick;

			}

		}

		this.pending.length = 0;
		while ( this.buffer.length && tick - this.buffer[ 0 ].t > BUFFER ) this.buffer.shift();

	}

	/** Called after the tick has been simulated. */
	after() { for ( const a of this.releases ) this.held.delete( a ); this.releases.length = 0; }

	peek( a ) { return this.buffer.find( ( e ) => ! e.used && e.a === a && this.tick - e.t <= BUFFER ) ?? null; }

	take( a ) { const e = this.peek( a ); if ( e ) e.used = true; return !! e; }

	is( a ) { return this.held.has( a ); }

	clear() { this.held.clear(); this.pending.length = 0; this.releases.length = 0; this.buffer.length = 0; this.lastDir.left = this.lastDir.right = - 99; }

}

export class Input {

	constructor( onPause ) {

		this.pads = [ new Pad(), new Pad() ];
		this.map = DEFAULT_MAP.map( ( m ) => ( { ...m } ) );
		this.onPause = onPause;
		this.gamepadHeld = [ new Set(), new Set() ];
		if ( typeof window === 'undefined' ) return;
		window.addEventListener( 'keydown', ( e ) => this.key( e, true ) );
		window.addEventListener( 'keyup', ( e ) => this.key( e, false ) );
		window.addEventListener( 'blur', () => this.pads.forEach( ( p ) => p.held.clear() ) );

	}

	press( player, action ) { this.pads[ player ].press( action ); }
	hold( player, action, on = true ) { this.pads[ player ].hold( action, on ); }
	release( player, action ) { this.pads[ player ].hold( action, false ); }
	bind( player, action, code ) { this.map[ player ][ action ] = code; }

	key( e, down ) {

		if ( e.code === 'Escape' ) { if ( down && ! e.repeat ) this.onPause(); return; }
		if ( e.metaKey || e.ctrlKey ) return;
		for ( let p = 0; p < 2; p ++ ) for ( const a in this.map[ p ] ) if ( this.map[ p ][ a ] === e.code ) {

			e.preventDefault();
			if ( ! e.repeat ) this.pads[ p ].hold( a, down );

		}

	}

	pollGamepads() {

		const list = navigator.getGamepads?.();
		if ( ! list ) return;
		let p = 0;
		for ( const g of list ) {

			if ( ! g || p > 1 ) continue;
			const now = new Set();
			for ( const i in PAD_BUTTONS ) if ( g.buttons[ i ]?.pressed ) now.add( PAD_BUTTONS[ i ] );
			if ( g.axes[ 0 ] < - 0.45 ) now.add( 'left' ); if ( g.axes[ 0 ] > 0.45 ) now.add( 'right' );
			if ( g.axes[ 1 ] < - 0.6 ) now.add( 'up' ); if ( g.axes[ 1 ] > 0.6 ) now.add( 'down' );
			const start = !! g.buttons[ 9 ]?.pressed;
			if ( start && ! this.startHeld ) this.onPause();
			this.startHeld = start;
			// only the changes, so a gamepad never releases a key held on the keyboard
			const was = this.gamepadHeld[ p ];
			for ( const a of now ) if ( ! was.has( a ) ) this.pads[ p ].hold( a, true );
			for ( const a of was ) if ( ! now.has( a ) ) this.pads[ p ].hold( a, false );
			this.gamepadHeld[ p ] = now;
			p ++;

		}

	}

}

export function controlsList() {

	const short = ( c ) => c.replace( /^Key/, '' ).replace( 'Arrow', '' ).replace( 'Numpad', 'Num ' ).replace( 'ShiftLeft', 'L-Shift' );
	const labels = { left: 'Move left', right: 'Move right', up: 'Jump (tap: short, hold: high, again: double)', down: 'Crouch', light: 'Light', medium: 'Medium', heavy: 'Heavy', projectile: 'Projectile', super: 'Super (1 bar)', ultimate: 'Ultimate (3 bars)', charge: 'Charge energy (hold)', guard: 'Guard', teleport: 'Teleport behind', dash: 'Dash (or double tap)' };
	const pad = Object.fromEntries( Object.entries( PAD_BUTTONS ).map( ( [ i, a ] ) => [ a, { 0: 'A', 1: 'B', 2: 'X', 3: 'Y', 4: 'LB', 5: 'RB', 6: 'LT', 7: 'RT', 10: 'L3', 11: 'R3', 12: 'D-Up', 13: 'D-Down', 14: 'D-Left', 15: 'D-Right' }[ i ] ] ) );
	return [ ...ACTIONS.map( ( a ) => ( { action: a, label: labels[ a ], p1: short( DEFAULT_MAP[ 0 ][ a ] ), p2: short( DEFAULT_MAP[ 1 ][ a ] ), pad: pad[ a ] } ) ),
		{ action: 'throw', label: 'Throw', p1: 'J + K', p2: 'Num 1 + Num 2', pad: 'X + Y' },
		{ action: 'clash', label: 'Beam clash: mash any attack', p1: 'J / K / L', p2: 'Num 1 / 2 / 3', pad: 'X / Y / B' },
		{ action: 'pause', label: 'Pause', p1: 'Esc', p2: 'Esc', pad: 'Start' } ];

}
