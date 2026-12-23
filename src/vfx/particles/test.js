// Smoke test: main moments, every emit kind, match reset and the kill switch.
// node tools/run.mjs "only=particles" @src/vfx/particles/test.js
await G.until( 'hit', 3 );
await G.snap( 'particles-jab' );
await G.until( 'powerup', 14 );
await G.snap( 'particles-powerup' );
await G.until( 'beam:start', 40 );
await G.snap( 'particles-beam' );
const pos = engine.camera.position.clone().set( 0, 1, 0 );
for ( const kind of ctx.particles.kinds ) ctx.particles.emit( kind, { pos, color: 1 } );
await G.step( 5 );
G.fire( 'match:reset', {} );
await G.step( 2 );
await G.snap( 'particles-reset' );
engine.toggles.particles = false;
await G.step( 5 );
engine.toggles.particles = true;
await G.step( 5 );
return { kinds: ctx.particles.kinds, errors: G.errors() };
