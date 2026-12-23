// Scripted rules tests for the headless runner:  node tools/run.mjs "only=game" @src/game/test.js
const g = G.game, sim = g.sim, ev = engine.events;
const [ A, B ] = sim.fighters;
const fails = [], notes = {};
const check = ( ok, what ) => { if ( ! ok ) fails.push( what ); };
let seen = [];
ev.on( '*', ( p, type ) => seen.push( { type, p, tick: sim.tick } ) );
const first = ( type, pred = () => true ) => seen.find( ( e ) => e.type === type && pred( e.p ) );
// rules only: no rendering, so hundreds of cases run in seconds
const step = ( n = 1 ) => { for ( let i = 0; i < n; i ++ ) { engine.time.realDt = 1 / 60; g.update( 1 / 60 ); engine.time.dt = engine.time.scale / 60; ctx.fighters.update( engine.time.dt ); } };
const until = ( fn, max = 400 ) => { for ( let i = 0; i < max; i ++ ) { if ( fn() ) return true; step(); } return false; };

g.setMode( 'versus' );
/** side 1: attacker on the left. */
function arena( gap = 1.1, side = 1, x = 0, meter = 3 ) {

	g.skipIntro( { gap, x, meter } );
	if ( side < 0 ) { const t = A.x; A.x = A.px = B.x; B.x = B.px = t; A.face(); B.face(); }
	step( 2 );
	for ( const k of [ 0, 1 ] ) g.input.pads[ k ].clear();
	seen = [];

}

const press = ( i, ...a ) => a.forEach( ( x ) => g.input.press( i, x ) );
const hold = ( i, a, on = true ) => g.input.hold( i, a, on );
const BUTTONS = { jab: [ 'light' ], roundhouse: [ 'medium' ], heavy: [ 'heavy' ], sweep: [ 'medium', 'down' ], uppercut: [ 'heavy', 'down' ], axekick: [ 'medium', 'fwd' ], throw: [ 'light', 'medium' ], airPunch: [ 'light', 'air' ], airKick: [ 'medium', 'air' ], airSpike: [ 'heavy', 'air' ] };

function perform( i, id ) {

	const f = sim.fighters[ i ], spec = BUTTONS[ id ];
	if ( spec.includes( 'air' ) ) { f.y = f.py = 0.9; f.vy = 3; f.go( 'air' ); }
	if ( spec.includes( 'down' ) ) hold( i, 'down' );
	if ( spec.includes( 'fwd' ) ) hold( i, f.forward );
	press( i, ...spec.filter( ( s ) => ! [ 'air', 'down', 'fwd' ].includes( s ) ) );

}

// ---- frame data: the hit lands exactly `startup` ticks after the move starts, and a whiff lasts startup + active + recovery
const frames = {};
for ( const i of [ 0, 1 ] ) for ( const id in BUTTONS ) {

	const mv = sim.fighters[ i ].moves[ id ];
	arena( id === 'throw' ? 0.95 : 1.15, i ? - 1 : 1 );
	perform( i, id );
	until( () => first( 'hit' ), 90 );
	const s = first( 'move:start', ( p ) => p.f === i ), h = first( 'hit' ), act = first( 'move:active', ( p ) => p.f === i );
	const want = mv.startup + ( id === 'throw' ? 20 : 0 );
	check( s && s.p.move === id, `${ i }:${ id } did not start (${ s?.p.move })` );
	check( h && h.tick - s.tick === want, `${ i }:${ id } hit after ${ h ? h.tick - s?.tick : 'never' } ticks, expected ${ want }` );
	check( act && act.tick - s.tick === mv.startup, `${ i }:${ id } move:active at ${ act?.tick - s?.tick }` );
	check( first( 'hitstop' ) && first( 'shake' ), `${ i }:${ id } no hitstop/shake` );
	if ( h ) frames[ `${ i }:${ id }` ] = [ h.tick - s.tick, h.p.damage, h.p.pos.x.toFixed( 2 ) ];

	// whiff duration
	if ( ! mv.air ) {

		arena( 6 );
		perform( i, id );
		step(); const t0 = first( 'move:start' )?.tick;
		hold( i, 'down', false ); hold( i, 'left', false ); hold( i, 'right', false );
		until( () => first( 'move:end' ), 120 );
		const d = first( 'move:end' )?.tick - t0;
		check( d === mv.startup + mv.active + mv.recovery, `${ i }:${ id } whiff lasted ${ d }, expected ${ mv.startup + mv.active + mv.recovery }` );
		check( first( 'whiff' ), `${ i }:${ id } no whiff event` );

	}

}

// ---- guard: mid with either, low crouching, overhead standing, throw never; both directions
for ( const i of [ 0, 1 ] ) for ( const side of [ 1, - 1 ] ) for ( const id in BUTTONS ) for ( const how of [ 'stand', 'crouch', 'button' ] ) {

	const mv = sim.fighters[ i ].moves[ id ], v = 1 - i;
	arena( id === 'throw' ? 0.95 : 1.15, i ? - side : side );
	const d = sim.fighters[ v ];
	if ( how === 'button' ) hold( v, 'guard' ); else hold( v, d.backward );
	if ( how === 'crouch' ) hold( v, 'down' );
	step( 1 );
	perform( i, id );
	until( () => first( 'hit' ) || first( 'block' ), 90 );
	const low = how === 'crouch';
	const expect = mv.height === 'throw' ? 'hit' : mv.height === 'low' ? ( low ? 'block' : 'hit' ) : mv.height === 'overhead' ? ( low ? 'hit' : 'block' ) : 'block';
	const got = first( 'hit' ) ? 'hit' : first( 'block' ) ? 'block' : 'nothing';
	// a high attack may simply miss a croucher, which is also correct
	check( got === expect || ( got === 'nothing' && low && mv.box[ 1 ] > 1 ), `guard ${ i }:${ id } side ${ side } ${ how }: ${ got }, expected ${ expect }` );

}

// ---- projectiles: guard, and clash
for ( const i of [ 0, 1 ] ) {

	arena( 5.5, i ? - 1 : 1 );
	press( i, 'projectile' );
	until( () => first( 'projectile:hit' ), 200 );
	check( first( 'projectile:spawn' ) && first( 'projectile:hit', ( p ) => p.victim === 1 - i ), `projectile ${ i } did not hit` );
	check( first( 'projectile:end' ), 'no projectile:end' );
	arena( 5.5, i ? - 1 : 1 );
	hold( 1 - i, 'guard' ); press( i, 'projectile' );
	until( () => first( 'projectile:hit' ), 200 );
	check( first( 'projectile:hit', ( p ) => p.blocked ) && first( 'block' ), `projectile ${ i } not blocked` );

}

arena( 6 );
press( 0, 'projectile' ); step( 8 ); press( 1, 'projectile' );
until( () => first( 'clash' ) || first( 'hit' ), 200 );
check( first( 'clash' ) && ! first( 'hit' ), 'projectiles did not clash' );

// ---- cross-up: after jumping or teleporting behind, "back" is the other direction
for ( const correct of [ true, false ] ) {

	arena( 1.6 );
	press( 0, 'teleport' );
	until( () => first( 'teleport' ), 30 );
	check( first( 'teleport' ) && A.x > B.x, 'teleport did not get behind' );
	step( 4 );
	hold( 1, correct ? 'right' : 'left' ); // B now faces right..A is on its right, so back is left
	press( 0, 'light' );
	until( () => first( 'hit' ) || first( 'block' ), 60 );
	const got = first( 'block' ) ? 'block' : first( 'hit' ) ? 'hit' : 'nothing';
	check( got === ( correct ? 'hit' : 'block' ), `cross-up holding ${ correct ? 'old' : 'new' } back: ${ got }` );

}

arena( 1.5 );
hold( 0, 'right' ); hold( 0, 'up' );
step( 6 ); hold( 0, 'up', false );
until( () => A.x > B.x + 0.2 || A.y === 0 && sim.tick > 60, 80 );
notes.jumpOver = { crossed: A.x > B.x, ax: + A.x.toFixed( 2 ), bx: + B.x.toFixed( 2 ) };
check( A.x > B.x, 'full jump does not cross up' );

// ---- corner: pushback goes to the attacker, nobody leaves the stage, one wall bounce per combo
arena( 1.1, 1, 10.9 );
let out = 0;
const inside = () => { for ( const f of sim.fighters ) if ( Math.abs( f.x ) > 12.001 || f.y < 0 || ! Number.isFinite( f.x + f.y ) ) out ++; };
const ax0 = A.x;
for ( const b of [ 'light', 'light', 'medium', 'heavy' ] ) { press( 0, b ); for ( let k = 0; k < 16; k ++ ) { step(); inside(); } }
step( 60 ); inside();
check( out === 0, 'left the stage in the corner' );
check( A.x < ax0, `attacker not pushed out of the corner (${ ax0.toFixed( 2 ) } -> ${ A.x.toFixed( 2 ) })` );
notes.cornerWallbounces = seen.filter( ( e ) => e.type === 'wallbounce' ).length;
check( notes.cornerWallbounces === 1, `wall bounces in one corner combo: ${ notes.cornerWallbounces }` );

// ---- combo routes: light > medium > heavy > special, and launcher > air > spike > ground bounce
function route( i, seq ) {

	arena( 1.15, i ? - 1 : 1 );
	const f = sim.fighters[ i ], v = f.opp;
	const hits = [];
	for ( const [ buttons, dir ] of seq ) {

		if ( buttons === 'up' ) {

			hold( i, 'down', false ); press( i, 'up' ); until( () => f.airborne && f.state === 'air', 40 ); continue;

		}

		if ( dir ) hold( i, 'down' ); else hold( i, 'down', false );
		press( i, buttons );
		const n = seen.filter( ( e ) => e.type === 'hit' ).length;
		until( () => seen.filter( ( e ) => e.type === 'hit' ).length > n, 60 );
		step( 1 );

	}

	hold( i, 'down', false );
	const list = seen.filter( ( e ) => e.type === 'hit' ).map( ( e ) => e.p );
	step( 150 );
	return { moves: list.map( ( p ) => p.move ).join( '>' ), combo: list.at( - 1 )?.combo, damage: list.reduce( ( a, p ) => a + p.damage, 0 ), first: list[ 0 ]?.damage, scaled: list.map( ( p ) => p.damage ), bounce: !! first( 'groundbounce' ) };

}

for ( const i of [ 0, 1 ] ) {

	const g1 = route( i, [ [ 'light' ], [ 'light' ], [ 'medium' ], [ 'heavy' ], [ 'projectile' ] ] );
	const g2 = route( i, [ [ 'light' ], [ 'medium' ], [ 'heavy', 1 ], [ 'up' ], [ 'light' ], [ 'medium' ], [ 'heavy' ] ] );
	notes[ 'route' + i ] = { ground: g1, air: g2 };
	check( g1.combo >= 4, `ground route ${ i }: ${ g1.moves } combo ${ g1.combo }` );
	check( g2.combo >= 6 && g2.bounce, `air route ${ i }: ${ g2.moves } combo ${ g2.combo } bounce ${ g2.bounce }` );
	check( g2.scaled.at( - 1 ) < sim.fighters[ i ].moves.airSpike.damage * 0.85, `no damage scaling ${ i }` );

}

// ---- supers, clash, ultimates, teleport cost, meter
for ( const i of [ 0, 1 ] ) {

	arena( 4, i ? - 1 : 1, 0, 1.2 );
	const v = sim.fighters[ 1 - i ], hp = v.hp;
	press( i, 'super' );
	until( () => first( 'super:end' ), 400 );
	step( 90 );
	const types = [ 'super:start', 'super:beat', 'beam:charge', 'beam:start', 'beam:hit', 'beam:end', 'super:end', 'slowmo' ];
	for ( const t of types ) check( first( t ), `super ${ i }: no ${ t }` );
	notes[ 'super' + i ] = { damage: Math.round( hp - v.hp ), hits: seen.filter( ( e ) => e.type === 'beam:hit' ).length, meter: + sim.fighters[ i ].meter.toFixed( 2 ) };
	check( sim.fighters[ i ].meter < 0.6, `super ${ i } meter not spent` );

	arena( 4, i ? - 1 : 1, 0, 1.2 );
	hold( 1 - i, 'guard' ); press( i, 'super' );
	until( () => first( 'super:end' ), 400 );
	check( first( 'block', ( p ) => p.kind === 'super' ) && ! first( 'hit' ), `super ${ i } not blockable` );

	arena( 3.5, i ? - 1 : 1, 0, 3 );
	const v2 = sim.fighters[ 1 - i ], hp2 = v2.hp;
	press( i, 'ultimate' );
	step( 2 ); const t0 = engine.time.real, s0 = sim.tick;
	let frames_ = 0;
	until( () => { frames_ ++; return first( 'super:end' ); }, 900 );
	step( 100 );
	notes[ 'ultimate' + i ] = { seconds: + ( frames_ / 60 ).toFixed( 2 ), damage: Math.round( hp2 - v2.hp ), beats: seen.filter( ( e ) => e.type === 'super:beat' ).map( ( e ) => e.p.beat ).join( ' ' ), cuts: seen.filter( ( e ) => e.type === 'camera:cut' ).length, meter: + sim.fighters[ i ].meter.toFixed( 2 ) };
	check( first( 'super:end' ) && v2.hp < hp2 - 200, `ultimate ${ i } failed` );
	check( frames_ / 60 > 4 && frames_ / 60 < 7.5, `ultimate ${ i } took ${ frames_ / 60 } s` );
	inside();

}

arena( 5, 1, 0, 1.2 );
press( 0, 'super' ); step( 30 ); press( 1, 'super' );
until( () => sim.clashState, 300 ); step( 2 );
check( ! g.director.shot && g.state.clash?.p > 0.14, 'the clash must be framed on both fighters and shown on the HUD' );
until( () => ! sim.supers[ 0 ] && ! sim.supers[ 1 ], 600 );
check( g.state.clash === null, 'the clash bar stayed after the clash' );
check( first( 'clash' ) && seen.filter( ( e ) => e.type === 'super:end' ).length === 2, 'beam clash did not happen' );
notes.beamClash = seen.filter( ( e ) => e.type === 'clash' ).length;
{

	// equal mashing must be a coin toss
	const { clashBeams } = await import( '/src/game/supers.js' ), { makeRng } = await import( '/src/game/constants.js' ), none = () => {};
	let won = 0;
	for ( let seed = 1; seed <= 3000; seed ++ ) {

		let lost = - 1;
		const supers = [ 1, - 1 ].map( ( d, i ) => ( { beam: { phase: 'fire', origin: { x: - 2 * d, y: 1 }, dir: { x: d }, length: 4 }, hits: 0, f: { pad: { take: () => false }, c: { super: { hits: 8 } } }, end() { lost = i; } } ) );
		const s = { supers, rng: makeRng( seed ), stop: none, slowmo: none, emit: none, shake: none };
		for ( let t = 0; t < 200 && lost < 0; t ++ ) clashBeams( s );
		if ( lost === 1 ) won ++;

	}

	notes.clashShare = + ( won / 3000 ).toFixed( 3 );
	check( Math.abs( notes.clashShare - 0.5 ) < 0.04, 'beam clash favours one side' );

}

arena( 3, 1, 0, 1 ); press( 0, 'teleport' ); step( 3 ); check( Math.abs( A.meter - 0.5 ) < 0.01, 'teleport cost' );
arena( 3, 1, 0, 0 ); hold( 0, 'charge' ); step( 120 ); hold( 0, 'charge', false ); step( 3 );
check( A.meter > 1 && first( 'charge:start' ) && first( 'charge:stop' ) && first( 'powerup' ), `charge: meter ${ A.meter.toFixed( 2 ) }` );

// ---- movement
arena( 6 ); press( 0, 'right' ); step( 4 ); press( 0, 'right' ); step( 3 ); check( first( 'dash' ), 'double tap does not dash' );
arena( 3 ); press( 0, 'left' ); step( 4 ); press( 0, 'left' ); step( 3 ); check( first( 'backdash' ) && A.invul > 0, 'backdash has no invulnerability' );
arena( 3 ); press( 0, 'up' ); step( 40 ); const short = seen.length; let peak = 0;
arena( 3 ); press( 0, 'up' ); for ( let k = 0; k < 50; k ++ ) { step(); peak = Math.max( peak, A.y ); }
const hop = peak; peak = 0;
arena( 3 ); hold( 0, 'up' ); for ( let k = 0; k < 60; k ++ ) { step(); peak = Math.max( peak, A.y ); }
hold( 0, 'up', false );
notes.jump = { hop: + hop.toFixed( 2 ), full: + peak.toFixed( 2 ) };
check( peak > hop * 1.5 && first( 'jump' ) && first( 'land' ), 'short and high jump' );
arena( 3 ); hold( 0, 'up' ); step( 14 ); hold( 0, 'up', false ); step( 1 ); press( 0, 'up' ); step( 2 ); check( seen.filter( ( e ) => e.type === 'jump' ).length === 2, 'double jump' );
press( 0, 'dash' ); step( 2 ); check( first( 'airdash' ), 'air dash' );

// ---- input buffer: a press made during recovery comes out on the first free frame
arena( 6 ); press( 0, 'light' ); step( 12 ); press( 0, 'medium' ); step( 20 );
const moves = seen.filter( ( e ) => e.type === 'move:start' ).map( ( e ) => e.p.move );
check( moves.join() === 'jab,roundhouse', `buffer: ${ moves.join() }` );

// ---- rounds: KO, result, rematch
g.setMode( 'versus' );
g.skipIntro( { gap: 1.1 } );
for ( let r = 0; r < 2; r ++ ) {

	until( () => g.state.phase === 'fight', 600 );
	step( 2 ); seen = [];
	B.hp = 5; A.x = A.px = - 0.55; B.x = B.px = 0.55; press( 0, 'light' );
	until( () => first( 'round:end' ), 60 );
	const e = first( 'round:end' );
	check( e && e.p.winner === 0 && e.p.ko && e.p.perfect, `round ${ r }: bad round:end ${ JSON.stringify( e?.p ) }` );
	check( g.state.phase === 'ko' && first( 'slowmo' ), 'no KO phase' );
	until( () => g.state.phase !== 'ko', 900 );

}

check( g.state.phase === 'result' && g.state.players[ 0 ].wins === 2 && first( 'match:end' ), `after two KOs: ${ g.state.phase } ${ g.state.players[ 0 ].wins }` );
seen = []; g.start(); step( 2 );
check( g.state.phase === 'intro' && first( 'match:intro' ) && first( 'match:reset' ), 'rematch' );
until( () => g.state.phase === 'fight', 600 );
check( first( 'round:start' ) && first( 'round:fight' ) && g.state.players[ 0 ].wins === 0, 'intro to fight' );
// time over
step( 5 ); B.hp = 500; g.state.timer = 1; seen = []; step( 70 );
check( first( 'round:end', ( p ) => p.winner === 0 && ! p.ko ), 'time over' );
// pause
g.skipIntro(); g.pause( true ); const at = sim.tick; step( 30 ); check( sim.tick === at && engine.time.scale === 0, 'pause' ); g.pause( false ); step( 3 ); check( sim.tick > at, 'unpause' );

return { fails: fails.length, list: fails.slice( 0, 40 ), frames: Object.keys( frames ).length, notes };
