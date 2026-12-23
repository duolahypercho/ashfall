// GPU cost at 2560x1440. node tools/run.mjs "only=particles&size=2560x1440" @src/vfx/particles/bench-test.js
// Sparks and the smoke composite draw inside shared passes, so each moment is measured with particles on and off.
const run = async ( label, setup, n = 60 ) => {

	await setup();
	const on = await G.bench( n, 1 / 600 ); // tiny dt keeps the moment alive while it is measured
	const passes = Object.fromEntries( Object.entries( on.passes ).filter( ( [ k ] ) => /particles|transparent|backdrop/.test( k ) ) );
	engine.toggles.particles = false;
	const off = await G.bench( n, 1 / 600 );
	engine.toggles.particles = true;
	log( label, { on: on.gpu.p50, off: off.gpu.p50, delta: + ( on.gpu.p50 - off.gpu.p50 ).toFixed( 2 ), cpu: on.cpu.p50, passes } );

};
await run( 'ambient only', async () => { await G.step( 20 ); } );
await run( 'heavy hit', async () => { await G.until( 'hit', 0 ); await G.until( 'hit', 0 ); await G.until( 'hit', 0 ); await G.until( 'hit', 6 ); } );
await run( 'beam', async () => { await G.until( 'beam:start', 30 ); } );
await run( 'slam column', async () => { await G.until( 'super:beat', 0 ); await G.until( 'super:beat', 0 ); await G.until( 'super:beat', 30 ); } );
// screen full of smoke: the whole ring of large sprites around the fight
await run( 'stress full ring', async () => {

	const c = engine.camera.position.clone().set( 0, 1, 0 );
	for ( let i = 0; i < 40; i ++ ) { c.x = - 5 + ( i % 11 ); ctx.particles.emit( 'smoke', { pos: c, count: 60, radius: 0.7, speed: 2, life: 8 } ); await G.step( 1 ); }
	await G.step( 30 );

} );
return G.errors();
