// Extra cost of giSample() inside the lighting pass: no GI compute runs in either case, only the sampling flag differs.
await G.step( 150 );
const T = engine.gpu.timer, s = { ambient: [], sampled: [] };
engine.toggles.gi = engine.toggles.ssgi = false;
for ( let rep = 0; rep < 12; rep ++ ) for ( const k of [ 'ambient', 'sampled' ] ) {

	ctx.gi.debug.state.forceSample = k === 'sampled';
	await G.step( 12 );
	let seen = T.results.frame;
	for ( let i = 0; i < 20; i ++ ) {

		await G.step( 1 ); await new Promise( ( r ) => setTimeout( r, 0 ) );
		if ( T.results.frame !== seen ) { seen = T.results.frame; s[ k ].push( T.results.passes.lighting ); }

	}

}
ctx.gi.debug.state.forceSample = false;
engine.toggles.gi = engine.toggles.ssgi = true;
const q = ( a, p ) => { a.sort( ( x, y ) => x - y ); return + a[ Math.floor( ( a.length - 1 ) * p ) ].toFixed( 3 ); };
return Object.fromEntries( Object.entries( s ).map( ( [ k, v ] ) => [ k, { p10: q( v, 0.1 ), p25: q( v, 0.25 ), p50: q( v, 0.5 ) } ] ) );
