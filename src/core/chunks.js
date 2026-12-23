// Tiny WGSL include system. `#include <name>` on its own line is replaced once per shader (include-guard semantics).
import frame from './wgsl/frame.wgsl?raw';
import common from './wgsl/common.wgsl?raw';

const chunks = new Map( [ [ 'frame', frame ], [ 'common', common ] ] );

export function registerChunk( name, code ) { chunks.set( name, code ); }

export function expand( code, seen = new Set() ) {

	return code.replace( /^[ \t]*#include\s+<([\w./-]+)>[ \t]*$/gm, ( _, name ) => {

		if ( seen.has( name ) ) return '';
		seen.add( name );
		const c = chunks.get( name );
		if ( c === undefined ) throw new Error( `WGSL include not found: <${ name }>` );
		return expand( c, seen );

	} );

}
