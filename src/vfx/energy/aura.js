// Aura and silhouette ghosts: projects body capsules onto a plane facing the camera (see aura.wgsl).
import * as THREE from 'three/webgpu';
import auraCode from './aura.wgsl?raw';
import { fxPipeline } from './kit.js';

const FLOATS = 120, MAX_GHOSTS = 8, MAX_SEG = 20, GHOST_LIFE = 0.25;

export class Aura {

	static async create( engine, view, noise, ctx ) {

		const a = new Aura();
		a.engine = engine; a.view = view; a.ctx = ctx;
		const { pipe, bgl } = await fxPipeline( engine, 'energy.aura', auraCode, { depth: false, extra: [ 'tex' ] } );
		a.pipe = pipe;
		a.data = new Float32Array( ( 2 + MAX_GHOSTS ) * FLOATS );
		a.buffer = engine.gpu.buffer( 'energy.aura', a.data.byteLength, 'storage' );
		engine.onResize( () => { a.bg = engine.gpu.bindGroup( 'energy.aura', bgl, [ a.buffer, noise, engine.tex.linDepth, engine.tex.gAlbedo ] ); } );
		const snapshot = () => ( { n: 0, a: Array.from( { length: MAX_SEG }, () => new THREE.Vector3() ), b: Array.from( { length: MAX_SEG }, () => new THREE.Vector3() ), r: new Float32Array( MAX_SEG ), c: new THREE.Vector3() } );
		a.body = [ snapshot(), snapshot() ];
		a.ghosts = Array.from( { length: MAX_GHOSTS }, () => ( { ...snapshot(), on: false, age: 0, pal: 0, alpha: 1 } ) );
		a.cursor = 0; a.count = 0;
		a.level = [ 0, 0 ];
		a.q = new THREE.Vector3(); a.c = new THREE.Vector3();
		return a;

	}

	_gather( f, out ) {

		let n = 0;
		for ( const g of this.engine.capsules.groups.values() ) for ( let i = 0; i < g.count && n < MAX_SEG; i ++ ) {

			const c = g.items[ i ];
			if ( c.owner !== f ) continue;
			out.a[ n ].copy( c.a ); out.b[ n ].copy( c.b ); out.r[ n ] = c.r; n ++;

		}

		const v = this.ctx.fighters?.views?.[ f ];
		if ( v && n < MAX_SEG ) { // spikes and mane reach far outside the head capsule

			v.getPoint( 'headTop', out.a[ n ] ); v.getPoint( 'head', out.b[ n ] );
			out.a[ n ].x -= v.facing * 0.07; out.b[ n ].x -= v.facing * 0.13; out.r[ n ] = f ? 0.17 : 0.15; n ++;

		}

		out.n = n;
		out.c.copy( this.engine.fighterAura[ f ].pos );

	}

	/** Freezes the fighter's current silhouette as a fading ghost. */
	ghost( f, alpha = 1 ) {

		const g = this.ghosts[ this.cursor ];
		this.cursor = ( this.cursor + 1 ) % MAX_GHOSTS;
		this._gather( f, g );
		g.on = g.n > 0; g.age = 0; g.pal = f; g.alpha = alpha;

	}

	clear() { for ( const g of this.ghosts ) g.on = false; this.level[ 0 ] = this.level[ 1 ] = 0; this.count = 0; }

	_project( p, C, dC, x ) {

		const v = this.view, d = v.depthOf( p ), k = dC / Math.max( 0.2, d );
		this.q.subVectors( p, v.pos ).multiplyScalar( k ).add( v.pos ).sub( C );
		x[ 0 ] = this.q.dot( v.right ); x[ 1 ] = this.q.dot( v.up );
		return k;

	}

	_write( s, level, mode, pal, alpha, seed ) {

		const d = this.data, o = this.count * FLOATS, v = this.view, C = this.c.copy( s.c ), dC = v.depthOf( C );
		if ( dC < 0.5 || ! s.n ) return;
		let x0 = 1e9, x1 = - 1e9, y0 = 1e9, y1 = - 1e9;
		const A = this._a ?? ( this._a = [ 0, 0 ] ), B = this._b ?? ( this._b = [ 0, 0 ] );
		for ( let i = 0; i < s.n; i ++ ) {

			const ka = this._project( s.a[ i ], C, dC, A ), kb = this._project( s.b[ i ], C, dC, B ), r = ( s.r[ i ] * 1.18 + 0.012 ) * ( ka + kb ) * 0.5;
			const so = o + 20 + i * 4;
			d[ so ] = A[ 0 ]; d[ so + 1 ] = A[ 1 ]; d[ so + 2 ] = B[ 0 ]; d[ so + 3 ] = B[ 1 ];
			d[ o + 100 + i ] = r;
			x0 = Math.min( x0, A[ 0 ] - r, B[ 0 ] - r ); x1 = Math.max( x1, A[ 0 ] + r, B[ 0 ] + r );
			y0 = Math.min( y0, A[ 1 ] - r, B[ 1 ] - r ); y1 = Math.max( y1, A[ 1 ] + r, B[ 1 ] + r );

		}

		const side = mode ? 0.06 : 0.22 + 0.34 * level, top = mode ? 0.06 : 0.3 + 1.9 * level * level;
		d[ o ] = C.x; d[ o + 1 ] = C.y; d[ o + 2 ] = C.z; d[ o + 3 ] = level;
		d[ o + 4 ] = v.right.x; d[ o + 5 ] = v.right.y; d[ o + 6 ] = v.right.z; d[ o + 7 ] = mode;
		d[ o + 8 ] = v.up.x; d[ o + 9 ] = v.up.y; d[ o + 10 ] = v.up.z; d[ o + 11 ] = pal;
		d[ o + 12 ] = x0 - side; d[ o + 13 ] = x1 + side; d[ o + 14 ] = y0 - side * 0.5; d[ o + 15 ] = y1 + top;
		d[ o + 16 ] = s.n; d[ o + 17 ] = alpha; d[ o + 18 ] = seed; d[ o + 19 ] = dC;
		this.count ++;

	}

	update( dt ) {

		this.count = 0;
		const v = this.view;
		for ( const g of this.ghosts ) {

			if ( ! g.on ) continue;
			const t = g.age / GHOST_LIFE;
			if ( t >= 1 ) { g.on = false; continue; }
			this._write( g, 0, 1, g.pal, g.alpha * ( 1 - t * t ), 0 );
			g.age += dt;

		}

		// farther fighter first
		const A = this.engine.fighterAura;
		const order = v.depthOf( A[ 0 ].pos ) > v.depthOf( A[ 1 ].pos ) ? 0 : 1;
		for ( let k = 0; k < 2; k ++ ) {

			const f = k === 0 ? order : 1 - order;
			// flare up fast, die a little slower
			const target = Math.min( A[ f ].level, this.cap?.( f ) ?? 1 );
			this.level[ f ] += ( target - this.level[ f ] ) * ( 1 - Math.exp( - dt * ( target > this.level[ f ] ? 14 : 7 ) ) );
			const L = this.level[ f ];
			if ( L < 0.03 ) continue;
			this._gather( f, this.body[ f ] );
			this._write( this.body[ f ], L, 0, f, Math.min( 1, L * 5 ), f * 7.31 );

		}

		if ( this.count ) this.engine.gpu.queue.writeBuffer( this.buffer, 0, this.data.buffer, 0, this.count * FLOATS * 4 );

	}

	draw( pass ) {

		if ( ! this.count ) return;
		pass.setPipeline( this.pipe ); pass.setBindGroup( 1, this.bg ); pass.draw( 6, this.count );

	}

}
