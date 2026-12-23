// Headless test runner. Loads the game in its own Chromium with a real GPU, runs a script against it, prints the result.
//
//   node tools/run.mjs "only=dirt" "await G.step(90); await G.snap('dirt-a'); return G.bench(120)"
//   node tools/run.mjs "only=dirt" @path/to/script.js
//
// First argument: URL query (manual and size=1920x1080 are added unless given). Second: body of an async function, or @file.
// Inside the script: G (window.G), engine, ctx, THREE-free helpers: log(...). Whatever it returns is printed as JSON.
// Exit code 1 when the page failed to boot, the script threw, or WebGPU reported errors.
//
// Uses the Chromium that Playwright already installed on this machine (override with CHROMIUM=/path/to/binary).
// It has its own throwaway profile and is not throttled, so frame times are trustworthy when the GPU is otherwise idle.
import { spawn } from 'node:child_process';
import { readFileSync, mkdtempSync, rmSync, existsSync, readdirSync } from 'node:fs';
import { tmpdir, homedir } from 'node:os';
import { join } from 'node:path';

const TIMEOUT = Number( process.env.RUN_TIMEOUT ?? 170 ) * 1000;
const [ query = '', scriptArg = 'return G.errors()' ] = process.argv.slice( 2 );
const body = scriptArg.startsWith( '@' ) ? readFileSync( scriptArg.slice( 1 ), 'utf8' ) : scriptArg;

function findChromium() {

	if ( process.env.CHROMIUM ) return process.env.CHROMIUM;
	const root = join( homedir(), 'Library/Caches/ms-playwright' );
	for ( const d of existsSync( root ) ? readdirSync( root ).filter( ( n ) => /^chromium-\d+$/.test( n ) ).sort().reverse() : [] ) for ( const arch of [ 'chrome-mac-arm64', 'chrome-mac' ] ) {

		const base = join( root, d, arch );
		if ( ! existsSync( base ) ) continue;
		for ( const app of readdirSync( base ).filter( ( n ) => n.endsWith( '.app' ) ) ) {

			const bin = join( base, app, 'Contents/MacOS', app.replace( '.app', '' ) );
			if ( existsSync( bin ) ) return bin;

		}

	}
	throw new Error( 'No Chromium found. Set CHROMIUM=/path/to/binary.' );

}

const profile = mkdtempSync( join( tmpdir(), 'ashfall-run-' ) );
const chrome = spawn( findChromium(), [
	'--headless=new', '--remote-debugging-port=0', `--user-data-dir=${ profile }`, '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--disable-sync', '--disable-background-networking', '--disable-component-update',
	'--enable-unsafe-webgpu', '--enable-gpu', '--use-angle=metal', '--ignore-gpu-blocklist', '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows',
	'--enable-dawn-features=allow_unsafe_apis,disable_timestamp_query_conversion=0', '--mute-audio', '--autoplay-policy=no-user-gesture-required', '--window-size=1920,1080', 'about:blank'
], { stdio: [ 'ignore', 'ignore', 'pipe' ] } );

let done = false;
const finish = ( code ) => {

	if ( done ) return; done = true;
	chrome.once( 'exit', () => { try { rmSync( profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 } ); } catch {} process.exit( code ); } );
	chrome.kill( 'SIGTERM' );
	setTimeout( () => { chrome.kill( 'SIGKILL' ); process.exit( code ); }, 3000 );

};
process.on( 'SIGINT', () => finish( 130 ) ); process.on( 'SIGTERM', () => finish( 143 ) );
const guard = setTimeout( () => { console.log( `TIMEOUT after ${ TIMEOUT / 1000 } s. Split the work into shorter scripts, or set RUN_TIMEOUT.` ); finish( 1 ); }, TIMEOUT );

const wsUrl = await new Promise( ( resolve, reject ) => {

	let buf = '';
	chrome.stderr.on( 'data', ( d ) => { buf += d; const m = buf.match( /DevTools listening on (ws:\/\/\S+)/ ); if ( m ) resolve( m[ 1 ] ); } );
	chrome.on( 'exit', () => reject( new Error( 'Chromium exited early:\n' + buf.slice( - 2000 ) ) ) );

} );

const ws = new WebSocket( wsUrl );
await new Promise( ( r, j ) => { ws.onopen = r; ws.onerror = j; } );
let id = 0, session;
const pending = new Map(), handlers = new Map();
ws.onmessage = ( e ) => {

	const m = JSON.parse( e.data );
	if ( m.id ) { const p = pending.get( m.id ); pending.delete( m.id ); if ( m.error ) p.reject( new Error( m.error.message ) ); else p.resolve( m.result ); } else handlers.get( m.method )?.( m.params );

};
const send = ( method, params = {}, sessionId = session ) => new Promise( ( resolve, reject ) => { pending.set( ++ id, { resolve, reject } ); ws.send( JSON.stringify( { id, method, params, sessionId } ) ); } );

let code = 0;
try {

	const { targetId } = await send( 'Target.createTarget', { url: 'about:blank' }, undefined );
	session = ( await send( 'Target.attachToTarget', { targetId, flatten: true }, undefined ) ).sessionId;
	const seen = new Map();
	handlers.set( 'Runtime.consoleAPICalled', ( p ) => {

		const text = p.args.map( ( a ) => a.value ?? a.description ?? JSON.stringify( a.preview ?? a.type ) ).join( ' ' ).slice( 0, 3000 );
		if ( p.type === 'debug' || /\[vite\]/.test( text ) ) return;
		const n = ( seen.get( text ) ?? 0 ) + 1; seen.set( text, n );
		if ( n <= 1 && seen.size < 40 ) console.log( `[${ p.type }] ${ text }` );

	} );
	handlers.set( 'Runtime.exceptionThrown', ( p ) => { console.log( '[exception]', ( p.exceptionDetails.exception?.description ?? p.exceptionDetails.text ).slice( 0, 3000 ) ); code = 1; } );
	handlers.set( 'Inspector.targetCrashed', () => { console.log( 'PAGE CRASHED' ); finish( 1 ); } );
	// A module that fails to load or to transform never reaches the console: report it with the dev server's message, then stop.
	handlers.set( 'Network.responseReceived', async ( p ) => {

		if ( p.response.status < 400 || /favicon/.test( p.response.url ) ) return;
		const text = await ( await fetch( p.response.url ) ).text().catch( () => '' );
		console.log( `LOAD FAILED ${ p.response.status } ${ p.response.url }\n${ ( text.match( /const error = (\{[\s\S]*?\})\n/ )?.[ 1 ] ?? text ).slice( 0, 1500 ) }` );
		if ( p.type === 'Script' ) { clearTimeout( guard ); finish( 1 ); }

	} );
	await send( 'Network.enable' ); await send( 'Runtime.enable' ); await send( 'Page.enable' ); await send( 'Inspector.enable' );
	const q = new URLSearchParams( query );
	if ( ! q.has( 'manual' ) && ! q.has( 'live' ) ) q.set( 'manual', '' );
	if ( ! q.has( 'size' ) ) q.set( 'size', '1920x1080' );
	const [ w, h ] = q.get( 'size' ).split( 'x' ).map( Number );
	await send( 'Emulation.setDeviceMetricsOverride', { width: Number( q.get( 'vw' ) ?? w ), height: Number( q.get( 'vh' ) ?? h ), deviceScaleFactor: 1, mobile: false } );
	await send( 'Page.navigate', { url: `${ process.env.GAME_URL ?? 'http://localhost:5173/' }?${ q }` } );
	const wrapped = `(async () => {
		await new Promise((r, j) => { const t0 = performance.now(); const f = () => window.__ready ? r() : (window.__bootErrors && !window.G && performance.now() - t0 > 4000) ? j(new Error('boot failed: ' + window.__bootErrors.join('\\n'))) : performance.now() - t0 > 60000 ? j(new Error('boot timed out, last step: ' + document.getElementById('boot-text')?.textContent)) : setTimeout(f, 50); f(); });
		const G = window.G, engine = G.engine, ctx = G.ctx, log = (...a) => console.log(...a.map((x) => typeof x === 'string' ? x : JSON.stringify(x)));
		const value = await (async () => { ${ body }
		})();
		return JSON.stringify({ value, errors: G.errors() });
	})()`;
	const r = await send( 'Runtime.evaluate', { expression: wrapped, awaitPromise: true, returnByValue: true } );
	if ( r.exceptionDetails ) { console.log( 'SCRIPT ERROR:', r.exceptionDetails.exception?.description ?? r.exceptionDetails.text ); code = 1; } else {

		const { value, errors } = JSON.parse( r.result.value );
		if ( value !== undefined ) console.log( typeof value === 'string' ? value : JSON.stringify( value, null, 1 ) );
		if ( errors.length ) { console.log( `\n${ errors.length } WEBGPU/BOOT ERRORS:\n` + errors.slice( 0, 6 ).join( '\n---\n' ).slice( 0, 7000 ) ); code = 1; }

	}

} catch ( e ) { console.log( 'RUNNER ERROR:', e.message ); code = 1; }
clearTimeout( guard );
finish( code );
