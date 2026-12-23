// GPU cost of every GI pass and of each switch combination. The GPU is shared, so report the low quartile over
// interleaved runs: it is the closest thing to what the pass costs on an idle machine.
await G.step( 150 );
const T = engine.gpu.timer, samples = {};
const modes = [ [ 'both', true, true ], [ 'probesOnly', true, false ], [ 'screenOnly', false, true ], [ 'off', false, false ] ];
for ( let rep = 0; rep < 8; rep ++ ) for ( const [ name, gi, ssgi ] of modes ) {

	engine.toggles.gi = gi; engine.toggles.ssgi = ssgi;
	await G.step( 16 );
	const s = samples[ name ] ??= {};
	let seen = T.results.frame;
	for ( let i = 0; i < 24; i ++ ) {

		await G.step( 1 );
		await new Promise( ( r ) => setTimeout( r, 0 ) );
		if ( T.results.frame === seen ) continue;
		seen = T.results.frame;
		for ( const [ k, v ] of Object.entries( T.results.passes ) ) if ( k.startsWith( 'gi' ) || k === 'lighting' ) ( s[ k ] ??= [] ).push( v );

	}

}
engine.toggles.gi = engine.toggles.ssgi = true;
const q = ( a, p ) => { a.sort( ( x, y ) => x - y ); return + a[ Math.floor( ( a.length - 1 ) * p ) ].toFixed( 3 ); };
return { res: [ engine.width, engine.height ], ...Object.fromEntries( Object.entries( samples ).map( ( [ m, s ] ) => [ m, Object.fromEntries( Object.entries( s ).map( ( [ k, v ] ) => [ k, `${ q( v, 0.25 ) } / p50 ${ q( v, 0.5 ) }` ] ) ) ] ) ) };
