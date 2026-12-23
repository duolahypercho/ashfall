// Numerical checks: material conservation, depth limits, stability across time steps, reset.
//   node tools/run.mjs "only=dirt" @src/world/dirt/test.js
const V = engine.camera.position.constructor;
const sim = ctx.dirt.sim;
const out = {}, fail = [];
const check = ( name, ok ) => { if ( ! ok ) fail.push( name ); };
ctx.game.update = () => { engine.time.scale = window.__scale ?? 1; };      // no script: only the events fired here
window.__scale = 1;

sim.heal = 0;                       // healing deliberately creates and destroys material, so it is off for the balance
ctx.dirt.reset();
await G.step( 30 );
const rest = await ctx.dirt.stats();
out.rest = { total: rest.total, clods: rest.clod.n, rocks: rest.rock.n, awakeClods: rest.clod.maxSpeed };
check( 'seeded pebbles are at rest', rest.clod.maxSpeed < 0.05 && rest.rock.maxSpeed < 0.2 );

G.fire( 'knockdown', { f: 0, pos: new V( - 2, 0, 0 ), speed: 14 } );
await G.step( 40 );
G.fire( 'dash', { f: 0, pos: new V( 2, 0, 0.4 ), dir: new V( 1, 0, 0 ) } );
await G.step( 40 );
G.fire( 'super:beat', { f: 1, beat: 'slam', pos: new V( 4, 0, 0 ) } );
await G.step( 30 );
for ( let i = 0; i < 60; i ++ ) { sim.dirt && ctx.dirt.impulse( { type: 'trench', pos: { x: - 6, z: 0.5 }, pos2: { x: 6, z: 0.5 }, radius: 0.5, depth: 0.4, duration: 1 / 60 } ); await G.step( 1 ); }
const mid = await ctx.dirt.stats();
await G.step( 600 );
const end = await ctx.dirt.stats();
for ( const [ k, s ] of [ [ 'mid', mid ], [ 'end', end ] ] ) {

	out[ k ] = { dug: s.dug, total: s.total, errorPct: + ( 100 * Math.abs( s.total ) / Math.max( 0.01, s.dug ) ).toFixed( 2 ), nan: s.nan, minLoose: s.minLoose, laneDepth: s.laneDepth, grit: s.grit, clod: s.clod, rock: s.rock };
	check( k + ': no NaN', s.nan === 0 );
	check( k + ': loose never negative', s.minLoose >= 0 );
	check( k + ': lane depth within the super limit', s.laneDepth <= 0.46 );
	check( k + ': nothing fell through', s.grit.below + s.clod.below + s.rock.below === 0 );
	check( k + ': volume balance within 6 %', Math.abs( s.total ) < 0.06 * s.dug );

}

// stability: zero, huge and slow-motion steps with everything in the air
G.fire( 'super:beat', { f: 1, beat: 'slam', pos: new V( 0, 0, 0 ) } );
await G.step( 5 );
for ( let i = 0; i < 10; i ++ ) engine.frame( 0, () => { engine.time.dt = 0; } );
await G.step( 30, 1 / 30 );
window.__scale = 0.1; await G.step( 30 ); window.__scale = 1;
G.fire( 'charge:start', { f: 0 } ); await G.step( 90 ); G.fire( 'powerup', { f: 0, pos: new V( 0, 0, 0 ) } ); await G.step( 20, 1 / 15 );
await G.step( 240 );
const s = await ctx.dirt.stats();
out.stress = { nan: s.nan, grit: s.grit, clod: s.clod, rock: s.rock, minH: s.minH, maxH: s.maxH };
check( 'stress: no NaN', s.nan === 0 );
check( 'stress: speeds bounded', s.clod.maxSpeed <= 14.5 && s.rock.maxSpeed <= 14.5 );
check( 'stress: nothing fell through', s.grit.below + s.clod.below + s.rock.below === 0 );

// healing and reset
sim.heal = 1;
for ( let i = 0; i < 45; i ++ ) await G.step( 30, 1 / 30 );
const healed = await ctx.dirt.stats();
out.healed = { minH: healed.minH, maxH: healed.maxH };
check( 'holes heal within about 45 s', healed.minH > - 0.05 );
G.fire( 'match:reset' ); await G.step( 5 );
const clean = await ctx.dirt.stats();
out.reset = { total: clean.total, grit: clean.grit.n, clods: clean.clod.n, rocks: clean.rock.n, minH: clean.minH };
check( 'reset gives clean ground', Math.abs( clean.minH ) < 0.001 && clean.grit.n === 0 && clean.clod.n === 3072 );
// fighters must not sink into flat ground because an old height arrives after the reset
for ( let i = 0; i < 30; i ++ ) { ctx.dirt.impulse( { type: 'trench', pos: { x: - 3, z: 0 }, pos2: { x: 3, z: 0 }, radius: 0.5, depth: 0.4, duration: 1 / 60 } ); await G.step( 1 ); }
out.groundHeight = [ ctx.dirt.groundHeight( 0, 0 ) ];
G.fire( 'match:reset' ); await G.step( 12 );
out.groundHeight.push( ctx.dirt.groundHeight( 0, 0 ) );
check( 'the height query is clean after a reset', out.groundHeight[ 0 ] < - 0.1 && Math.abs( out.groundHeight[ 1 ] ) < 0.03 );
out.failed = fail;
return out;
