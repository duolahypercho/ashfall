// ASHFALL game module: match flow, the fixed-step loop, and the glue between simulation, AI, camera and the fighter views.
import * as THREE from 'three/webgpu';
import { TICK, ROUND_TIME, MAX_HP, MAX_METER, clamp } from './constants.js';
import { CHARACTERS, moveList } from './moves.js';
import { Sim } from './sim.js';
import { AI, LEVELS, SHOW } from './ai.js';
import { Director } from './camera.js';
import { Input, controlsList } from './input.js';
import { Stats } from './stats.js';

const INTRO = 3.4, ROUND_CALL = 1.25, KO_POSE = 2.7, KO_END = 5.4, RESULT_DEMO = 6;
const MODES = {
	cpu: { ai: [ false, true ], damage: 0.85, meter: 1 },
	versus: { ai: [ false, false ], damage: 0.85, meter: 1 },
	demo: { ai: [ true, true ], damage: 0.68, meter: 1.3, comeback: 0.6 },
	training: { ai: [ false, false ], damage: 0.85, meter: 1 }
};

export async function createGame( engine, ctx ) {

	const ev = engine.events;
	const sim = new Sim( engine, ctx, 0x5eed );
	sim.stats = new Stats();
	const input = new Input( () => { escAt = performance.now(); togglePause( ! state.paused ); } );
	const ais = [ new AI( sim, 0 ), new AI( sim, 1 ) ];
	const aiPads = [ new input.pads[ 0 ].constructor(), new input.pads[ 1 ].constructor() ];
	const aiOn = [ true, true ];
	sim.pads = ( i ) => ( aiOn[ i ] ? aiPads[ i ] : input.pads[ i ] );
	const director = new Director( engine, sim );

	const player = ( i ) => ( { name: CHARACTERS[ i ].name, title: CHARACTERS[ i ].title, hp: MAX_HP, maxHp: MAX_HP, recover: MAX_HP, meter: 0, maxMeter: MAX_METER, combo: 0, comboDamage: 0, wins: 0, state: 'idle', move: null, guard: 100, tag: null } );
	const state = { phase: 'title', mode: 'demo', round: 1, timer: ROUND_TIME, paused: false, players: [ player( 0 ), player( 1 ) ], announce: null, clash: null };

	let acc = TICK * 0.5, escAt = - 1e9, difficulty = 1;
	let flow = { step: 'none', t: 0 }, ticks = 0;
	const show = [ new THREE.Vector3(), new THREE.Vector3() ], head = new THREE.Vector3();
	const loco = [ { vx: 0, vy: 0, grounded: true, crouch: false }, { vx: 0, vy: 0, grounded: true, crouch: false } ];
	const disp = [ { x: 0, y: 0 }, { x: 0, y: 0 } ];
	const push = { p: 0.5, flip: false };          // beam clash: player 1's share, and whether player 1 stands on the right

	const announce = ( text, sub = '', dur = 1.4 ) => { state.announce = { text, sub, t: 0, dur }; };

	function applyMode() {

		const m = MODES[ state.mode ];
		for ( let i = 0; i < 2; i ++ ) {

			aiOn[ i ] = m.ai[ i ];
			ais[ i ].level = state.mode === 'demo' || state.phase === 'title' ? SHOW : LEVELS[ difficulty ];
			if ( state.phase === 'title' ) aiOn[ i ] = true;
			ais[ i ].reset(); aiPads[ i ].clear();

		}

		const t = state.phase === 'title' ? MODES.demo : m;
		sim.damageRate = t.damage; sim.meterRate = t.meter; sim.comeback = t.comeback ?? 0;
		sim.training = state.mode === 'training' && state.phase !== 'title';

	}

	function place( meter ) {

		sim.reset();
		director.stopShot(); director.fresh = true; director.inCine = false;
		for ( const f of sim.fighters ) { if ( meter !== undefined ) f.meter = meter; }
		ais.forEach( ( a ) => a.reset() ); aiPads.forEach( ( p ) => p.clear() ); input.pads.forEach( ( p ) => p.clear() );
		state.timer = ROUND_TIME; ticks = 0;
		acc = TICK * 0.5;

	}

	function fight() {

		state.phase = 'fight'; flow = { step: 'fight', t: 0 };
		for ( const f of sim.fighters ) if ( f.state === 'intro' || f.state === 'win' || f.state === 'lose' ) f.neutral();
		announce( 'FIGHT', '', 0.9 );
		ev.emit( 'round:fight', { round: state.round } );

	}

	function newRound( round ) {

		const meters = sim.fighters.map( ( f ) => ( round === 1 ? ( state.mode === 'demo' ? 1.5 : 0 ) : f.meter ) );
		state.round = round; state.phase = 'intro'; flow = { step: 'call', t: 0 };
		applyMode();
		place();
		sim.fighters.forEach( ( f, i ) => { f.meter = meters[ i ]; f.go( 'intro' ); } );
		announce( 'ROUND ' + round, '', ROUND_CALL );
		ev.emit( 'round:start', { round } );

	}

	function intro() {

		state.phase = 'intro'; flow = { step: 'intro', t: 0 };
		state.round = 1;
		applyMode();
		place( 0 );
		for ( const f of sim.fighters ) { f.go( 'intro' ); f.play( 'intro', { fade: 0, restart: true } ); }
		ev.emit( 'match:intro', {} );
		director.intro();
		announce( 'RAIKEN  VS  ENMA', 'STORM FIST  —  CRIMSON ONI', INTRO - 0.3 );

	}

	function knockOut( timeUp ) {

		const [ a, b ] = sim.fighters;
		let winner = a.hp === b.hp ? - 1 : a.hp > b.hp ? 0 : 1;
		const ko = ! timeUp;
		if ( ko && a.hp <= 0 && b.hp <= 0 ) winner = - 1;
		const perfect = winner >= 0 && sim.fighters[ winner ].hp >= MAX_HP;
		const title = state.phase === 'title';
		flow = { step: 'ko', t: 0, winner, perfect, title };
		if ( ! title ) state.phase = 'ko';
		for ( const s of sim.supers ) if ( s && s.f.hp <= 0 ) s.end( true );

		if ( ko ) {

			const loser = winner >= 0 ? sim.fighters[ 1 - winner ] : a;
			for ( const f of sim.fighters ) if ( f.hp <= 0 ) {

				if ( f.state !== 'launched' && f.state !== 'knockdown' ) {

					f.endMove(); f.go( 'launched' ); f.y = Math.max( f.y, 0.02 ); f.vx = - f.facing * 6; f.vy = 6;
					f.play( 'launch', { fade: 0.03, restart: true } );

				}

				f.juggleOut = true; f.stun = 999;

			}

			director.ko( loser.i );
			sim.slowmo( 0.3, 1300 ); sim.stop( 200 ); sim.shake( 1, 0.6 );
			sim.stats.count( 'ko', CHARACTERS[ loser.i ].name );

		} else sim.stats.count( 'timeup', 'time' );

		if ( ! title ) {

			if ( winner >= 0 ) { sim.fighters[ winner ].wins ++; state.players[ winner ].wins = sim.fighters[ winner ].wins; }
			announce( ko ? ( winner < 0 ? 'DOUBLE K.O.' : 'K.O.' ) : 'TIME', '', 2.2 );
			ev.emit( 'round:end', { winner, perfect, ko } );

		}

		for ( const f of sim.fighters ) sim.flushCombo( f );

	}

	function updateFlow( realDt ) {

		flow.t += realDt;
		if ( flow.step === 'intro' && flow.t >= INTRO ) newRound( 1 );
		else if ( flow.step === 'call' && flow.t >= ROUND_CALL ) fight();
		else if ( flow.step === 'ko' ) {

			const w = flow.winner >= 0 ? sim.fighters[ flow.winner ] : null;
			if ( ! flow.posed && flow.t >= KO_POSE && ! sim.cine && ( ! w || ! w.airborne ) ) {

				flow.posed = true;
				if ( w && ! flow.title ) {

					// turn away from the body, so the victory shot is not taken across it
					w.endMove(); w.facing = w.x >= w.opp.x ? 1 : - 1; w.go( 'win' ); w.vx = 0;
					w.play( 'win', { fade: 0.2, restart: true } ); w.view.setExpression( 'smirk' );
					const l = w.opp;
					if ( l.hp > 0 ) { l.go( 'lose' ); l.play( 'lose', { fade: 0.2, restart: true } ); }
					director.win( w.i );
					announce( CHARACTERS[ w.i ].name + ' WINS', flow.perfect ? 'PERFECT' : '', 2.4 );

				}

			}

			if ( flow.t >= KO_END ) {

				if ( flow.title ) { flow = { step: 'fight', t: 0 }; place( 1.5 ); ev.emit( 'match:reset', {} ); } else if ( sim.fighters.some( ( f ) => f.wins >= 2 ) || state.round >= 5 ) {

					const [ a, b ] = sim.fighters;
					const winner = a.wins === b.wins ? - 1 : a.wins > b.wins ? 0 : 1;
					state.phase = 'result'; flow = { step: 'result', t: 0, winner };
					announce( winner < 0 ? 'DRAW' : CHARACTERS[ winner ].name + ' WINS THE MATCH', '', 1e9 );
					ev.emit( 'match:end', { winner } );

				} else { director.stopShot(); newRound( state.round + 1 ); }

			}

		} else if ( flow.step === 'result' && state.mode === 'demo' && flow.t >= RESULT_DEMO ) game.start();

	}

	function tick() {

		const live = flow.step === 'fight';
		if ( flow.step === 'ko' || flow.step === 'intro' || flow.step === 'call' || flow.step === 'result' ) { aiPads.forEach( ( p ) => p.clear() ); input.pads.forEach( ( p ) => p.clear() ); }
		if ( live ) for ( let i = 0; i < 2; i ++ ) if ( aiOn[ i ] ) ais[ i ].update();
		sim.step();
		sim.stats.ticks ++;
		if ( ! live || sim.cine ) return;
		if ( state.phase === 'fight' && state.mode !== 'training' && sim.freeze.t === 0 && ++ ticks >= 60 ) { ticks = 0; state.timer = Math.max( 0, state.timer - 1 ); }
		const down = sim.fighters.some( ( f ) => f.hp <= 0 );
		if ( down ) knockOut( false );
		else if ( state.timer <= 0 && state.phase === 'fight' ) knockOut( true );

	}

	function togglePause( on ) {

		state.paused = !! on;
		if ( ! on ) input.pads.forEach( ( p ) => p.clear() );

	}

	function sync( realDt ) {

		for ( let i = 0; i < 2; i ++ ) {

			const f = sim.fighters[ i ], p = state.players[ i ];
			p.hp = f.hp; p.recover = f.recover; p.meter = f.meter; p.combo = f.combo; p.comboDamage = f.comboDamage; p.wins = f.wins;
			p.state = f.state; p.move = f.move?.id ?? null; p.guard = f.guard; p.tag = f.tag;

		}

		const c = sim.clashState;
		if ( c ) { push.p = c.p; push.flip = sim.fighters[ 0 ].x > sim.fighters[ 1 ].x; }
		state.clash = c ? push : null;

		const a = state.announce;
		if ( a && ( a.t += realDt ) > a.dur ) state.announce = null;

	}

	function present( alpha, realDt ) {

		const frozen = sim.hitstop > 0 && ! sim.justStopped;
		sim.justStopped = false;
		for ( let i = 0; i < 2; i ++ ) {

			const f = sim.fighters[ i ], v = f.view, d = disp[ i ];
			d.x = f.px + ( f.x - f.px ) * alpha; d.y = f.py + ( f.y - f.py ) * alpha;
			v.root.position.set( d.x, d.y, 0 );
			v.facing = f.facing;
			v.timeScale = state.paused || frozen || ( sim.freeze.t > 0 && sim.freeze.owner !== i && ! sim.cine ) ? 0 : 1;
			const L = loco[ i ];
			L.vx = f.vx * f.facing; L.vy = f.vy; L.grounded = ! f.airborne; L.crouch = f.crouching && ! f.airborne && f.state !== 'attack';
			v.setLocomotion( L );
			const o = f.opp;
			v.lookAt?.( f.state === 'ko' || f.hp <= 0 ? null : head.set( o.x, o.y + o.c.height * 0.86, 0 ) );
			const charging = f.state === 'charge' || f.state === 'super' || ( sim.cine && sim.cine.a === f );
			v.setAura( charging ? 1 : f.meter >= 3 ? 0.45 : f.meter >= 2 ? 0.22 : f.meter >= 1 ? 0.12 : 0 );
			show[ i ].set( d.x, d.y, 0 );

		}

		director.title = state.phase === 'title';
		director.update( realDt, disp[ 0 ], disp[ 1 ], game.camPreset, state.paused );

	}

	const game = {
		state,
		projectiles: sim.projectiles,
		beams: sim.beams,
		moves: [ moveList( 0 ), moveList( 1 ) ],
		controls: controlsList(),
		camPreset: null,
		input, sim, director, ai: ais,
		get hitstop() { return sim.hitstop; },
		get stats() { return sim.stats; },

		setMode( mode ) {

			if ( ! MODES[ mode ] ) return;
			state.mode = mode;
			if ( state.phase !== 'title' ) applyMode();

		},

		setDifficulty( n ) {

			difficulty = clamp( Math.round( n ), 0, LEVELS.length - 1 );
			if ( state.mode !== 'demo' && state.phase !== 'title' ) for ( const a of ais ) a.level = LEVELS[ difficulty ];

		},

		/** Starts (or restarts) a match in the current mode. */
		start() {

			if ( flow.step === 'intro' && flow.t < 0.5 ) return;
			state.paused = false;
			for ( const f of sim.fighters ) f.wins = 0;
			sim.clearActions();
			director.stopShot();
			ev.emit( 'match:reset', {} );
			if ( state.mode === 'training' ) { state.phase = 'fight'; applyMode(); place( MAX_METER ); fight(); } else intro();

		},

		/** Back to the title screen with a demo fight behind it. */
		title() {

			state.paused = false; state.phase = 'title'; state.announce = null; state.round = 1;
			flow = { step: 'fight', t: 0 };
			applyMode();
			for ( const f of sim.fighters ) f.wins = 0;
			place( 1.5 );
			ev.emit( 'match:reset', {} );

		},

		/** Jumps straight to the fight (tests, and ?only= work). opts: { gap, x, meter: number | [a, b] } */
		skipIntro( opts = {} ) {

			state.paused = false; state.phase = 'fight'; state.round = 1; flow = { step: 'fight', t: 0 };
			for ( const f of sim.fighters ) f.wins = 0;
			director.stopShot();
			applyMode();
			place();
			sim.reset( opts.gap ?? 4.8, opts.x ?? 0 );
			sim.fighters.forEach( ( f, i ) => { f.meter = Array.isArray( opts.meter ) ? opts.meter[ i ] : opts.meter ?? ( state.mode === 'demo' ? 1.5 : 0 ); } );
			state.announce = null;
			ev.emit( 'round:start', { round: 1 } );
			ev.emit( 'round:fight', { round: 1 } );

		},

		pause( on ) {

			// an Escape key already handled here must not be undone by a menu that reacts to the same key
			if ( performance.now() - escAt < 60 ) return;
			togglePause( on === undefined ? ! state.paused : on );

		},

		update( realDt ) {

			input.pollGamepads();
			if ( state.paused ) { engine.time.scale = 0; present( 1, 0 ); return; }
			const slow = sim.slow;
			engine.time.scale = slow.t > 0 ? slow.scale : 1;
			slow.t -= realDt;
			updateFlow( realDt );
			if ( sim.hitstop > 0.001 && ! sim.justStopped ) sim.hitstop -= realDt;
			if ( sim.hitstop <= 0.001 ) {

				sim.hitstop = 0;
				acc += realDt * engine.time.scale;
				for ( let n = 0; acc >= TICK - 1e-6 && n < 5; n ++ ) {

					acc -= TICK;
					tick();
					if ( sim.justStopped ) break;

				}

				acc = Math.min( acc, TICK );

			} else sim.justStopped = false;

			sync( realDt );
			present( clamp( acc / TICK + 0.5, 0, 1 ), realDt );

		},

		async ready() {

			if ( new URLSearchParams( location.search ).has( 'only' ) ) { state.mode = 'demo'; game.skipIntro( { gap: 4.2 } ); } else game.title();

		}
	};

	return game;

}
