// Mesh afterimages: copies of view.posed vertex buffers in a small ring, drawn as fresnel shells.
// Views without `posed` use the capsule silhouette ghosts in aura.js instead.
import ghostCode from './ghost.wgsl?raw';
import { fxPipeline } from './kit.js';

const SLOTS = 8, LIFE = 0.25;

export class Ghosts {

	static async create( engine, noise ) {

		const g = new Ghosts();
		g.engine = engine; g.noise = noise;
		const { pipe, bgl } = await fxPipeline( engine, 'energy.ghost', ghostCode, { lin: false, extra: [ 'read', 'read' ] } );
		g.pipe = pipe; g.bgl = bgl;
		const ub = engine.gpu.buffer( 'energy.ghost', SLOTS * 16, 'storage' );
		g.slots = Array.from( { length: SLOTS }, ( _, i ) => ( { on: false, age: 0, pos: null, nrm: null, bg: null, index: i, u: new Float32Array( 4 ), ub } ) );
		g.cursor = 0;
		g.posSize = g.nrmSize = 0;
		return g;

	}

	/** One allocation for every slot, sized for the larger of the two characters. */
	warm( views ) {

		if ( this.posSize ) return;
		const posed = ( views ?? [] ).map( ( v ) => v.posed ).filter( Boolean );
		if ( ! posed.length ) return;
		this.posSize = Math.max( ...posed.map( ( p ) => p.positions.size ) );
		this.nrmSize = Math.max( ...posed.map( ( p ) => p.normals.size ) );
		const { gpu } = this.engine;
		for ( const s of this.slots ) {

			s.pos = gpu.buffer( 'energy.ghost.pos', this.posSize, 'storage' );
			s.nrm = gpu.buffer( 'energy.ghost.nrm', this.nrmSize, 'storage' );
			s.bg = gpu.bindGroup( 'energy.ghost', this.bgl, [ s.ub, this.noise, s.pos, s.nrm ] );

		}

	}

	/** Returns false when the view has no posed buffers (or a mesh bigger than the slots). */
	snapshot( view, alpha = 1 ) {

		const P = view?.posed;
		if ( ! P ) return false;
		this.warm( [ view ] ); // only does anything for a mesh attached after ready()
		if ( P.positions.size > this.posSize || P.normals.size > this.nrmSize ) return false;
		const s = this.slots[ this.cursor ];
		this.cursor = ( this.cursor + 1 ) % SLOTS;
		const { gpu } = this.engine;
		gpu.enc.copyBufferToBuffer( P.positions, 0, s.pos, 0, P.positions.size );
		gpu.enc.copyBufferToBuffer( P.normals, 0, s.nrm, 0, P.normals.size );
		s.indices = P.indices; s.count = P.indexCount; s.on = true; s.age = 0; s.pal = view.index; s.alpha = alpha;
		return true;

	}

	clear() { for ( const s of this.slots ) s.on = false; }

	update( dt ) {

		for ( const s of this.slots ) {

			if ( ! s.on ) continue;
			const t = s.age / LIFE;
			if ( t >= 1 ) { s.on = false; continue; }
			s.u[ 0 ] = s.pal; s.u[ 1 ] = s.alpha * ( 1 - t * t ); s.u[ 2 ] = t; s.u[ 3 ] = s.index * 0.13;
			this.engine.gpu.queue.writeBuffer( s.ub, s.index * 16, s.u );
			s.age += dt;

		}

	}

	draw( pass ) {

		for ( const s of this.slots ) {

			if ( ! s.on ) continue;
			pass.setPipeline( this.pipe ); pass.setBindGroup( 1, s.bg );
			pass.setIndexBuffer( s.indices, 'uint32' );
			pass.drawIndexed( s.count, 1, 0, 0, s.index );

		}

	}

}
