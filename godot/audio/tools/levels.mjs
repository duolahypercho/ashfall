// Measures the baked files as Godot will play them (decoded): clipping, loudness against the table, spread between
// variations, DC, loop seams, the order of the impacts, and the summed music at every intensity.
//   node audio/tools/levels.mjs [--table]
import { readFileSync, readdirSync, existsSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { homedir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const DIR = join( dirname( fileURLToPath( import.meta.url ) ), '..', 'bank' );
const bundled = join( homedir(), '.local/bin/ffmpeg' );
const FFMPEG = process.env.FFMPEG || ( existsSync( bundled ) ? bundled : 'ffmpeg' );
const manifest = JSON.parse( readFileSync( join( DIR, 'manifest.json' ) ) );
const dB = ( x ) => 20 * Math.log10( Math.max( 1e-9, x ) );
const fails = [], rows = [];
const check = ( ok, what ) => { if ( ! ok ) fails.push( what ); };

function decode( file ) {

	const raw = execFileSync( FFMPEG, [ '-loglevel', 'info', '-i', join( DIR, file ), '-f', 'f32le', '-acodec', 'pcm_f32le', '-' ], { maxBuffer: 1 << 28, stdio: [ 'ignore', 'pipe', 'pipe' ] } );
	const head = readFileSync( join( DIR, file ) ).subarray( 0, 200 );
	const channels = file.endsWith( '.wav' ) ? head.readUInt16LE( 22 ) : head[ head.indexOf( 'vorbis' ) + 10 ];
	const sr = file.endsWith( '.wav' ) ? head.readUInt32LE( 24 ) : head.readUInt32LE( head.indexOf( 'vorbis' ) + 11 );
	const all = new Float32Array( raw.buffer, raw.byteOffset, raw.length >> 2 );
	const n = all.length / channels;
	return { sr, chans: Array.from( { length: channels }, ( _, c ) => Float32Array.from( { length: n }, ( _, i ) => all[ i * channels + c ] ) ) };

}

function measure( { chans, sr } ) {

	let peak = 0, dc = 0, over = 0;
	for ( const c of chans ) {

		let sum = 0;
		for ( const v of c ) { sum += v; const a = Math.abs( v ); if ( a > peak ) peak = a; if ( a >= 0.999 ) over ++; }
		dc = Math.max( dc, Math.abs( sum / c.length ) );

	}

	const w = Math.round( 0.05 * sr ), n = chans[ 0 ].length;
	let best = 0;
	for ( let s = 0; s === 0 || s + w <= n; s += w >> 2 ) {

		let e = 0;
		for ( const c of chans ) for ( let i = s; i < Math.min( s + w, n ); i ++ ) e += c[ i ] * c[ i ];
		best = Math.max( best, e / ( Math.min( w, n ) * chans.length ) );

	}

	return { peak, dc, over, rms: Math.sqrt( best ), seconds: n / sr };

}

function seam( x ) {

	const d = [];
	for ( let i = 1; i < x.length; i += 7 ) d.push( Math.abs( x[ i ] - x[ i - 1 ] ) );
	d.sort( ( a, b ) => a - b );
	return Math.abs( x[ 0 ] - x[ x.length - 1 ] ) / ( d[ Math.floor( d.length * 0.99 ) ] + 1e-9 );

}

const avg = {};
for ( const [ name, s ] of Object.entries( manifest.sounds ) ) {

	const m = s.files.map( ( f ) => { const a = decode( f ); const r = measure( a ); if ( s.loop ) for ( const c of a.chans ) check( seam( c ) < 1.6, `${ f } loop seam ${ seam( c ).toFixed( 2 ) }` ); return r; } );
	const rms = m.map( ( x ) => dB( x.rms ) ), peak = Math.max( ...m.map( ( x ) => x.peak ) );
	const mean = rms.reduce( ( a, b ) => a + b, 0 ) / rms.length;
	check( peak < 0.999, `${ name } clips (peak ${ peak.toFixed( 3 ) })` );
	check( m.every( ( x ) => x.dc < 0.006 ), `${ name } DC offset` );
	check( Math.abs( mean - s.rms ) < 1.8, `${ name } loudness ${ mean.toFixed( 1 ) } dB, table says ${ s.rms }` );
	check( Math.max( ...rms ) - Math.min( ...rms ) < 1.5, `${ name } variations differ by ${ ( Math.max( ...rms ) - Math.min( ...rms ) ).toFixed( 1 ) } dB` );
	avg[ name ] = { rms: mean, peak: dB( peak ), seconds: m[ 0 ].seconds };
	rows.push( `${ name.padEnd( 20 ) }${ String( s.rms ).padStart( 7 ) }${ mean.toFixed( 1 ).padStart( 7 ) }${ dB( peak ).toFixed( 1 ).padStart( 7 ) }${ m[ 0 ].seconds.toFixed( 2 ).padStart( 7 ) } s` );

}

const cues = readdirSync( join( DIR, '..', 'cues' ) ).filter( ( file ) => file.endsWith( '.wav' ) );
for ( const file of cues ) {

	const a = decode( '../cues/' + file );
	const m = measure( a );
	check( a.sr === 48000 && a.chans.length === 2, file + ' format' );
	check( m.over === 0 && m.dc < 0.006 && dB( m.rms ) > -36, file + ' clipped, biased or inaudible' );
	rows.push( file.padEnd( 27 ) + dB( m.rms ).toFixed( 1 ).padStart( 7 ) + dB( m.peak ).toFixed( 1 ).padStart( 7 ) + m.seconds.toFixed( 2 ).padStart( 7 ) + ' s' );

}

// a harder blow is louder and longer; a block and a miss sit clearly apart from a hit
const order = [ 'hitLight', 'hitMedium', 'hitHeavy', 'hitSuper' ];
for ( let i = 1; i < order.length; i ++ ) check( avg[ order[ i ] ].rms > avg[ order[ i - 1 ] ].rms + 0.7 && avg[ order[ i ] ].seconds > avg[ order[ i - 1 ] ].seconds * 1.3, `${ order[ i ] } is not bigger than ${ order[ i - 1 ] }` );
check( avg.whiff.rms < avg.hitLight.rms - 10, 'a miss is not far below a hit' );

// the music as it is summed: gains of audio.gd (keep in step), music bus at 0.62
const LAYERS = { drumA: [ 0.6, 0, 0, 0 ], drumB: [ 0, 0.95, 0, 0 ], drumC: [ 0, 0, 1, 0 ], drumD: [ 0, 0, 0, 1.1 ], perc: [ 0, 0.6, 0.9, 1.1 ], accent: [ 0, 0, 0.9, 1.1 ], osti: [ 0, 0, 0, 1.1 ], bassA: [ 0.45, 0.95, 0, 0 ], bassB: [ 0, 0, 1, 0 ], bassC: [ 0, 0, 0, 1.1 ], lead: [ 0.6, 0.85, 1, 1.05 ], double: [ 0, 0, 1, 1.05 ], pad: [ 1, 0.55, 0.7, 1 ], rush: [ 0, 0, 0.08, 0.96 ] };
manifest.stems.rush = '../cues/rush.ogg';
const stems = Object.fromEntries( Object.entries( manifest.stems ).map( ( [ k, f ] ) => [ k, decode( f ) ] ) );
for ( const [ k, s ] of Object.entries( stems ) ) check( s.chans[ 0 ].length === manifest.loopSamples, `stem ${ k } is ${ s.chans[ 0 ].length } samples, not ${ manifest.loopSamples }` );
for ( const c of stems.rush.chans ) check( seam( c ) < 1.6, 'rush loop seam ' + seam( c ).toFixed( 2 ) );
let previous = -Infinity;
for ( let level = 0; level < 4; level ++ ) {

	const n = manifest.loopSamples, mix = [ new Float32Array( n ), new Float32Array( n ) ];
	for ( const [ k, s ] of Object.entries( stems ) ) {

		const g = LAYERS[ k ][ level ] * 0.62;
		if ( g ) for ( let c = 0; c < 2; c ++ ) for ( let i = 0; i < n; i ++ ) mix[ c ][ i ] += s.chans[ c ][ i ] * g;

	}

	const m = measure( { chans: mix, sr: 48000 } );
	let e = 0, low = Infinity;
	for ( let s = 0; s + 9600 <= n; s += 9600 ) { let w = 0; for ( const c of mix ) for ( let i = s; i < s + 9600; i ++ ) w += c[ i ] * c[ i ]; e += w; low = Math.min( low, w / 19200 ); }
	const whole = dB( Math.sqrt( e / ( 2 * n ) ) );
	check( whole > previous + 0.5, 'music must build at level ' + level );
	previous = whole;
	check( m.peak < 0.89, `music level ${ level } peak ${ dB( m.peak ).toFixed( 1 ) } dBFS` );
	check( dB( Math.sqrt( low ) ) > whole - 18, `music level ${ level } has a hole` );
	rows.push( `music level ${ level }: peak ${ dB( m.peak ).toFixed( 1 ) } dBFS, average ${ whole.toFixed( 1 ) } dB, quietest 200 ms ${ dB( Math.sqrt( low ) ).toFixed( 1 ) } dB` );

}

if ( process.argv.includes( '--table' ) ) console.log( 'name                  target    rms   peak   length\n' + rows.join( '\n' ) );
else console.log( rows.slice( - 4 ).join( '\n' ) );
console.log( `${ Object.keys( manifest.sounds ).length } sounds, ${ Object.values( manifest.sounds ).reduce( ( a, s ) => a + s.files.length, 0 ) } bank files, ${ cues.length } cues, ${ fails.length } failures` );
for ( const f of fails ) console.log( 'FAIL ' + f );
process.exit( fails.length ? 1 : 0 );
