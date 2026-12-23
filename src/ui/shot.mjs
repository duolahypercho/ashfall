// Like tools/run.mjs, but captures the whole page (canvas + DOM). Inside the script: G, engine, ctx, shot(name), key(code).
//
//   node src/ui/shot.mjs "only=ui,game&size=1920x1080" @src/ui/shots/hud.js
//
// Writes .snaps/ui-<name>.png. Own throwaway profile, always killed at the end.
import { spawn } from 'node:child_process';
import { readFileSync, writeFileSync, mkdtempSync, mkdirSync, rmSync, existsSync, readdirSync } from 'node:fs';
import { tmpdir, homedir } from 'node:os';
import { join } from 'node:path';

const TIMEOUT = Number( process.env.RUN_TIMEOUT ?? 100 ) * 1000;
const [ query = '', scriptArg = 'await shot("page")' ] = process.argv.slice( 2 );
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

mkdirSync( '.snaps', { recursive: true } );
const profile = mkdtempSync( join( tmpdir(), 'ashfall-ui-' ) );
const chrome = spawn( findChromium(), [
	'--headless=new', '--remote-debugging-port=0', `--user-data-dir=${ profile }`, '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--disable-sync', '--disable-background-networking', '--disable-component-update',
	'--enable-unsafe-webgpu', '--enable-gpu', '--use-angle=metal', '--ignore-gpu-blocklist', '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows',
	'--enable-dawn-features=allow_unsafe_apis,disable_timestamp_query_conversion=0', '--mute-audio', '--window-size=1920,1080', 'about:blank'
], { stdio: [ 'ignore', 'ignore', 'pipe' ] } );

let done = false;
const finish = ( code ) => {

	if ( done ) return; done = true;
	const cleanup = () => { try { rmSync( profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 } ); } catch {} process.exit( code ); };
	chrome.once( 'exit', cleanup );
	chrome.kill( 'SIGTERM' );
	setTimeout( () => { chrome.kill( 'SIGKILL' ); cleanup(); }, 3000 );

};

process.on( 'SIGINT', () => finish( 130 ) ); process.on( 'SIGTERM', () => finish( 143 ) );
const guard = setTimeout( () => { console.log( 'TIMEOUT' ); finish( 1 ); }, TIMEOUT );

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
	const seen = new Set();
	handlers.set( 'Runtime.consoleAPICalled', ( p ) => {

		const text = p.args.map( ( a ) => a.value ?? a.description ?? a.type ).join( ' ' ).slice( 0, 1500 );
		if ( p.type === 'debug' || /\[vite\]/.test( text ) || seen.has( text ) || seen.size > 20 ) return;
		seen.add( text ); console.log( `[${ p.type }] ${ text }` );

	} );
	handlers.set( 'Runtime.exceptionThrown', ( p ) => { console.log( '[exception]', ( p.exceptionDetails.exception?.description ?? p.exceptionDetails.text ).slice( 0, 1500 ) ); code = 1; } );
	handlers.set( 'Runtime.bindingCalled', async ( p ) => {

		const { data } = await send( 'Page.captureScreenshot', { format: 'png' } );
		writeFileSync( `.snaps/ui-${ p.payload }.png`, Buffer.from( data, 'base64' ) );
		console.log( 'shot .snaps/ui-' + p.payload + '.png' );
		await send( 'Runtime.evaluate', { expression: 'window.__shotDone()' } );

	} );
	await send( 'Runtime.enable' ); await send( 'Page.enable' );
	await send( 'Runtime.addBinding', { name: '__shotReq' } );
	const q = new URLSearchParams( query );
	if ( ! q.has( 'manual' ) && ! q.has( 'live' ) ) q.set( 'manual', '' );
	if ( ! q.has( 'size' ) ) q.set( 'size', '1920x1080' );
	const [ w, h ] = q.get( 'size' ).split( 'x' ).map( Number );
	await send( 'Emulation.setDeviceMetricsOverride', { width: w, height: h, deviceScaleFactor: 1, mobile: false } );
	await send( 'Page.navigate', { url: `${ process.env.GAME_URL ?? 'http://localhost:5173/' }?${ q }` } );
	const wrapped = `(async () => {
		await new Promise((r, j) => { const t0 = performance.now(); const f = () => window.__ready ? r() : performance.now() - t0 > 60000 ? j(new Error('boot timed out: ' + (window.__bootErrors||[]).join(' '))) : setTimeout(f, 50); f(); });
		const G = window.G, engine = G.engine, ctx = G.ctx;
		const shot = async (name) => { engine.frame(1e-4, () => ctx.ui.update(0)); await new Promise((r) => setTimeout(r, 450)); engine.frame(1e-4, () => ctx.ui.update(0)); await new Promise((r) => { window.__shotDone = r; window.__shotReq(name); }); };
		const key = (code) => document.body.dispatchEvent(new KeyboardEvent('keydown', { code, bubbles: true }));
		document.getElementById('boot').style.display = 'none';
		const value = await (async () => { ${ body }
		})();
		return JSON.stringify({ value, errors: G.errors() });
	})()`;
	const r = await send( 'Runtime.evaluate', { expression: wrapped, awaitPromise: true, returnByValue: true } );
	if ( r.exceptionDetails ) { console.log( 'SCRIPT ERROR:', r.exceptionDetails.exception?.description ?? r.exceptionDetails.text ); code = 1; } else {

		const { value, errors } = JSON.parse( r.result.value );
		if ( value !== undefined ) console.log( typeof value === 'string' ? value : JSON.stringify( value ) );
		if ( errors.length ) { console.log( `${ errors.length } ERRORS:\n` + errors.slice( 0, 4 ).join( '\n---\n' ).slice( 0, 3000 ) ); code = 1; }

	}

} catch ( e ) { console.log( 'RUNNER ERROR:', e.message ); code = 1; }

clearTimeout( guard );
finish( code );
