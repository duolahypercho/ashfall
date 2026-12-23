// Reaction time: a 100 ms super-beam flash, on the combined GI view and on the final image.
await G.step( 100 );
engine.gitest.on = false; engine.gitest.capOn = false;
await G.step( 80 );
const boom = () => engine.lights.add( { pos: new engine.camera.position.constructor( - 3, 1.2, 0.2 ), pos2: new engine.camera.position.constructor( 5, 1.2, 0.2 ), color: [ 0.1, 0.5, 1.0 ], intensity: 60, range: 14, size: 0.3, life: 0.45 } );
for ( const [ name, view ] of [ [ 'gi-flash-gi', 6 ], [ 'gi-flash', 0 ] ] ) {

	G.view( view );
	await G.step( 60 );
	// remove direct light from the picture: the light is restricted to the probes' view of the world
	boom();
	await G.sheet( name, 16, 2, { cols: 4 } );

}
G.view( 7 );
await G.step( 60 );
boom();
await G.sheet( 'gi-flash-probes', 16, 2, { cols: 4 } );
return { reaction: ctx.gi.stats.reaction, errors: G.errors().length };
