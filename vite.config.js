import { defineConfig } from 'vite';
import fs from 'node:fs';
import path from 'node:path';

const root = path.dirname( new URL( import.meta.url ).pathname );
const snapDir = path.join( root, '.snaps' );

// Dev-only helper: the running game can POST a PNG (or JSON) so a frame can be inspected from disk.
// POST /__snap?name=foo      body: image/png   -> .snaps/foo.png
// POST /__dump?name=foo      body: text/json   -> .snaps/foo.json
function snapPlugin() {

	const handler = ( ext ) => ( req, res ) => {

		if ( req.method !== 'POST' ) { res.statusCode = 405; res.end(); return; }
		const url = new URL( req.url, 'http://x' );
		const name = ( url.searchParams.get( 'name' ) || 'snap' ).replace( /[^a-zA-Z0-9_-]/g, '_' ).slice( 0, 80 );
		const parts = [];
		req.on( 'data', ( c ) => parts.push( c ) );
		req.on( 'end', () => {

			fs.mkdirSync( snapDir, { recursive: true } );
			const file = path.join( snapDir, `${ name }.${ ext }` );
			fs.writeFileSync( file, Buffer.concat( parts ) );
			res.setHeader( 'content-type', 'application/json' );
			res.end( JSON.stringify( { file } ) );

		} );

	};

	return {
		name: 'snap',
		apply: 'serve',
		configureServer( server ) {

			server.middlewares.use( '/__snap', handler( 'png' ) );
			server.middlewares.use( '/__dump', handler( 'json' ) );

		}
	};

}

export default defineConfig( {
	base: './',
	plugins: [ snapPlugin() ],
	server: { watch: { ignored: [ '**/.snaps/**' ] }, hmr: false },
	build: { target: 'esnext', chunkSizeWarningLimit: 4000, assetsInlineLimit: 0, license: { fileName: 'licenses.md' } },
	esbuild: { target: 'esnext' }
} );
