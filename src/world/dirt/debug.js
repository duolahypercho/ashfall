// Readback checks used by test.js: where is all the material, and is anything broken.
import { baseHeight } from '../../core/terrain.js';
import { CELL, RES } from './gpu.js';

export async function debugStats( engine, sim ) {

	const { gpu } = engine, B = sim.dirt.B, area = CELL * CELL;
	const state = new Float32Array( await gpu.readBuffer( B.state ) );
	const dep = new Uint32Array( await gpu.readBuffer( B.dep ) );
	const grit = new Float32Array( await gpu.readBuffer( B.grit ) );
	const clod = new Float32Array( await gpu.readBuffer( B.clod ) );
	const rock = new Float32Array( await gpu.readBuffer( B.rock ) );
	let ground = 0, dug = 0, loose = 0, pending = 0, nan = 0, minH = 0, maxH = 0, minLoose = 0, laneDepth = 0;
	for ( let y = 0; y < RES; y ++ ) for ( let x = 0; x < RES; x ++ ) {

		const i = y * RES + x, s = state[ i * 4 ], l = state[ i * 4 + 1 ];
		const z = ( y + 0.5 ) * CELL - 24, base = baseHeight( ( x + 0.5 ) * CELL - 24, z );
		if ( ! Number.isFinite( s + l ) ) { nan ++; continue; }
		const d = s + l - base;
		ground += d * area; loose += l * area; if ( d < 0 ) dug -= d * area;
		if ( d < minH ) minH = d; if ( d > maxH ) maxH = d; if ( l < minLoose ) minLoose = l;
		if ( Math.abs( z ) < 1.2 && - d > laneDepth ) laneDepth = - d;
		pending += dep[ i ] * 1e-8;

	}

	const grains = ( data, stride, sizeAt, volAt ) => {

		let n = 0, vol = 0, maxSpeed = 0, maxY = 0, below = 0;
		for ( let o = 0; o < data.length; o += stride ) {

			if ( ! ( data[ o + sizeAt ] > 0 ) ) { if ( Number.isNaN( data[ o + sizeAt ] ) ) nan ++; continue; }
			const x = data[ o ], y = data[ o + 1 ], z = data[ o + 2 ];
			if ( ! Number.isFinite( x + y + z + data[ o + 4 ] + data[ o + 5 ] + data[ o + 6 ] ) ) { nan ++; continue; }
			n ++; vol += data[ o + volAt ];
			maxSpeed = Math.max( maxSpeed, Math.hypot( data[ o + 4 ], data[ o + 5 ], data[ o + 6 ] ) );
			maxY = Math.max( maxY, y );
			if ( y < baseHeight( x, z ) - 0.7 ) below ++;

		}

		return { n, vol, maxSpeed, maxY, below };

	};

	// sleeping bodies keep their resting height in velocity/omega x, so speeds are only meaningful for awake ones
	const g = grains( grit, 16, 3, 7 ), c = grains( clod, 28, 3, 7 ), r = grains( rock, 28, 3, 7 );
	const round = ( x ) => + x.toFixed( 4 );
	return {
		ground: round( ground ), dug: round( dug ), loose: round( loose ), pending: round( pending ),
		grit: { n: g.n, vol: round( g.vol ), maxSpeed: round( g.maxSpeed ), maxY: round( g.maxY ), below: g.below },
		clod: { n: c.n, vol: round( c.vol ), maxSpeed: round( c.maxSpeed ), maxY: round( c.maxY ), below: c.below },
		rock: { n: r.n, vol: round( r.vol ), maxSpeed: round( r.maxSpeed ), maxY: round( r.maxY ), below: r.below },
		total: round( ground + pending + g.vol + c.vol + r.vol ),
		nan, minH: round( minH ), maxH: round( maxH ), minLoose: round( minLoose ), laneDepth: round( laneDepth )
	};

}
