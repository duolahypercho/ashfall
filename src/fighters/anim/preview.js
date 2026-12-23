// Capsule figures driven by the real Animator (?anim), plus G.strip() to judge a whole move in one image.
//
//   G.strip('roundhouse', { f: 0 })                        key moments of an attack, side view from the fight camera
//   G.strip('idle', { f: 1, n: 8, view: 'quarter' })       view: 'side' | 'front' | 'quarter'
//   G.strip('run', { n: 10, vx: 9 })                       gaits move across the floor
//   G.strip('jab', { n: 12, from: 0, to: 0.3 })            explicit time window
import * as THREE from 'three/webgpu';
import { vec3, uniform } from 'three/tsl';
import { gbufferMaterial, MAT } from '../../core/gbuffer.js';
import { baseHeight } from '../../core/terrain.js';
import { makeSkeleton, BUILDS, BONE, POINTS } from '../skeleton.js';
import { Animator } from './index.js';

const v = ( x, y, z ) => new THREE.Vector3( x, y, z );
const UP = v( 0, 1, 0 );

/** Tapered capsule from a (radius ra) to b (radius rb), flattened by sz. */
function tapered( a, b, ra, rb, sz = 1 ) {

	const d = b.clone().sub( a ), len = d.length(), pts = [];
	for ( let i = 0; i <= 5; i ++ ) { const t = - Math.PI / 2 + i / 5 * Math.PI / 2; pts.push( new THREE.Vector2( Math.max( 1e-4, Math.cos( t ) * ra ), Math.sin( t ) * ra ) ); }
	for ( let i = 0; i <= 5; i ++ ) { const t = i / 5 * Math.PI / 2; pts.push( new THREE.Vector2( Math.max( 1e-4, Math.cos( t ) * rb ), len + Math.sin( t ) * rb ) ); }
	const g = new THREE.LatheGeometry( pts, 14 );
	g.applyQuaternion( new THREE.Quaternion().setFromUnitVectors( UP, d.normalize() ) );
	g.translate( a.x, a.y, a.z );
	if ( sz !== 1 ) g.scale( 1, 1, sz );
	return g;

}

const box = ( w, h, d, at, rz = 0 ) => new THREE.BoxGeometry( w, h, d ).rotateZ( rz ).translate( at.x, at.y, at.z );

function buildFigure( engine, sk, index, flashU, group ) {

	const k = sk.scale, en = index === 1;
	const col = en
		? { cloth: [ 0.3, 0.016, 0.014 ], legs: [ 0.022, 0.018, 0.022 ], skin: [ 0.55, 0.3, 0.2 ], hair: [ 0.75, 0.07, 0.02 ], R: [ 0.55, 0.35, 0.05 ], L: [ 0.14, 0.012, 0.012 ], plate: [ 0.7, 0.46, 0.06 ] }
		: { cloth: [ 0.025, 0.06, 0.26 ], legs: [ 0.04, 0.075, 0.24 ], skin: [ 0.7, 0.45, 0.32 ], hair: [ 0.72, 0.76, 0.85 ], R: [ 0.7, 0.72, 0.76 ], L: [ 0.015, 0.03, 0.14 ], plate: [ 0.03, 0.55, 0.68 ] };
	const mats = {};
	for ( const n in col ) mats[ n ] = gbufferMaterial( engine, { albedo: vec3( ...col[ n ] ), matId: n === 'skin' ? MAT.TOON_SKIN : MAT.TOON_CLOTH, roughness: 0.7, emissive: flashU } );
	mats.ink = gbufferMaterial( engine, { albedo: vec3( 0.005, 0.005, 0.008 ), matId: MAT.TOON_CLOTH, roughness: 0.6, emissive: flashU } );

	const meshes = [];
	const add = ( bone, geo, mat ) => {

		const m = new THREE.Mesh( geo, mats[ mat ] );
		m.matrixAutoUpdate = false; m.frustumCulled = false;
		group.add( m ); meshes.push( [ m, BONE[ bone ] ] );

	};
	const R = ( n ) => sk.rest[ BONE[ n ] ];
	const rel = ( a, b ) => R( b ).clone().sub( R( a ) );
	const O = v( 0, 0, 0 ), w = en ? 1.24 : 1;
	const P = ( x, y, z ) => v( x * k, y * k, z * k );

	add( 'hips', tapered( P( - 0.07, - 0.02, 0 ), P( 0.07, - 0.02, 0 ), 0.095 * k * w, 0.095 * k * w, 0.85 ), 'legs' );
	add( 'hips', tapered( P( - 0.085, 0.065, 0 ), P( 0.085, 0.065, 0 ), 0.04 * k * w, 0.04 * k * w, 1.9 ), 'plate' ); // belt
	add( 'spine', tapered( P( 0, - 0.02, 0 ), rel( 'spine', 'chest' ), 0.11 * k * w, 0.12 * k * w, 0.78 ), 'cloth' );
	add( 'chest', tapered( P( 0, 0.02, - 0.005 ), P( 0, 0.17, - 0.005 ), 0.13 * k * w, 0.155 * k * w, 0.72 ), 'cloth' );
	add( 'chest', box( 0.17 * k * w, 0.15 * k, 0.03 * k, P( 0, 0.11, 0.108 * w ) ), 'plate' );
	add( 'neck', tapered( O, rel( 'neck', 'head' ), 0.052 * k * w, 0.048 * k * w ), 'skin' );
	add( 'head', tapered( P( 0, 0.045, 0.012 ), P( 0, 0.135, 0.004 ), 0.078 * k, 0.102 * k ), 'skin' );
	add( 'head', tapered( P( 0, 0.085, 0.095 ), P( 0, 0.07, 0.14 ), 0.022 * k, 0.012 * k ), 'skin' ); // nose
	add( 'head', box( 0.13 * k, 0.026 * k, 0.03 * k, P( 0, 0.112, 0.092 ) ), 'ink' ); // eyes and brow
	if ( en ) {

		add( 'head', tapered( P( 0, 0.16, - 0.02 ), P( 0, 0.02, - 0.17 ), 0.115 * k, 0.05 * k ), 'hair' );
		for ( const s of [ - 1, 1 ] ) add( 'head', tapered( P( s * 0.055, 0.18, 0.06 ), P( s * 0.11, 0.3, 0.08 ), 0.026 * k, 0.006 * k ), 'plate' );

	} else {

		add( 'head', tapered( P( 0, 0.16, 0 ), P( 0, 0.15, - 0.11 ), 0.1 * k, 0.04 * k ), 'hair' );
		for ( const [ x, z ] of [ [ 0, 0.05 ], [ - 0.07, - 0.03 ], [ 0.07, - 0.03 ], [ 0, - 0.09 ] ] ) add( 'head', tapered( P( x * 0.7, 0.18, z * 0.7 ), P( x * 1.6, 0.29, z * 1.6 - 0.02 ), 0.04 * k, 0.005 * k ), 'hair' );
		add( 'neck', tapered( P( 0, - 0.01, 0 ), P( 0, 0.03, 0 ), 0.08 * k, 0.072 * k ), 'plate' ); // scarf

	}
	for ( const s of [ 'L', 'R' ] ) {

		const S = s === 'L' ? 1 : - 1;
		add( 'clavicle' + s, tapered( O, rel( 'clavicle' + s, 'upperArm' + s ), 0.05 * k * w, 0.07 * k * w ), 'cloth' );
		add( 'upperArm' + s, tapered( O, rel( 'upperArm' + s, 'foreArm' + s ), 0.066 * k * w, 0.044 * k * w ), s );
		add( 'foreArm' + s, tapered( O, rel( 'foreArm' + s, 'hand' + s ), 0.048 * k * w, 0.032 * k * w ), 'skin' );
		add( 'foreArm' + s, tapered( rel( 'foreArm' + s, 'hand' + s ).multiplyScalar( 0.45 ), rel( 'foreArm' + s, 'hand' + s ).multiplyScalar( 0.9 ), 0.047 * k * w, 0.041 * k * w ), s ); // bracer
		const dir = rel( 'hand' + s, 'fingersA' + s ).normalize(), palmN = v( dir.y * S, - Math.abs( dir.x ), 0 ).normalize();
		const hand = ( len, width, thick ) => new THREE.BoxGeometry( len, thick, width ).applyMatrix4( new THREE.Matrix4().makeBasis( dir, palmN, v( 0, 0, 0 ).crossVectors( dir, palmN ) ) ).translate( dir.x * len / 2, dir.y * len / 2, 0 );
		add( 'hand' + s, hand( 0.09 * k, 0.085 * k * w, 0.036 * k * w ), 'skin' );
		add( 'fingersA' + s, hand( 0.046 * k, 0.082 * k * w, 0.03 * k * w ), s );
		add( 'fingersB' + s, hand( 0.042 * k, 0.076 * k * w, 0.026 * k * w ), 'skin' );
		add( 'thumb' + s, tapered( O, dir.clone().multiplyScalar( 0.052 * k ).add( v( 0, 0, 0.008 ) ), 0.02 * k, 0.013 * k ), 'skin' );
		add( 'thigh' + s, tapered( O, rel( 'thigh' + s, 'shin' + s ), 0.095 * k * w, 0.058 * k * w ), 'legs' );
		add( 'shin' + s, tapered( O, rel( 'shin' + s, 'foot' + s ), en ? 0.085 * k : 0.06 * k, en ? 0.095 * k : 0.038 * k ), en ? 'legs' : s );
		if ( en ) add( 'shin' + s, tapered( rel( 'shin' + s, 'foot' + s ).multiplyScalar( 0.72 ), rel( 'shin' + s, 'foot' + s ), 0.075 * k, 0.07 * k ), s );
		add( 'foot' + s, box( 0.095 * k * w, 0.062 * k, 0.17 * k, P( 0, - 0.052, 0.04 ) ), 'skin' );
		add( 'foot' + s, tapered( O, P( 0, - 0.04, 0 ), 0.042 * k, 0.045 * k ), s );
		add( 'toe' + s, box( 0.098 * k * w, 0.042 * k, 0.085 * k, P( 0, - 0.006, 0.035 ) ), s );

	}
	return meshes;

}

const CAPS = [ [ 'head', 'face', 0.11 ], [ 'neck', 'chest', 0.08 ], [ 'chest', 'pelvis', 0.17 ], [ 'shoulderL', 'elbowL', 0.06 ], [ 'elbowL', 'handL', 0.05 ], [ 'shoulderR', 'elbowR', 0.06 ], [ 'elbowR', 'handR', 0.05 ], [ 'hipL', 'kneeL', 0.09 ], [ 'kneeL', 'footL', 0.065 ], [ 'hipR', 'kneeR', 0.09 ], [ 'kneeR', 'footR', 0.065 ], [ 'footL', 'toeL', 0.05 ], [ 'footR', 'toeR', 0.05 ] ];
const NAMES = Object.keys( POINTS );

class AnimView {

	constructor( engine, ctx, index ) {

		this.engine = engine; this.index = index; this.id = index ? 'enma' : 'raiken';
		this.skeleton = makeSkeleton( BUILDS[ this.id ] );
		this.animator = new Animator( this.skeleton, { index, style: this.id } );
		this.animator.groundHeight = ( x, z ) => ctx.dirt?.groundHeight?.( x, z ) ?? baseHeight( x, z );
		this.clips = this.animator.clips;
		this.root = new THREE.Object3D(); this.facing = index ? - 1 : 1; this.timeScale = 1;
		this.flashU = uniform( new THREE.Vector3() );
		this.group = new THREE.Group(); engine.scene.add( this.group );
		this.meshes = buildFigure( engine, this.skeleton, index, this.flashU, this.group );
		this.caps = engine.capsules.group( 'fighter' + index, CAPS.length );
		this.points = Object.fromEntries( NAMES.map( ( n ) => [ n, v( 0, 0, 0 ) ] ) );
		this.prev = Object.fromEntries( NAMES.map( ( n ) => [ n, v( 0, 0, 0 ) ] ) );
		this.offsets = NAMES.map( ( n ) => { const [ bone, x, y, z ] = POINTS[ n ]; return [ n, BONE[ bone ], v( x, y, z ).multiplyScalar( this.skeleton.scale ) ]; } );
		this.aura = 0; this.damage = 0;
		this.lookSet = false; this.lookPos = v( 0, 0, 0 );
		this.pin = null; // strip tool: ignore the game and hold this fighter here
		this.fresh = true;

	}

	play( clip, opts ) { if ( ! this.pin ) this.animator.play( clip, opts ); }
	setLocomotion( o ) { if ( ! this.pin ) this.animator.setLocomotion( o ); }
	lookAt( p ) { this.lookSet = true; this.animator.lookAt( p ); }
	setFlash( color, amount ) { if ( ! this.pin ) this.flashU.value.set( color.r, color.g, color.b ).multiplyScalar( amount * 4 ); }
	setAura( level ) { this.aura = level; }
	setDamage( d ) { this.damage = d; }
	setExpression( e ) { this.animator.setExpression( e ); }
	getPoint( name, out = v( 0, 0, 0 ) ) { return out.copy( this.points[ name ] ?? this.root.position ); }
	getPrevPoint( name, out = v( 0, 0, 0 ) ) { return out.copy( this.prev[ name ] ?? this.root.position ); }

	update( dt, other ) {

		const a = this.animator;
		if ( this.pin ) { a.root.copy( this.pin ); this.root.position.copy( this.pin ); a.facing = this.facing = this.pinFacing; a.timeScale = 1; } else {

			a.root.copy( this.root.position ); a.facing = this.facing; a.timeScale = this.timeScale;
			if ( ! this.lookSet && other ) a.lookAt( other.points.head.lengthSq() ? this.lookPos.copy( other.points.head ) : null );
			// the stub game never calls setLocomotion: read it off the root
			if ( ! a.loco.set || a.auto ) {

				const vx = dt > 0 ? ( this.root.position.x - ( this.lastX ?? this.root.position.x ) ) / dt * this.facing : a.loco.vx;
				a.setLocomotion( { vx: Math.abs( vx ) > 40 ? 0 : vx, grounded: this.root.position.y < 0.02 } );
				a.auto = true;

			}

		}
		this.lastX = this.root.position.x;
		const t0 = performance.now();
		a.update( dt );
		this.cpu = performance.now() - t0;
		for ( const [ m, b ] of this.meshes ) { m.matrix.copy( a.world[ b ] ); m.matrixWorldNeedsUpdate = true; }
		const swap = this.prev; this.prev = this.points; this.points = swap;
		for ( const [ n, b, off ] of this.offsets ) this.points[ n ].copy( off ).applyMatrix4( a.world[ b ] );
		if ( this.fresh ) { for ( const n of NAMES ) this.prev[ n ].copy( this.points[ n ] ); this.fresh = false; }
		for ( let i = 0; i < CAPS.length; i ++ ) this.caps.set( i, this.points[ CAPS[ i ][ 0 ] ], this.points[ CAPS[ i ][ 1 ] ], CAPS[ i ][ 2 ] * this.skeleton.scale, { owner: this.index, color: this.index ? [ 0.5, 0.1, 0.08 ] : [ 0.15, 0.2, 0.45 ] } );
		this.flashU.value.multiplyScalar( Math.exp( - dt * 14 ) );
		const A = this.engine.fighterAura[ this.index ]; A.pos.copy( this.points.pelvis ); A.level = this.aura;

	}

}

export async function createFighters( engine, ctx ) {

	const views = [ new AnimView( engine, ctx, 0 ), new AnimView( engine, ctx, 1 ) ];
	views[ 0 ].root.position.set( - 1.4, 0, 0 ); views[ 1 ].root.position.set( 1.4, 0, 0 );

	engine.events.on( 'hit', ( e ) => views[ e.victim ]?.animator.impulse( e.dir, e.power ) );

	let shot = null; // camera override while a strip is being taken
	let lastUpdate = null;
	const frame = engine.frame.bind( engine );
	engine.frame = ( dt, update ) => { lastUpdate = update; frame( dt, update ); };

	const api = {
		views,
		update( dt ) {

			views[ 0 ].update( dt, views[ 1 ] ); views[ 1 ].update( dt, views[ 0 ] );
			if ( window.G && ! window.G.strip ) window.G.strip = strip; // G is created after the modules
			if ( shot ) { const cam = engine.camera; cam.position.copy( shot.pos ); cam.lookAt( shot.at ); cam.fov = shot.fov; }

		}
	};

	async function strip( clip, o = {} ) {

		const { f = 0, n, view = 'side', from, to, startup, active, recovery, cols, name = 'anim-' + clip, width = 2000, facing = 1, dist = 5.6, wide = 0.52, prev = 'idle', x = 0, lift = 0 } = o;
		const G = window.G, me = views[ f ], other = views[ 1 - f ], a = me.animator;
		const info = a.clips[ clip ];
		if ( ! info ) throw new Error( 'no clip ' + clip );
		const def = a._clips[ clip ];
		const gaitVx = def.loco ? ( o.vx ?? def.loco.speed * ( clip === 'walkB' ? - 1 : 1 ) ) : 0;
		const air = o.air ?? ( def.plant === false && ! [ 'knockdown', 'groundbounce', 'launch' ].includes( clip ) ? 0.7 : clip === 'launch' ? 0.8 : 0 );
		me.facing = facing; me.pinFacing = facing;
		me.pin = v( x, air + lift, 0 ); other.pin = v( 40, 0, 0 ); other.pinFacing = other.facing;
		a.lookAt( v( x + 3 * facing, 1.55, 0 ) );
		a.setLocomotion( { vx: gaitVx, grounded: air === 0 } );
		a.solver.reset();
		a.play( prev, { restart: true, fade: 0 } );
		const step = async ( dt ) => { if ( gaitVx ) me.pin.x += gaitVx * facing * dt; await G.step( 1, dt ); };
		for ( let i = 0; i < 40; i ++ ) await step( 1 / 60 );

		const S = startup ?? info.strike, A = active ?? ( def.phases ? def.phases.a : 0 ), R = recovery ?? info.recover;
		a.play( clip, { restart: true, startup, active, recovery } );
		if ( gaitVx ) for ( let i = 0; i < 45; i ++ ) await step( 1 / 60 );
		let times;
		if ( from !== undefined || n ) {

			const t0 = from ?? 0, t1 = to ?? ( def.phases ? S + A + R : def.loco ? def.loco.cycle / Math.abs( gaitVx ) : def.dur );
			const count = n ?? 8, last = def.loco || ( def.cyc && to === undefined ) ? count : count - 1;
			times = Array.from( { length: count }, ( _, i ) => t0 + ( t1 - t0 ) * i / last );

		} else if ( def.phases ) times = [ S * 0.42, S - 0.05, S - 0.02, S, S + 0.034, S + 0.095, S + A, S + A + R * 0.48, S + A + R * 0.8, S + A + R ].sort( ( x, y ) => x - y );
		else times = Array.from( { length: 8 }, ( _, i ) => ( def.loco ? def.loco.cycle / Math.abs( gaitVx ) * i / 8 : def.dur * ( def.cyc ? i / 8 : i / 7 ) ) );

		const nc = cols ?? Math.min( 5, times.length ), c = engine.gpu.canvas, cw = Math.floor( width / nc ), sw = c.width * wide, sh = c.height, ch = Math.round( cw * sh / sw );
		const out = document.createElement( 'canvas' ); out.width = cw * nc; out.height = ch * Math.ceil( times.length / nc );
		const g2 = out.getContext( '2d' ); g2.imageSmoothingQuality = 'high'; g2.font = '15px monospace';
		let t = 0;
		for ( let i = 0; i < times.length; i ++ ) {

			while ( t < times[ i ] - 1e-6 ) { const dt = Math.min( 1 / 60, times[ i ] - t ); await step( dt ); t += dt; }
			const cx = me.pin.x + 0.2 * facing;
			const at = v( cx, 1.02 + me.pin.y * 0.7, 0 );
			const dir = view === 'front' ? v( facing, 0.05, 0.02 ) : view === 'quarter' ? v( facing * 0.75, 0.22, 0.66 ) : view === 'top' ? v( 0, 1, 0.02 ) : v( 0, 0.06, 1 );
			shot = { pos: at.clone().addScaledVector( dir.normalize(), dist ), at, fov: 30 };
			engine.frame( 1e-7, lastUpdate ); // draw with the new camera, same pose
			const cell = [ ( i % nc ) * cw, Math.floor( i / nc ) * ch ];
			g2.drawImage( c, c.width * ( 0.5 - wide / 2 ), 0, sw, sh, cell[ 0 ], cell[ 1 ], cw - 2, ch - 2 );
			g2.fillStyle = '#fff';
			const tag = def.phases ? ( Math.abs( times[ i ] - S ) < 1e-6 ? ' HIT' : times[ i ] < S ? ' su' : times[ i ] <= S + A ? ' act' : ' rec' ) : '';
			g2.fillText( `${ clip } ${ ( times[ i ] * 1000 ).toFixed( 0 ) }ms${ tag }`, cell[ 0 ] + 8, cell[ 1 ] + 18 );
			await engine.gpu.queue.onSubmittedWorkDone();

		}
		shot = null; me.pin = null; other.pin = null;
		me.root.position.set( f ? 1.4 : - 1.4, 0, 0 ); me.facing = f ? - 1 : 1;
		const blob = await new Promise( ( r ) => out.toBlob( r, 'image/png' ) );
		return ( await ( await fetch( '/__snap?name=' + encodeURIComponent( name ), { method: 'POST', body: blob } ) ).json() ).file;

	}

	api.strip = strip;
	return api;

}
