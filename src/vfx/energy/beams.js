// The hero effects: beams (charge, fire, end), eruption pillars and the super backdrop.
import * as THREE from 'three/webgpu';
import beamCode from './beam.wgsl?raw';
import screenCode from './screen.wgsl?raw';
import { fxPipeline, SPRITE, hash } from './kit.js';
import { FACE, PAL_RGB, PAL_HOT } from './fx.js';

const FLOATS = 16, MAX = 4;

export class Beams {

	static async create( kit ) {

		const b = new Beams();
		const { engine, noise } = kit;
		b.kit = kit;
		const beam = await fxPipeline( engine, 'energy.beam', beamCode );
		const screen = await fxPipeline( engine, 'energy.backdrop', screenCode, { depth: false } );
		b.pipe = beam.pipe; b.screenPipe = screen.pipe;
		b.data = new Float32Array( MAX * FLOATS );
		b.buffer = engine.gpu.buffer( 'energy.beam', b.data.byteLength, 'storage' );
		b.screenData = new Float32Array( 8 );
		b.screenBuffer = engine.gpu.buffer( 'energy.backdrop', 32, 'storage' );
		engine.onResize( () => {

			b.bg = engine.gpu.bindGroup( 'energy.beam', beam.bgl, [ b.buffer, noise, engine.tex.linDepth ] );
			b.screenBg = engine.gpu.bindGroup( 'energy.backdrop', screen.bgl, [ b.screenBuffer, noise, engine.tex.linDepth ] );

		} );
		b.beams = [];
		b.pillars = [];
		b.count = 0;
		b.super = { on: false, f: 0, age: 0, fade: 0 };
		b.screenOn = false;
		b.p = new THREE.Vector3(); b.q = new THREE.Vector3(); b.U = new THREE.Vector3(); b.V = new THREE.Vector3(); b.W = new THREE.Vector3();
		b.time = 0;
		return b;

	}

	clear() {

		for ( const r of this.beams ) this._drop( r );
		this.beams.length = 0; this.pillars.length = 0; this.count = 0;
		this.super.on = false; this.super.fade = 0; this.screenOn = false;

	}

	_drop( r ) { r.light?.remove(); r.hitLight?.remove(); r.line?.remove(); r.light = r.hitLight = r.line = null; }

	charge( b ) {

		if ( this.beams.some( ( r ) => r.b === b ) ) return;
		if ( this.beams.length >= 2 ) this._drop( this.beams.shift() );
		this.beams.push( { b, charge: 0, fire: 0, end: - 1, hit: false, seed: Math.random(), tick: 0, light: null, hitLight: null, line: null, len: 0, origin: new THREE.Vector3().copy( b.origin ), dir: new THREE.Vector3().copy( b.dir ) } );

	}

	hitAt( b, victim ) { const r = this.beams.find( ( x ) => x.b === b ); if ( r ) { r.hit = true; r.victim = victim; } }

	superStart( f ) { this.super.on = true; this.super.f = f; this.super.age = 0; }
	superEnd() { this.super.on = false; }

	/** RAIKEN: lightning pillar. ENMA: fire column with a ring of flame petals. */
	erupt( pos, pal ) {

		const { shapes, decals, lights, bolts } = this.kit;
		if ( this.pillars.length >= 2 ) this.pillars.shift().light?.remove();
		const base = new THREE.Vector3( pos.x, 0, pos.z );
		this.pillars.push( { pos: base, pal, age: 0, life: 1.1, seed: Math.random(), tick: 0 } );
		const mid = this.p.set( base.x, 1.2, base.z );
		shapes.core( mid, 3.4, 0.1, pal, { intensity: 1.5, pull: 1.5 } );
		shapes.star( mid, 2.3, 0.18, pal, { spikes: 19, pull: 0.2 } );
		decals.add( 0, base, 7.5, 0.6, pal, { r0: 0.5 } );
		decals.add( 0, base, 4.5, 0.45, pal, { r0: 0.3, delay: 0.12 } );
		decals.add( 1, base, 3.6, 4.5, pal, { intensity: 1.2, hot: 2.0 } );
		shapes.heat( mid, 5, 0.5, 0.045 );
		// flame petals / torn energy lying around the foot of the column
		const s = shapes.add( SPRITE.PETALS, this.p.set( base.x, 0.12, base.z ), 0.8, pal );
		s.face = FACE.FLAT; s.sx0 = s.sy0 = 1.4; s.sx1 = s.sy1 = pal === 1 ? 3.6 : 2.8; s.p0 = pal === 1 ? 11 : 16; s.p1 = pal === 1 ? 2.2 : 0; s.p2 = 0.25; s.spin = pal === 1 ? 1.2 : 0;
		lights.flash( this.p.set( base.x, 2, base.z ), PAL_HOT[ pal ], 190, 18, 1.1, { pos2: new THREE.Vector3( base.x, 6, base.z ), size: 0.8, flicker: 0.3 } );
		for ( let i = 0; i < 14; i ++ ) {

			const a = i / 18 * Math.PI * 2 + Math.random() * 0.3, r = 0.7 + Math.random() * 0.9;
			this.p.set( base.x + Math.cos( a ) * r, 0.2 + Math.random() * 0.5, base.z + Math.sin( a ) * r * 0.7 );
			this.q.set( Math.cos( a ) * 2.5, 5 + Math.random() * 9, Math.sin( a ) * 1.5 );
			if ( pal === 1 ) {

				const t = shapes.add( SPRITE.TONGUE, this.p, 0.35 + Math.random() * 0.4, 1 );
				t.face = FACE.AXIS; t.vel.copy( this.q ).multiplyScalar( 0.75 ); t.dir.copy( t.vel ); t.drag = 2; t.sx0 = 0.22; t.sx1 = 0.25 + Math.random() * 0.45; t.sy0 = 0.18; t.sy1 = 0.07;

			} else shapes.needle( this.p, this.q, 0.8 + Math.random(), 0.05, 0.3 + Math.random() * 0.3, 0, { drag: 4 } );

		}

		if ( pal === 0 ) for ( let i = 0; i < 6; i ++ ) {

			const x = base.x + ( Math.random() - 0.5 ) * 1.2, z = base.z + ( Math.random() - 0.5 ) * 0.8;
			bolts.add( this.p.set( x, 8 + Math.random() * 2, z ), this.q.set( base.x + ( Math.random() - 0.5 ) * 3, 0.05, base.z + ( Math.random() - 0.5 ) * 2 ), { pal: 0, width: 0.16, life: 0.3 + Math.random() * 0.4, jitter: 0.12, branches: 3 } );

		}

	}

	_push( o, len, dir, radius, pal, style, age, endAge, flash, seed, total, tip = 1.35 ) {

		if ( this.count >= MAX ) return;
		const d = this.data, i = this.count ++ * FLOATS;
		d[ i ] = o.x; d[ i + 1 ] = o.y; d[ i + 2 ] = o.z; d[ i + 3 ] = len;
		d[ i + 4 ] = dir.x; d[ i + 5 ] = dir.y; d[ i + 6 ] = dir.z; d[ i + 7 ] = radius;
		d[ i + 8 ] = pal; d[ i + 9 ] = style; d[ i + 10 ] = age; d[ i + 11 ] = endAge;
		d[ i + 12 ] = flash; d[ i + 13 ] = seed; d[ i + 14 ] = total; d[ i + 15 ] = tip;

	}

	update( dt ) {

		this.time += dt;
		this.count = 0;
		let dark = 0;
		const game = this.kit.ctx.game;
		for ( let i = this.beams.length - 1; i >= 0; i -- ) {

			const r = this.beams[ i ], b = r.b;
			if ( b.phase === 'end' && r.end < 0 ) r.end = 0;
			if ( r.end < 0 && game?.beams && ! game.beams.includes( b ) ) r.end = 0;
			if ( r.end >= 0.45 || ( r.end >= 0 && r.fire === 0 ) ) { this._drop( r ); this.beams.splice( i, 1 ); continue; }
			if ( r.end < 0 ) { r.origin.copy( b.origin ); r.dir.copy( b.dir ).normalize(); if ( b.phase === 'fire' ) r.len = b.length; }
			if ( b.phase === 'charge' && r.end < 0 ) { this._charge( r, dt ); dark = Math.max( dark, Math.min( 0.5, r.charge * 1.2 ) ); r.charge += dt; } else {

				this._fire( r, dt );
				dark = Math.max( dark, r.end < 0 ? 0.34 : 0.34 * ( 1 - r.end / 0.45 ) );
				r.fire += dt;
				if ( r.end >= 0 ) r.end += dt;

			}

		}

		for ( let i = this.pillars.length - 1; i >= 0; i -- ) {

			const p = this.pillars[ i ];
			if ( p.age >= p.life ) { this.pillars.splice( i, 1 ); continue; }
			const radius = p.pal === 1 ? 0.56 : 0.66;
			const len = Math.min( 10, 0.8 + p.age * 90 );
			this.p.set( p.pos.x, - 0.1, p.pos.z );
			const end = p.age > p.life - 0.45 ? p.age - ( p.life - 0.45 ) : - 1;
			const flash = Math.max( 0, 1 - p.age / 0.09 );
			this._push( this.p, len, this.q.set( 0, 1, 0 ), radius, p.pal, 1, p.age, end, flash, p.seed, 10 );
			this.kit.glow.add( this.U.set( p.pos.x, 0.45, p.pos.z ), this.V.set( p.pos.x, Math.max( 0.5, len * 0.6 ), p.pos.z ), radius * 0.8, PAL_RGB[ p.pal ], end < 0 ? 9 : 9 * Math.max( 0, 1 - end / 0.45 ) );
			// crackling arcs / embers of flame around the column while it stands
			p.tick -= dt;
			if ( p.tick <= 0 && end < 0 ) {

				p.tick = 0.05;
				const y = Math.random() * 3.5, a = Math.random() < 0.5 ? - 1 : 1;
				this.p.set( p.pos.x + a * 0.5, y, p.pos.z + 0.3 ); this.q.set( p.pos.x + a * ( 1.2 + Math.random() ), y + ( Math.random() - 0.3 ) * 1.5, p.pos.z + 0.4 );
				if ( p.pal === 0 ) this.kit.bolts.add( this.p, this.q, { pal: 0, width: 0.07, life: 0.12 } );
				else {

					const t = this.kit.shapes.add( SPRITE.TONGUE, this.p, 0.3, 1 );
					t.face = FACE.AXIS; t.vel.set( a * 1.5, 7, 0 ); t.dir.copy( t.vel ); t.sx0 = 0.35; t.sx1 = 0.8; t.sy0 = 0.34; t.sy1 = 0.18;

				}

			}

			p.age += dt;

		}

		const S = this.super;
		S.fade = Math.max( 0, Math.min( 1, S.fade + ( S.on ? dt * 9 : - dt * 4 ) ) );
		this.screenOn = S.fade > 0.01 || dark > 0.01;
		if ( this.screenOn ) this._backdrop( dark );
		if ( S.on || S.fade > 0 ) S.age += dt;
		if ( this.count ) this.kit.engine.gpu.queue.writeBuffer( this.buffer, 0, this.data.buffer, 0, this.count * FLOATS * 4 );

	}

	_backdrop( dark ) {

		const S = this.super, { engine, view, ctx } = this.kit;
		const f = S.fade > 0 ? S.f : this.beams[ 0 ]?.b.f ?? 0;
		const A = engine.fighterAura;
		this.p.copy( A[ f ].pos ); this.p.y += 0.35;
		this.p.project( engine.camera );
		const d = this.screenData;
		d[ 0 ] = this.p.x * 0.5 + 0.5; d[ 1 ] = 0.5 - this.p.y * 0.5;
		const firing = this.beams.some( ( r ) => r.fire > 0 );
		S.calm = Math.max( 0, Math.min( 1, ( S.calm ?? 0 ) + ( firing ? 0.12 : - 0.05 ) ) );
		d[ 2 ] = S.fade * ( 1 - 0.68 * S.calm ); d[ 3 ] = Math.max( dark, S.fade * 0.55 );
		d[ 4 ] = f;
		d[ 5 ] = Math.max( view.depthOf( A[ 0 ].pos ), view.depthOf( A[ 1 ].pos ) );
		d[ 6 ] = S.age;
		// the sigil burns in at the start of the super and dissolves before the action
		d[ 7 ] = S.fade * Math.max( 0, Math.min( 1, ( 1.5 - S.age ) * 2.5 ) ) * ( 1 - S.calm );
		engine.gpu.write( this.screenBuffer, d );

	}

	_charge( r, dt ) {

		const { sprites, view, lights, bolts, shapes, distort } = this.kit;
		const b = r.b, pal = b.f, o = r.origin, t = Math.min( 1, r.charge / 0.9 ), big = b.radius / 0.4;
		const pulse = 1 + 0.16 * Math.sin( this.time * 34 ) * t;
		// streaks rushing into the hands
		const cs = ( 1.8 + 0.6 * t ) * big;
		this.U.copy( view.right ).multiplyScalar( cs ); this.V.copy( view.up ).multiplyScalar( cs );
		sprites.push( SPRITE.CONVERGE, o, this.U, this.V, t, r.seed, pal, 1, 0.5 + 0.5 * t, 0, 1, 0.6 );
		const R = ( 0.14 + 0.30 * t * t ) * pulse * big * 2;
		this.U.copy( view.right ).multiplyScalar( R ); this.V.copy( view.up ).multiplyScalar( R );
		sprites.push( SPRITE.ORB, o, this.U, this.V, t, r.seed, pal, 1, 0, 0, 1, 0.45 );
		r.light ??= lights.hold( o, PAL_HOT[ pal ], 1, 9 );
		this.kit.glow.add( o, o, 0.08 + 0.2 * t, PAL_RGB[ pal ], 6 * t );
		r.light.pos.copy( o ); r.light.intensity = ( 4 + 30 * t * t ) * pulse;
		r.tick -= dt;
		if ( r.tick <= 0 ) {

			r.tick = 0.09 - 0.05 * t;
			const a = Math.random() * Math.PI * 2, l = 0.4 + Math.random() * 0.9 * t;
			this.q.copy( o ).addScaledVector( view.right, Math.cos( a ) * l ).addScaledVector( view.up, Math.sin( a ) * l );
			if ( this.q.y < 0.3 || Math.random() < 0.25 ) this.q.y = 0.04;
			if ( pal === 0 ) bolts.add( o, this.q, { pal, width: 0.028 + 0.03 * t, life: 0.09, branches: 1 } );
			else {

				this.p.subVectors( o, this.q ).multiplyScalar( 4 );
				const s = shapes.add( SPRITE.TONGUE, this.q, 0.22, pal );
				s.face = FACE.AXIS; s.vel.copy( this.p ); s.dir.copy( this.p ).negate(); s.sx0 = 0.3; s.sx1 = 0.18; s.sy0 = 0.13; s.sy1 = 0.06;

			}

		}

		distort.push( 2, o, this.U.copy( view.right ).multiplyScalar( 1.1 ), this.V.copy( view.up ).multiplyScalar( 1.1 ), 0, r.seed, 0, 0.012 * t );

	}

	_fire( r, dt ) {

		const { sprites, view, lights, bolts, shapes, decals, distort, ctx } = this.kit;
		const b = r.b, pal = b.f, o = r.origin, dir = r.dir, R = b.radius, len = Math.max( 0.3, r.len );
		const ending = r.end >= 0, flash = ending ? 0 : Math.max( 0, 1 - r.fire / 0.07 );
		const S = Math.min( R, 0.48 ); // size of the muzzle and splash dressing

		if ( r.fire === 0 ) {

			shapes.core( o, R * 6, 0.05, pal, { intensity: 1.5, pull: 1.2, squash: 0.6 } );
			shapes.star( o, R * 4.6, 0.13, pal, { spikes: 15, ang: 0.3, pull: 0.3 } );
			shapes.ring( o, R * 8, 0.18, pal, { thick: 0.035, pull: 0.8 } );
			shapes.heat( o, R * 10, 0.3, 0.05 );
			decals.add( 0, o, 5.5, 0.45, pal, { r0: 0.4, intensity: 0.6 } );
			decals.add( 1, this.p.copy( o ).setY( 0 ), 2.2, 3, pal, { hot: 1.6 } );
			lights.flash( o, PAL_HOT[ pal ], 500, 16, 0.18 );
			r.light?.remove(); r.light = null;

		}

		this._push( o, len, dir, R, pal, 0, r.fire, r.end, flash, r.seed, len, b.clash ? 1.35 : 3.8 );

		// muzzle: cone of flame/energy petals wrapping the neck, seen three quarters
		if ( ! ending ) {

			const j = 0.85 + 0.3 * hash( Math.floor( this.time * 30 ), 3 );
			this.p.copy( o ).addScaledVector( dir, 0.08 );
			this.U.copy( dir ).multiplyScalar( S * 0.9 * j ); this.V.crossVectors( this.W.subVectors( view.pos, o ), dir ).normalize().multiplyScalar( S * 2.7 * j );
			sprites.push( SPRITE.PETALS, this.p, this.U, this.V, 0.08, ( Math.floor( this.time * 15 ) % 7 ) / 7, pal, 1, pal === 1 ? 7 : 11, pal === 1 ? 1.4 : 0, 1, 0.55, 0.3 );
			this.U.copy( view.right ).multiplyScalar( S * 1.25 * j ); this.V.copy( view.up ).multiplyScalar( S * 1.25 * j );
			sprites.push( SPRITE.ORB, o, this.U, this.V, 0, r.seed, pal, 1.2, 0, 0, 1, 0.65 );

		}

		// splash dome where it slams into the victim
		if ( r.hit && ! ending ) {

			const v = ctx.fighters?.views?.[ r.victim ];
			if ( v ) v.getPoint( 'chest', this.p ); else this.p.copy( o ).addScaledVector( dir, 4 );
			const along = Math.min( len, Math.max( 0.5, this.q.subVectors( this.p, o ).dot( dir ) ) );
			this.p.copy( o ).addScaledVector( dir, along - 0.15 );
			this.V.crossVectors( this.W.subVectors( view.pos, this.p ), dir ).normalize();
			const j = 0.88 + 0.24 * hash( Math.floor( this.time * 30 ), 9 );
			for ( let k = 0; k < 2; k ++ ) {

				this.U.copy( dir ).multiplyScalar( S * ( 2.3 - k * 0.6 ) * j );
				this.q.copy( this.V ).multiplyScalar( S * ( 5.4 - k * 1.8 ) * j );
				sprites.push( SPRITE.PETALS, this.p, this.U, this.q, 0.12 + k * 0.05, ( ( Math.floor( this.time * 30 ) + k * 3 ) % 11 ) / 11, pal, 1, 9 - k * 3, pal === 1 ? 1.6 : 0.3, 1, 0.7 + k * 0.1, 0.3 - k * 0.14 );

			}

			this.U.copy( view.right ).multiplyScalar( S * 2.3 * j ); this.q.copy( view.up ).multiplyScalar( S * 2.3 * j );
			sprites.push( SPRITE.STAR, this.p, this.U, this.q, 0.04, ( Math.floor( this.time * 15 ) % 13 ) / 13, pal, 1, 11, 0, 1, 1.0 );
			r.hitLight ??= lights.hold( this.p, PAL_HOT[ pal ], 28, 9, { flicker: 0.4 } );
			r.hitLight.pos.copy( this.p ); r.hitLight.pos.z -= 0.4;
			r.hitAlong = along;

		}

		if ( ending ) { r.hitLight?.remove(); r.hitLight = null; }

		// the beam itself lights the arena
		if ( ! r.line ) r.line = lights.hold( o, PAL_RGB[ pal ], 180, 9, { pos2: o, size: R, flicker: 0.3 } );
		r.line.pos.copy( o ).addScaledVector( dir, 0.4 ); r.line.pos.z -= 0.35;
		r.line.pos2.copy( o ).addScaledVector( dir, Math.min( len, 10 ) ); r.line.pos2.z -= 0.35;
		r.line.intensity = ( ending ? 30 * Math.max( 0, 1 - r.end / 0.35 ) : 32 ) * ( b.kind === 'ultimate' ? 1.6 : 1 ) * ( 1 + flash );

		// the core as an emitting volume, so the probes flood the ground with it; it thins and dims as the beam collapses
		const fade = ending ? Math.max( 0, 1 - r.end / 0.35 ) : 1;
		this.p.copy( o ).addScaledVector( dir, Math.min( len, 12 ) );
		this.kit.glow.add( o, this.p, R * 0.8 * ( 0.3 + 0.7 * fade ), PAL_RGB[ pal ], ( b.kind === 'ultimate' ? 11 : 8 ) * fade * ( 1 + flash ) );

		// heat along the whole length
		this.p.copy( o ).addScaledVector( dir, len * 0.5 );
		this.U.copy( dir ).multiplyScalar( len * 0.5 + R );
		this.V.crossVectors( this.W.subVectors( view.pos, this.p ), dir ).normalize().multiplyScalar( R * 4.5 );
		distort.push( 1, this.p, this.U, this.V, 0, r.seed, 0, ending ? 0.008 * Math.max( 0, 1 - r.end / 0.45 ) : 0.016, len );

		// arcs, sparks of speed and ground scorching
		r.tick -= dt;
		if ( r.tick <= 0 && ! ending ) {

			r.tick = 0.035;
			for ( let k = 0; k < 2; k ++ ) {

				const s = Math.random() * len, side = Math.random() < 0.5 ? - 1 : 1;
				this.p.copy( o ).addScaledVector( dir, s ).addScaledVector( view.up, side * R * 0.7 );
				this.q.copy( o ).addScaledVector( dir, s + 0.3 + Math.random() * 1.8 ).addScaledVector( view.up, side * R * ( 1.8 + Math.random() * 2.2 ) );
				if ( this.q.y < 0.05 ) this.q.y = 0.03;
				if ( pal === 0 ) bolts.add( this.p, this.q, { pal, width: 0.05, life: 0.09, branches: 1 } );
				else if ( k === 0 ) {

					const t = shapes.add( SPRITE.TONGUE, this.p, 0.22, pal );
					t.face = FACE.AXIS; t.vel.copy( dir ).multiplyScalar( 9 ).addScaledVector( view.up, side * 3 ); t.dir.copy( t.vel ); t.sx0 = 0.35; t.sx1 = 0.75; t.sy0 = R * 0.55; t.sy1 = R * 0.3;

				}

				this.p.copy( o ).addScaledVector( dir, Math.random() * 1.5 ).addScaledVector( view.up, ( Math.random() - 0.5 ) * R * 5 );
				shapes.needle( this.p, this.q.copy( dir ).multiplyScalar( 34 ), 0.7 + Math.random(), 0.022, 0.16, pal, { drag: 1 } );

			}

			if ( r.hit && r.hitAlong !== undefined ) {

				this.p.copy( o ).addScaledVector( dir, r.hitAlong - 0.2 );
				for ( let k = 0; k < 2; k ++ ) {

					const a = ( Math.random() - 0.5 ) * 2.6;
					this.q.copy( dir ).multiplyScalar( - Math.cos( a ) * 9 ).addScaledVector( view.up, Math.sin( a ) * 11 );
					shapes.needle( this.p, this.q, 0.5 + Math.random() * 0.9, 0.05, 0.2, pal, { drag: 6 } );

				}

			}

		}

	}

	drawBackdrop( pass ) {

		if ( ! this.screenOn ) return;
		pass.setPipeline( this.screenPipe ); pass.setBindGroup( 1, this.screenBg ); pass.draw( 3 );

	}

	draw( pass ) {

		if ( ! this.count ) return;
		pass.setPipeline( this.pipe ); pass.setBindGroup( 1, this.bg ); pass.draw( 24 * 6, this.count );

	}

}
