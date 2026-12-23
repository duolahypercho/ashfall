// Event -> sound. Times come from sys.time() and every delay is scheduled on the audio clock, never with timers,
// so the measurement script can replay a fight into an OfflineAudioContext through exactly this mapping.
const SWING = { light: 'swingLight', medium: 'swingMedium', special: 'swingMedium', heavy: 'swingHeavy', super: 'swingHeavy', throw: 'swingHeavy' };
const SILENCE = 0.06;

/** `sys` = { time(), voices, mix, pan(pos) -> { pan, gain }, fighterPos(f) } */
export function createReactions( sys ) {

	const { voices, mix } = sys;
	const kindOf = [ 'light', 'light' ];
	const shots = new Map(), beams = new Map(), charging = [ null, null ], risers = new Map();
	const state = { focus: 0, hitstopUntil: 0, supers: 0, clashAt: - 1 };

	// the demo fight behind the title screen is background: its stingers bypass the world bus, so they are turned down here
	const attract = () => ( sys.attract ? 0.55 : 1 );

	const at = ( name, pos, o = {} ) => {

		const s = sys.pan( pos );
		o.pan = s.pan; o.gain = ( o.gain ?? 1 ) * s.gain; o.t ??= sys.time();
		return voices.play( name, o );

	};

	const sting = ( name, o = {} ) => { o.bus = 'ui'; o.t ??= sys.time(); o.prio ??= 4; o.jitter ??= 0.012; if ( ! name.startsWith( 'ui' ) ) o.gain = ( o.gain ?? 1 ) * attract(); return voices.play( name, o ); };

	const stopBeam = ( id, fade = 0.25 ) => {

		voices.stopLoop( 'beam' + id, sys.time(), fade );
		beams.delete( id );
		const r = risers.get( id );
		if ( r ) { voices.stop( r, sys.time(), 0.03 ); risers.delete( id ); }

	};

	const stopCharge = ( f ) => { voices.stopLoop( 'charge' + f, sys.time(), 0.09 ); charging[ f ] = null; };
	const stopShot = ( id ) => { voices.stopLoop( 'shot' + id, sys.time(), 0.06 ); shots.delete( id ); };

	function clear() {

		voices.stopAll( sys.time() );
		for ( const r of risers.values() ) voices.stop( r, sys.time(), 0.05 );
		shots.clear(); beams.clear(); risers.clear();
		charging[ 0 ] = charging[ 1 ] = null;
		state.supers = 0; state.focus = 0; state.hitstopUntil = 0;
		mix.reset( sys.time() );

	}

	const handlers = {
		'move:start': ( { f, kind } ) => { kindOf[ f ] = kind; },
		'move:active': ( { f } ) => at( SWING[ kindOf[ f ] ] ?? 'swingMedium', sys.fighterPos( f ), { rate: f === 1 ? 0.88 : 1.06, send: 0.04, prio: 1 } ),

		hit( { attacker, pos, power, kind, counter } ) {

			const t = sys.time();
			const tier = power < 0.3 ? 'hitLight' : power < 0.55 ? 'hitMedium' : power < 0.86 ? 'hitHeavy' : 'hitSuper';
			at( tier, pos, { t, gain: 0.9 + 0.15 * power, rate: 1.06 - 0.1 * power, send: 0.05 + 0.25 * power, prio: 2 + power } );
			if ( counter ) at( 'counter', pos, { t, send: 0.3, prio: 3 } );
			// a trace of the attacker's element on the bigger blows
			if ( kind === 'special' || kind === 'super' || kind === 'heavy' ) at( 'zap' + attacker, pos, { t: t + 0.008, gain: 0.5 + 0.5 * power, prio: 1.5 } );
			if ( power >= 0.35 ) mix.duck( t, 1 - 0.6 * power, 0.05 + 0.3 * power, 0.12 + 0.25 * power );

		},

		block( { pos, power } ) {

			const heavy = power > 0.45;
			at( heavy ? 'blockHeavy' : 'blockLight', pos, { send: heavy ? 0.25 : 0.12, prio: 2.5 } );
			if ( heavy ) mix.duck( sys.time(), 0.65, 0.1 );

		},

		clash( { pos, power, hold } ) {

			// a beam struggle repeats this about eight times a second: between its start and its end, a smaller and brighter spark of it
			const t = sys.time(), again = hold ?? ( t - state.clashAt < 0.3 && t >= state.clashAt );
			state.clashAt = t;
			at( 'clash', pos, { t, gain: again ? 0.35 : 0.6 + 0.45 * power, rate: again ? 1.25 : 1, send: again ? 0.1 : 0.35, prio: again ? 1.5 : 3 } );
			mix.duck( t, 1 - 0.55 * power, 0.25, 0.3 );

		},

		footstep: ( { pos, speed } ) => at( 'footstep', pos, { gain: Math.min( 1.2, 0.55 + speed / 16 ), jitter: 0.1, send: 0.03, prio: 0 } ),
		jump: ( { f, pos } ) => at( 'jump', pos, { rate: f === 1 ? 0.9 : 1.05, prio: 0.8 } ),
		land( { pos, speed } ) {

			const hard = speed > 10;
			at( hard ? 'landHard' : 'landSoft', pos, { gain: hard ? Math.min( 1.2, speed / 14 ) : Math.min( 1.1, 0.5 + speed / 16 ), prio: hard ? 1.6 : 0.8 } );

		},
		dash: ( { f, pos } ) => at( 'dash', pos, { rate: f === 1 ? 0.88 : 1.05, prio: 1 } ),
		backdash: ( { f, pos } ) => at( 'dash', pos, { rate: f === 1 ? 0.78 : 0.92, gain: 0.8, prio: 1 } ),
		airdash: ( { f, pos } ) => at( 'airdash', pos, { rate: f === 1 ? 0.86 : 1.05, prio: 1 } ),
		teleport: ( { f, to } ) => at( 'teleport', to, { rate: f === 1 ? 0.85 : 1.08, send: 0.2, prio: 1.8 } ),
		slide: ( { pos, speed } ) => at( 'slide', pos, { gain: Math.min( 1.1, 0.4 + speed / 12 ), prio: 0.8 } ),

		knockdown( { pos, speed } ) { at( 'knockdown', pos, { gain: Math.min( 1.15, 0.65 + speed / 30 ), send: 0.2, prio: 2.4 } ); mix.duck( sys.time(), 0.6, 0.15 ); },
		groundbounce( { pos } ) { at( 'groundbounce', pos, { send: 0.3, prio: 2.8 } ); mix.duck( sys.time(), 0.45, 0.25, 0.3 ); },
		wallbounce( { pos } ) { at( 'wallbounce', pos, { send: 0.3, prio: 2.8 } ); mix.duck( sys.time(), 0.45, 0.25, 0.3 ); },

		'charge:start'( { f } ) {

			const s = sys.pan( sys.fighterPos( f ) ), t = sys.time();
			voices.loop( 'charge' + f, 'charge' + f, { t, gain: 0.3 * s.gain, rate: 0.8, pan: s.pan, send: 0.08, fadeIn: 0.15 } );
			charging[ f ] = t;

		},
		'charge:stop': ( { f } ) => stopCharge( f ),
		powerup( { f, pos } ) { at( 'powerup' + f, pos, { send: 0.3, prio: 3 } ); mix.duck( sys.time(), 0.4, 0.35, 0.3 ); },

		'projectile:spawn'( { p } ) {

			at( 'shot' + p.f, p.pos, { send: 0.12, prio: 2 } );
			const s = sys.pan( p.pos );
			voices.loop( 'shot' + p.id, 'hum' + p.f, { t: sys.time(), gain: s.gain, pan: s.pan, fadeIn: 0.12 } );
			shots.set( p.id, p );

		},
		'projectile:hit'( { p, pos, blocked } ) {

			at( 'explosion' + p.f, pos, { gain: blocked ? 0.65 : 1, rate: blocked ? 1.15 : 1, send: 0.3, prio: 2.8 } );
			stopShot( p.id );
			mix.duck( sys.time(), 0.5, 0.2 );

		},
		'projectile:end': ( { p } ) => stopShot( p.id ),

		'beam:charge'( { b } ) {

			const t = sys.time();
			const r = sting( 'beamCharge' + b.f, { t, prio: 5 } );
			if ( r ) risers.set( b.id, r );
			beams.set( b.id, b );
			mix.duck( t, 0.22, 1.8, 0.3 );

		},
		'beam:start'( { b } ) {

			const t = sys.time(), blast = t + SILENCE, s = sys.pan( b.origin );
			const r = risers.get( b.id );
			if ( r ) { voices.stop( r, t, 0.012 ); risers.delete( b.id ); }
			mix.hush( t, SILENCE - 0.004 );
			voices.play( 'beamBlast' + b.f, { t: blast, pan: s.pan * 0.4, bus: 'ui', send: 0.3, prio: 6, jitter: 0.01, gain: ( b.kind === 'ultimate' ? 1.15 : 1 ) * attract(), rate: b.kind === 'ultimate' ? 0.86 : 1 } );
			voices.loop( 'beam' + b.id, 'beamLoop' + b.f, { t: blast + 0.05, gain: 1, pan: s.pan * 0.5, rate: b.kind === 'ultimate' ? 0.85 : 1, fadeIn: 0.2 } );
			beams.set( b.id, b );
			mix.duck( blast, 0.18, 1.4, 0.5 );

		},
		'beam:hit': ( { b, pos } ) => at( 'zap' + b.f, pos, { gain: 0.9, prio: 1.5 } ),
		'beam:end'( { b } ) {

			const s = sys.pan( b.origin );
			stopBeam( b.id );
			voices.play( 'beamEnd', { t: sys.time(), pan: s.pan * 0.4, send: 0.3, prio: 3 } );

		},

		'super:start'( { f, tier } ) {

			const t = sys.time();
			sting( 'super' + f, { t, gain: tier === 2 ? 1.1 : 1, rate: tier === 2 ? 0.92 : 1, send: 0.3, prio: 5 } );
			if ( tier === 2 ) sting( 'powerup' + f, { t: t + 0.12, rate: 0.7, gain: 0.8, send: 0.3 } );
			mix.duck( t, 0.3, 0.7, 0.4 );
			state.supers ++; state.focus = t + 7;

		},
		'super:beat'( { beat, pos } ) {

			if ( beat === 'rush' ) at( 'airdash', pos, { rate: 0.7, gain: 1.3, send: 0.2, prio: 3 } );
			else if ( beat === 'launch' ) at( 'swingHeavy', pos, { rate: 0.7, gain: 1.6, send: 0.3, prio: 3 } );
			else if ( beat === 'slam' ) at( 'swingHeavy', pos, { rate: 0.55, gain: 1.8, send: 0.3, prio: 3 } );

		},
		'super:end'() { if ( -- state.supers <= 0 ) { state.supers = 0; state.focus = 0; } },

		hitstop( { ms } ) { state.hitstopUntil = sys.time() + ms / 1000; },

		'match:intro': () => { clear(); sting( 'timeUp', { gain: 0.8, send: 0.3 } ); },
		'round:start': () => { clear(); sting( 'roundStart', { send: 0.2 } ); },
		'round:fight': () => { sting( 'fight', { send: 0.25 } ); mix.duck( sys.time(), 0.45, 0.35, 0.3 ); },
		'round:end'( { ko } ) {

			const t = sys.time();
			voices.stopAll( t );
			for ( const r of risers.values() ) voices.stop( r, t, 0.1 );
			shots.clear(); beams.clear(); risers.clear();
			state.supers = 0; state.focus = 0;
			sting( ko ? 'ko' : 'timeUp', { t, send: 0.25, prio: 7 } );
			mix.duck( t, 0.12, ko ? 2.4 : 1, 0.7 );

		},
		'match:end': () => { sting( 'win', { t: sys.time() + 0.1, send: 0.2, prio: 7 } ); mix.duck( sys.time(), 0.3, 2.2, 0.8 ); },
		'match:reset': clear,

		'ui:move': () => sting( 'uiMove', { send: 0, prio: 8, jitter: 0.02 } ),
		'ui:confirm': () => sting( 'uiConfirm', { send: 0.05, prio: 8, jitter: 0 } )
	};

	/** Per frame: keeps loops on their emitters and ends any whose object has gone away without an event. */
	function update( t, game ) {

		for ( let f = 0; f < 2; f ++ ) {

			if ( charging[ f ] === null ) continue;
			const v = voices.loops.get( 'charge' + f ), age = t - charging[ f ];
			const over = game && ! game.scripted ? age > 0.2 && game.state.players[ f ].state !== 'charge' : age > 9;
			if ( ! v || over ) { stopCharge( f ); continue; }
			const s = sys.pan( sys.fighterPos( f ) ), k = Math.min( 1, age / 2.2 );
			voices.move( v, s.pan, ( 0.3 + 0.8 * k ) * s.gain, 0.8 + 0.5 * Math.min( 1, age / 3.5 ), t );

		}

		for ( const [ id, p ] of shots ) {

			const v = voices.loops.get( 'shot' + id );
			if ( ! v || ! p.alive || ( game && ! game.projectiles.includes( p ) ) ) { stopShot( id ); continue; }
			const s = sys.pan( p.pos );
			voices.move( v, s.pan, s.gain, 1, t );

		}

		for ( const [ id, b ] of beams ) if ( b.phase === 'end' || ( game && ! game.beams.includes( b ) ) ) stopBeam( id );

	}

	return { handlers, update, clear, state };

}
