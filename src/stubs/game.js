// Stand-in game: a looping script that emits every gameplay event with realistic timing, so VFX, dirt, post, HUD and audio can be built without the real combat system.
import * as THREE from 'three/webgpu';

const V = ( x, y, z ) => new THREE.Vector3( x, y, z );
export const LOOP = 22; // seconds

export async function createGame( engine, ctx ) {

	const ev = engine.events, cam = engine.camera, views = () => ctx.fighters.views;
	const player = ( name, title ) => ( { name, title, hp: 1000, maxHp: 1000, recover: 1000, meter: 1.4, maxMeter: 3, combo: 0, comboDamage: 0, wins: 0, state: 'idle', move: null } );
	const state = { phase: 'fight', mode: 'demo', round: 1, timer: 99, players: [ player( 'RAIKEN', 'STORM FIST' ), player( 'ENMA', 'CRIMSON ONI' ) ], paused: false, announce: null };
	const game = { state, projectiles: [], beams: [], hitstop: 0, setMode() {}, start() {}, scripted: true };
	let t = 0, i = 0, id = 1, shake = 0;
	const pos = [ V( - 3.2, 0, 0 ), V( 3.2, 0, 0 ) ], vel = [ V( 0, 0, 0 ), V( 0, 0, 0 ) ];
	const f = ( k ) => views()[ k ];
	const at = ( k, y = 1.2, dx = 0 ) => pos[ k ].clone().add( V( dx * f( k ).facing, y, 0 ) );

	const strike = ( a, clip, limb, power, kind, extra = {} ) => {

		const b = 1 - a;
		f( a ).play( clip );
		ev.emit( 'move:start', { f: a, move: clip, kind } );
		return () => {

			ev.emit( 'move:active', { f: a, move: clip, limb } );
			const p = at( b, 1.25, 0.18 ), dir = V( f( a ).facing, extra.launch ? 0.9 : 0.12, 0 ).normalize();
			const P = state.players;
			P[ a ].combo ++; P[ a ].comboDamage += power * 160; P[ b ].hp = Math.max( 60, P[ b ].hp - power * 160 ); P[ a ].meter = Math.min( 3, P[ a ].meter + 0.12 );
			f( b ).play( extra.launch ? 'launch' : 'hitHigh' ); f( b ).setFlash( new THREE.Color( 1, 1, 1 ), 1 );
			vel[ b ].copy( dir ).multiplyScalar( 2 + power * 9 );
			game.hitstop = 0.03 + power * 0.12; shake = Math.max( shake, power * 0.6 );
			ev.emit( 'hit', { attacker: a, victim: b, pos: p, dir, power, kind, move: clip, launch: !! extra.launch, counter: false, combo: P[ a ].combo, damage: power * 160, limb } );
			ev.emit( 'hitstop', { ms: game.hitstop * 1000 } );

		};

	};

	const orb = ( a ) => {

		const p = { id: id ++, f: a, kind: a ? 'spear' : 'orb', pos: at( a, 1.25, 0.7 ), vel: V( f( a ).facing * 11, 0, 0 ), radius: 0.22, power: 0.5, alive: true };
		game.projectiles.push( p ); ev.emit( 'projectile:spawn', { p } );

	};

	const beam = ( a, kind ) => { const b = { id: id ++, f: a, kind, origin: at( a, 1.2, 0.75 ), dir: V( f( a ).facing, 0, 0 ), length: 0, radius: kind === 'ultimate' ? 0.75 : 0.4, power: 1, phase: 'charge', time: 0 }; game.beams.push( b ); return b; };
	let B = null, hitFn = null;

	const script = [
		[ 0.0, () => { pos[ 0 ].set( - 3.2, 0, 0 ); pos[ 1 ].set( 3.2, 0, 0 ); vel.forEach( ( x ) => x.set( 0, 0, 0 ) ); f( 0 ).play( 'idle' ); f( 1 ).play( 'idle' ); state.players.forEach( ( p ) => { p.hp = 1000; p.combo = 0; p.comboDamage = 0; } ); ev.emit( 'round:start', { round: 1 } ); } ],
		[ 0.8, () => { ev.emit( 'round:fight', { round: 1 } ); } ],
		[ 1.0, () => { f( 0 ).play( 'run' ); ev.emit( 'dash', { f: 0, pos: pos[ 0 ].clone(), dir: V( 1, 0, 0 ) } ); vel[ 0 ].x = 15; } ],
		[ 1.12, () => ev.emit( 'footstep', { f: 0, pos: pos[ 0 ].clone(), speed: 12 } ) ],
		[ 1.3, () => { vel[ 0 ].x = 0; hitFn = strike( 0, 'jab', 'handR', 0.18, 'light' ); } ], [ 1.38, () => hitFn() ],
		[ 1.62, () => { hitFn = strike( 0, 'cross', 'handL', 0.22, 'light' ); } ], [ 1.7, () => hitFn() ],
		[ 1.95, () => { hitFn = strike( 0, 'roundhouse', 'footR', 0.38, 'medium' ); } ], [ 2.08, () => hitFn() ],
		[ 2.5, () => { hitFn = strike( 0, 'uppercut', 'handR', 0.62, 'heavy', { launch: true } ); } ], [ 2.66, () => hitFn() ],
		[ 3.2, () => { ev.emit( 'jump', { f: 0, pos: pos[ 0 ].clone() } ); vel[ 0 ].y = 7; f( 0 ).play( 'jump' ); } ],
		[ 4.3, () => { state.players[ 0 ].combo = 0; state.players[ 0 ].comboDamage = 0; f( 0 ).play( 'idle' ); f( 1 ).play( 'idle' ); } ],
		[ 4.6, () => { const from = pos[ 1 ].clone(); pos[ 1 ].x = pos[ 0 ].x - 1.3; f( 1 ).facing = 1; f( 0 ).facing = - 1; ev.emit( 'teleport', { f: 1, from, to: pos[ 1 ].clone() } ); } ],
		[ 4.8, () => { f( 1 ).play( 'heavy' ); f( 0 ).play( 'block' ); ev.emit( 'move:start', { f: 1, move: 'heavy', kind: 'heavy' } ); } ],
		[ 4.95, () => { ev.emit( 'block', { attacker: 1, victim: 0, pos: at( 0, 1.3, 0.3 ), dir: V( 1, 0, 0 ), power: 0.6, kind: 'heavy' } ); vel[ 0 ].x = 6; f( 0 ).play( 'blockHit' ); shake = 0.25; } ],
		[ 5.4, () => { f( 1 ).play( 'idle' ); f( 0 ).play( 'idle' ); ev.emit( 'backdash', { f: 0, pos: pos[ 0 ].clone(), dir: V( 1, 0, 0 ) } ); vel[ 0 ].x = 13; } ],
		[ 6.0, () => { vel[ 0 ].x = 0; f( 0 ).play( 'charge' ); f( 0 ).setAura( 1 ); ev.emit( 'charge:start', { f: 0 } ); } ],
		[ 7.6, () => { ev.emit( 'charge:stop', { f: 0 } ); ev.emit( 'powerup', { f: 0, pos: pos[ 0 ].clone() } ); f( 0 ).setAura( 0.35 ); shake = 0.7; } ],
		[ 8.2, () => { f( 0 ).play( 'fireball' ); ev.emit( 'move:start', { f: 0, move: 'fireball', kind: 'special' } ); orb( 0 ); } ],
		[ 8.5, () => { f( 1 ).play( 'fireball' ); orb( 1 ); } ],
		[ 9.4, () => { f( 0 ).play( 'idle' ); f( 1 ).play( 'idle' ); } ],
		[ 9.9, () => { ev.emit( 'super:start', { f: 0, name: 'raikouha', title: '雷光破', tier: 1 } ); f( 0 ).play( 'beamCharge' ); f( 0 ).setAura( 1 ); B = beam( 0, 'super' ); ev.emit( 'beam:charge', { b: B } ); ev.emit( 'slowmo', { scale: 0.35, ms: 500 } ); game.slow = 0.5; } ],
		[ 10.9, () => { f( 0 ).play( 'beamFire' ); B.phase = 'fire'; B.time = 0; B.origin.copy( at( 0, 1.2, 0.8 ) ); ev.emit( 'beam:start', { b: B } ); shake = 1; } ],
		[ 11.05, () => { f( 1 ).play( 'hitHeavy' ); ev.emit( 'beam:hit', { b: B, pos: at( 1, 1.2, 0.2 ), victim: 1 } ); ev.emit( 'hit', { attacker: 0, victim: 1, pos: at( 1, 1.2, 0.2 ), dir: V( f( 0 ).facing, 0.2, 0 ).normalize(), power: 1, kind: 'super', move: 'raikouha', launch: true, counter: false, combo: 6, damage: 320, limb: 'body' } ); } ],
		[ 12.6, () => { B.phase = 'end'; B.time = 0; ev.emit( 'beam:end', { b: B } ); ev.emit( 'super:end', { f: 0 } ); f( 0 ).play( 'idle' ); f( 0 ).setAura( 0.2 ); vel[ 1 ].set( f( 0 ).facing * 9, 5, 0 ); f( 1 ).play( 'launch' ); } ],
		[ 12.9, () => { game.beams.length = 0; } ],
		[ 14.4, () => { f( 1 ).play( 'idle' ); f( 1 ).setAura( 1 ); ev.emit( 'charge:start', { f: 1 } ); f( 1 ).play( 'charge' ); } ],
		[ 15.4, () => { ev.emit( 'charge:stop', { f: 1 } ); ev.emit( 'super:start', { f: 1, name: 'jigoku', title: '地獄門', tier: 2 } ); ev.emit( 'super:beat', { f: 1, beat: 'charge', pos: pos[ 1 ].clone() } ); } ],
		[ 16.2, () => { ev.emit( 'jump', { f: 1, pos: pos[ 1 ].clone() } ); vel[ 1 ].set( ( pos[ 0 ].x - pos[ 1 ].x ) * 1.0, 9.8, 0 ); f( 1 ).play( 'jump' ); ev.emit( 'super:beat', { f: 1, beat: 'launch', pos: pos[ 1 ].clone() } ); } ],
		[ 18.0, () => { ev.emit( 'super:beat', { f: 1, beat: 'slam', pos: pos[ 1 ].clone() } ); ev.emit( 'hit', { attacker: 1, victim: 0, pos: at( 0, 0.8 ), dir: V( 0, - 1, 0 ), power: 1, kind: 'super', move: 'jigoku', launch: true, counter: false, combo: 12, damage: 420, limb: 'body' } ); ev.emit( 'groundbounce', { f: 0, pos: pos[ 0 ].clone(), speed: 22 } ); shake = 1.2; game.hitstop = 0.18; f( 0 ).play( 'knockdown' ); } ],
		[ 19.0, () => { ev.emit( 'super:end', { f: 1 } ); f( 1 ).setAura( 0 ); f( 1 ).play( 'idle' ); ev.emit( 'round:end', { winner: 1, perfect: false, ko: true } ); } ],
		[ 21.0, () => { f( 0 ).facing = 1; f( 1 ).facing = - 1; f( 0 ).play( 'idle' ); f( 0 ).setAura( 0 ); } ]
	];

	/** Camera presets for screenshots: G.cam('low') etc. null returns to the scripted camera. */
	const presets = { side: [ V( 0, 1.7, 7.6 ), V( 0, 1.15, 0 ), 34 ], close: [ V( 0.4, 1.35, 3.2 ), V( 0.1, 1.2, 0 ), 34 ], low: [ V( - 2.6, 0.35, 4.6 ), V( 0.4, 0.8, 0 ), 40 ], top: [ V( 0, 9, 8 ), V( 0, 0, 0 ), 36 ], wide: [ V( 0, 3.2, 17 ), V( 0, 2.2, 0 ), 36 ], ground: [ V( 0.6, 0.42, 1.9 ), V( 0, 0.0, 0 ), 36 ], face: [ V( 0.4, 1.55, 1.3 ), V( - 1.4, 1.5, 0 ), 28 ] };
	game.camPreset = null;

	game.update = ( realDt ) => {

		engine.time.scale = game.slow > 0 ? 0.35 : 1;
		game.slow = Math.max( 0, ( game.slow ?? 0 ) - realDt );
		const dt = realDt * engine.time.scale;
		game.hitstop = Math.max( 0, game.hitstop - realDt );
		const frozen = game.hitstop > 0;
		for ( const w of views() ) w.timeScale = frozen ? 0 : 1;
		if ( ! frozen ) {

			t += dt;
			while ( i < script.length && t >= script[ i ][ 0 ] ) script[ i ++ ][ 1 ]();
			if ( t > LOOP ) { t = 0; i = 0; }
			for ( let k = 0; k < 2; k ++ ) {

				const p = pos[ k ], w = vel[ k ], air = p.y > 0.001 || w.y > 0;
				if ( air ) w.y -= 22 * dt; else w.x *= Math.exp( - dt * 5 );
				p.addScaledVector( w, dt );
				if ( p.y <= 0 && w.y < 0 ) { const s = - w.y; p.y = 0; w.y = 0; ev.emit( k === 1 && s > 6 && t < 13 ? 'knockdown' : 'land', { f: k, pos: p.clone(), speed: s } ); }
				p.x = THREE.MathUtils.clamp( p.x, - 12, 12 );
				f( k ).root.position.copy( p );

			}

			for ( const p of game.projectiles ) {

				p.pos.addScaledVector( p.vel, dt );
				const victim = 1 - p.f, d = p.pos.distanceTo( at( victim ) );
				const other = game.projectiles.find( ( q ) => q !== p && q.alive && q.pos.distanceTo( p.pos ) < 0.5 );
				if ( other || d < 0.5 || Math.abs( p.pos.x ) > 14 ) {

					p.alive = false; if ( other ) other.alive = false;
					ev.emit( 'projectile:hit', { p, pos: p.pos.clone(), victim: other ? null : victim, blocked: false } );
					if ( other ) { ev.emit( 'clash', { pos: p.pos.clone(), power: 0.8 } ); shake = 0.6; }
					ev.emit( 'projectile:end', { p } );

				}

			}

			game.projectiles = game.projectiles.filter( ( p ) => p.alive );
			for ( const b of game.beams ) { b.time += dt; if ( b.phase === 'fire' ) b.length = Math.min( 16, b.length + dt * 70 ); }

		}

		state.timer = Math.max( 0, 99 - Math.floor( t ) );
		shake *= Math.exp( - realDt * 6 );
		const pr = presets[ game.camPreset ];
		if ( pr ) { cam.position.copy( pr[ 0 ] ); cam.lookAt( pr[ 1 ] ); cam.fov = pr[ 2 ]; } else {

			const mid = ( pos[ 0 ].x + pos[ 1 ].x ) / 2, gap = Math.abs( pos[ 0 ].x - pos[ 1 ].x ), hi = Math.max( pos[ 0 ].y, pos[ 1 ].y );
			const s = engine.time.real * 31;
			cam.fov = 34;
			cam.position.set( mid + Math.sin( s ) * shake * 0.12, 1.55 + hi * 0.35 + Math.sin( s * 1.3 ) * shake * 0.12, 4.9 + gap * 0.62 + hi * 0.5 );
			cam.lookAt( mid, 1.1 + hi * 0.45, 0 );

		}

	};

	return game;

}
