// Dumps the baked flipbooks to .snaps/particles-atlas.png: per variant every 9th frame, lit from the right, from above and from behind.
// node tools/run.mjs "only=particles" @src/vfx/particles/atlas-test.js
const { device } = engine.gpu, { atlasA, atlasB } = ctx.particles.textures, W = 2048;
const read = async ( tex, layer ) => {

	const buf = device.createBuffer( { size: W * W * 4, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ } ), e = device.createCommandEncoder();
	e.copyTextureToBuffer( { texture: tex, origin: [ 0, 0, layer ] }, { buffer: buf, bytesPerRow: W * 4 }, [ W, W, 1 ] );
	device.queue.submit( [ e.finish() ] );
	await buf.mapAsync( GPUMapMode.READ );
	return new Uint8Array( buf.getMappedRange() );

};

const frames = [ 0, 3, 7, 14, 24, 36, 50, 62 ], T = 192;
const lights = { right: [ 0, 'A' ], top: [ 2, 'A' ], behind: [ 1, 'B' ] };
const out = document.createElement( 'canvas' ); out.width = T * frames.length; out.height = T * 4 * 3;
const g = out.getContext( '2d' );
for ( let v = 0; v < 4; v ++ ) {

	const A = await read( atlasA, v ), B = await read( atlasB, v );
	Object.values( lights ).forEach( ( [ ch, which ], row ) => frames.forEach( ( f, col ) => {

		const img = new ImageData( 256, 256 );
		for ( let y = 0; y < 256; y ++ ) for ( let x = 0; x < 256; x ++ ) {

			const s = ( ( Math.floor( f / 8 ) * 256 + y ) * W + ( f % 8 ) * 256 + x ) * 4, o = ( y * 256 + x ) * 4;
			const a = B[ s + 2 ] / 255, l = ( which === 'A' ? A : B )[ s + ch ] / 255, heat = B[ s + 3 ] / 255;
			const bg = [ 40, 60, 90 ];
			for ( let k = 0; k < 3; k ++ ) img.data[ o + k ] = bg[ k ] * ( 1 - a ) + a * ( 40 + 215 * l * l ) + ( row === 2 ? heat * a * [ 255, 120, 30 ][ k ] : 0 );
			img.data[ o + 3 ] = 255;

		}

		const tmp = new OffscreenCanvas( 256, 256 ); tmp.getContext( '2d' ).putImageData( img, 0, 0 );
		g.drawImage( tmp, col * T, ( v * 3 + row ) * T, T, T );

	} ) );

}

const blob = await new Promise( ( r ) => out.toBlob( r, 'image/png' ) );
return ( await ( await fetch( '/__snap?name=particles-atlas', { method: 'POST', body: blob } ) ).json() ).file;
