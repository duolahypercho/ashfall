// White furnace: uniform sky radiance 1, every surface albedo 1, no sun or lights. Everything must read 1.
const { debug } = ctx.gi, device = engine.gpu.device;
const half = ( h ) => { const e = ( h >> 10 ) & 31, m = h & 1023, s = h & 0x8000 ? - 1 : 1; return s * ( e === 0 ? m * 2 ** - 24 : e === 31 ? Infinity : ( 1 + m / 1024 ) * 2 ** ( e - 15 ) ); };
async function read( tex, floats = false ) {

	const bpp = floats ? 16 : 8, row = Math.ceil( tex.width * bpp / 256 ) * 256;
	const buf = device.createBuffer( { size: row * tex.height, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ } );
	const enc = device.createCommandEncoder();
	enc.copyTextureToBuffer( { texture: tex }, { buffer: buf, bytesPerRow: row }, [ tex.width, tex.height ] );
	device.queue.submit( [ enc.finish() ] );
	await buf.mapAsync( GPUMapMode.READ );
	const raw = buf.getMappedRange().slice( 0 );
	buf.destroy();
	const a = floats ? new Float32Array( raw ) : new Uint16Array( raw ), stride = row / ( floats ? 4 : 2 );
	return ( x, y, c ) => floats ? a[ y * stride + x * 4 + c ] : half( a[ y * stride + x * 4 + c ] );

}
const stats = ( v ) => {

	v.sort( ( a, b ) => a - b );
	const at = ( p ) => + v[ Math.floor( ( v.length - 1 ) * p ) ].toFixed( 3 );
	return { n: v.length, mean: + ( v.reduce( ( a, b ) => a + b, 0 ) / v.length ).toFixed( 4 ), p01: at( 0.01 ), p10: at( 0.1 ), p50: at( 0.5 ), p90: at( 0.9 ), p99: at( 0.99 ) };

};

await G.step( 5 );
debug.state.furnace = true;
debug.state.forceHysteresis = 0.9;
await G.step( 500 );

// probe atlas, interior texels of active probes (value is E / PI)
const data = new Float32Array( await engine.gpu.readBuffer( debug.probes.probeData ) );
const irr = await read( debug.probes.irr[ debug.probes.front ] );
const open = [], all = [];
for ( let p = 0; p < data.length / 4; p ++ ) {

	if ( data[ p * 4 + 3 ] < 0.5 ) continue;
	const x = p % 25, y = Math.floor( p / 25 ) % 8, z = Math.floor( p / 200 );
	for ( let j = 1; j < 7; j ++ ) for ( let i = 1; i < 7; i ++ ) {

		const val = irr( ( x + y * 25 ) * 8 + i, z * 8 + j, 0 );
		all.push( val );
		if ( y >= 4 ) open.push( val );

	}

}

// final half-resolution irradiance on visible surfaces, both layer combinations
const result = {};
for ( const ssgi of [ true, false ] ) {

	engine.toggles.ssgi = ssgi;
	await G.step( 40 );
	const S = debug.screen;
	const out = await read( S.out ), geom = await read( S.geom[ S.current() ], true );
	const v = [], ground = [];
	for ( let y = 0; y < S.h; y += 3 ) for ( let x = 0; x < S.w; x += 3 ) {

		const z = geom( x, y, 0 );
		if ( z <= 0 || z > 14 ) continue;
		const val = out( x, y, 0 ) / Math.PI;
		v.push( val );
		if ( geom( x, y, 2 ) > 0.98 ) ground.push( val );

	}

	result[ ssgi ? 'probes+ssgi' : 'probes only' ] = { visible: stats( v ), upFacing: stats( ground ) };

}

engine.toggles.ssgi = true;
return { activeProbes: all.length / 36, atlasAll: stats( all ), atlasUpperLayers: stats( open ), ...result };
