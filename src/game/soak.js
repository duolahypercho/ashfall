// AI against AI for several minutes: bounds, NaN and stuck checks plus a histogram of what happened.
//   node tools/run.mjs "only=game" @src/game/soak.js
const g = G.game, sim = g.sim, MINUTES = 3;
const counts = {}, bad = [];
const moves = {};
engine.events.on( '*', ( p, type ) => { counts[ type ] = ( counts[ type ] ?? 0 ) + 1; if ( type === 'move:start' ) moves[ p.f + ':' + p.move ] = ( moves[ p.f + ':' + p.move ] ?? 0 ) + 1; } );
g.setMode( 'demo' ); g.skipIntro( { gap: 4.2 } ); g.stats.clear();
let lastHit = 0, frame = 0, longestQuiet = 0, cpu = 0, matches = 0, rounds = 0;
engine.events.on( 'hit', () => { lastHit = frame; } ); engine.events.on( 'block', () => { lastHit = frame; } );
engine.events.on( 'projectile:spawn', () => { lastHit = frame; } );
engine.events.on( 'match:end', () => matches ++ ); engine.events.on( 'round:end', () => rounds ++ );
const same = [ { s: '', n: 0 }, { s: '', n: 0 } ];
let maxGap = 0, maxY = 0;
for ( frame = 0; frame < MINUTES * 3600; frame ++ ) {

	const a = performance.now();
	engine.time.realDt = 1 / 60; g.update( 1 / 60 ); engine.time.dt = engine.time.scale / 60;
	cpu += performance.now() - a;
	ctx.fighters.update( engine.time.dt );
	const [ A, B ] = sim.fighters;
	for ( const f of sim.fighters ) {

		if ( ! Number.isFinite( f.x + f.y + f.vx + f.vy + f.hp + f.meter ) && bad.length < 20 ) bad.push( `NaN f${ f.i } ${ frame }` );
		if ( ( Math.abs( f.x ) > 12.001 || f.y < - 1e-6 || f.y > 9 ) && bad.length < 20 ) bad.push( `out f${ f.i } x ${ f.x } y ${ f.y } ${ f.state }` );
		const s = same[ f.i ], key = f.state;
		if ( s.s === key && g.state.phase === 'fight' ) s.n ++; else { s.s = key; s.n = 0; }
		if ( s.n === 600 && ! [ 'idle', 'walk' ].includes( key ) && bad.length < 20 ) bad.push( `stuck f${ f.i } in ${ key } at ${ frame }` );
		maxY = Math.max( maxY, f.y );

	}

	for ( const p of sim.projectiles ) if ( ! Number.isFinite( p.pos.x + p.pos.y ) ) bad.push( 'NaN projectile' );
	const c = engine.camera.position;
	if ( ( ! Number.isFinite( c.x + c.y + c.z + engine.camera.fov ) || c.y < 0.2 || c.z < 0.5 ) && bad.length < 20 ) bad.push( `camera ${ c.x } ${ c.y } ${ c.z } ${ frame }` );
	maxGap = Math.max( maxGap, Math.abs( A.x - B.x ) );
	if ( g.state.phase === 'fight' && ! sim.cine ) longestQuiet = Math.max( longestQuiet, frame - lastHit ); else lastHit = frame;
	if ( sim.beams.length > 3 || sim.projectiles.length > 2 ) { bad.push( `leak ${ sim.beams.length } ${ sim.projectiles.length }` ); break; }
	if ( frame % 600 === 599 ) await new Promise( ( r ) => setTimeout( r, 0 ) );

}

return { bad, rounds, matches, gameCpuMsPerFrame: + ( cpu / frame ).toFixed( 3 ), longestQuietSeconds: + ( longestQuiet / 60 ).toFixed( 1 ), maxGap: + maxGap.toFixed( 2 ), maxY: + maxY.toFixed( 2 ), stats: g.stats.summary(), moves, events: counts };
