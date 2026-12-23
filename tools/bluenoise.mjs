// Generates a 128x128 RGBA blue-noise tile with void-and-cluster (Ulichney 1993), one independent pattern per channel.
// Usage: node tools/bluenoise.mjs  ->  public/bluenoise128.bin (65536 bytes, rgba8)
import fs from 'node:fs';

const N = 128, NN = N * N, SIGMA = 1.9, R = 9;

function mulberry( a ) {

	return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul( a ^ a >>> 15, 1 | a ); t = t + Math.imul( t ^ t >>> 7, 61 | t ) ^ t; return ( ( t ^ t >>> 14 ) >>> 0 ) / 4294967296; };

}

const kernel = [];
for ( let y = - R; y <= R; y ++ ) for ( let x = - R; x <= R; x ++ ) kernel.push( [ x, y, Math.exp( - ( x * x + y * y ) / ( 2 * SIGMA * SIGMA ) ) ] );

function channel( seed ) {

	const rnd = mulberry( seed );
	const e = new Float64Array( NN ), on = new Uint8Array( NN ), rank = new Int32Array( NN );
	const splat = ( e, i, s ) => { const px = i % N, py = ( i / N ) | 0; for ( const [ x, y, w ] of kernel ) e[ ( ( py + y + N ) % N ) * N + ( px + x + N ) % N ] += s * w; };
	const cluster = ( e, on ) => { let b = - 1, m = - Infinity; for ( let i = 0; i < NN; i ++ ) if ( on[ i ] && e[ i ] > m ) { m = e[ i ]; b = i; } return b; };
	const vd = ( e, on ) => { let b = - 1, m = Infinity; for ( let i = 0; i < NN; i ++ ) if ( ! on[ i ] && e[ i ] < m ) { m = e[ i ]; b = i; } return b; };

	const initial = Math.floor( NN * 0.1 );
	let c = 0;
	while ( c < initial ) { const i = ( rnd() * NN ) | 0; if ( ! on[ i ] ) { on[ i ] = 1; splat( e, i, 1 ); c ++; } }
	for ( ;; ) { const a = cluster( e, on ); on[ a ] = 0; splat( e, a, - 1 ); const b = vd( e, on ); on[ b ] = 1; splat( e, b, 1 ); if ( a === b ) break; }

	const e1 = e.slice(), on1 = on.slice();
	for ( let r = initial - 1; r >= 0; r -- ) { const a = cluster( e1, on1 ); on1[ a ] = 0; splat( e1, a, - 1 ); rank[ a ] = r; }
	for ( let r = initial; r < NN; r ++ ) { const b = vd( e, on ); on[ b ] = 1; splat( e, b, 1 ); rank[ b ] = r; }
	return rank;

}

const out = new Uint8Array( NN * 4 );
for ( let ch = 0; ch < 4; ch ++ ) {

	const rank = channel( 1337 + ch * 7919 );
	for ( let i = 0; i < NN; i ++ ) out[ i * 4 + ch ] = Math.floor( rank[ i ] / NN * 256 );

}

fs.mkdirSync( 'public', { recursive: true } );
fs.writeFileSync( 'public/bluenoise128.bin', out );
console.log( 'wrote public/bluenoise128.bin', out.length );
