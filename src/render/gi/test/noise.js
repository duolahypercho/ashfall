// Calm-scene stability: how much the half-resolution result and the probe atlas change from frame to frame.
const { debug } = ctx.gi, device = engine.gpu.device;
const half = ( h ) => { const e = ( h >> 10 ) & 31, m = h & 1023, s = h & 0x8000 ? - 1 : 1; return s * ( e === 0 ? m * 2 ** - 24 : ( 1 + m / 1024 ) * 2 ** ( e - 15 ) ); };
async function read( tex ) {

	const row = Math.ceil( tex.width * 8 / 256 ) * 256;
	const buf = device.createBuffer( { size: row * tex.height, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ } );
	const enc = device.createCommandEncoder();
	enc.copyTextureToBuffer( { texture: tex }, { buffer: buf, bytesPerRow: row }, [ tex.width, tex.height ] );
	device.queue.submit( [ enc.finish() ] );
	await buf.mapAsync( GPUMapMode.READ );
	const a = new Uint16Array( buf.getMappedRange().slice( 0 ) );
	buf.destroy();
	const out = new Float32Array( tex.width * tex.height );
	for ( let y = 0; y < tex.height; y ++ ) for ( let x = 0; x < tex.width; x ++ ) out[ y * tex.width + x ] = half( a[ y * row / 2 + x * 4 + 1 ] );
	return out;

}
async function measure( get ) {

	const frames = [];
	for ( let i = 0; i < 8; i ++ ) { await G.step( 1 ); frames.push( await read( get() ) ); }
	const rel = [];
	for ( let p = 0; p < frames[ 0 ].length; p += 3 ) {

		let m = 0, d = 0;
		for ( let i = 0; i < 8; i ++ ) m += frames[ i ][ p ] / 8;
		if ( m < 0.05 ) continue;
		for ( let i = 1; i < 8; i ++ ) d += Math.abs( frames[ i ][ p ] - frames[ i - 1 ][ p ] ) / 7;
		rel.push( d / m );

	}

	rel.sort( ( a, b ) => a - b );
	const at = ( p ) => + ( 100 * rel[ Math.floor( ( rel.length - 1 ) * p ) ] ).toFixed( 2 );
	return { p50: at( 0.5 ), p95: at( 0.95 ), p999: at( 0.999 ) };

}

await G.step( 60 );
engine.gitest.frozen = - 2.5;
ctx.game.update = () => { engine.time.scale = 1; };
await G.step( 200 );
const out = { percentChangePerFrame: { screen: await measure( () => debug.screen.out ), probeAtlas: await measure( () => debug.probes.irr[ debug.probes.front ] ) } };
G.view( 6 ); await G.snap( 'gi-still-gi', 1920 );
G.view( 0 ); await G.snap( 'gi-still', 1920 );
return out;
