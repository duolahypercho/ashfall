// The two playable characters: animator -> rig (skinning palette, swinging cloth and hair) -> GPU mesh, behind the FighterView interface.
import * as THREE from 'three/webgpu';
import { makeSkeleton, BUILDS, BONE, POINTS } from './skeleton.js';
import { Rig } from './model/rig.js';
import { CharacterMesh } from './model/mesh.js';
import { paintFaces, paintEmblem, faceCell } from './model/faces.js';
import { ENERGY } from '../core/palette.js';

const CAPS = [ [ 'head', 'headTop', 0.105 ], [ 'neck', 'chest', 0.075 ], [ 'chest', 'pelvis', 0.150 ], [ 'shoulderL', 'elbowL', 0.055 ], [ 'elbowL', 'handL', 0.047 ], [ 'shoulderR', 'elbowR', 0.055 ], [ 'elbowR', 'handR', 0.047 ], [ 'hipL', 'kneeL', 0.090 ], [ 'kneeL', 'footL', 0.068 ], [ 'hipR', 'kneeR', 0.090 ], [ 'kneeR', 'footR', 0.068 ], [ 'footL', 'toeL', 0.050 ], [ 'footR', 'toeR', 0.050 ] ];
const CLOTHES = [ { 7: 0.112, 8: 0.097, 9: 0.112, 10: 0.097 }, { 7: 0.140, 8: 0.150, 9: 0.140, 10: 0.150 } ];   // trouser legs, as the coat panels feel them
const COLORS = [ [ 0.10, 0.12, 0.26 ], [ 0.20, 0.05, 0.05 ] ];

/** Rest pose stand-in, used by the ?model viewer. */
class RestPose {

	constructor( sk ) { this.sk = sk; this.root = new THREE.Vector3(); this.facing = 1; this.timeScale = 1; this.expression = 'neutral'; this.clips = {}; this.yaw = Math.PI / 2; this.world = sk.rest.map( () => new THREE.Matrix4() ); this.groundHeight = () => 0; }
	play() {} setLocomotion() {} lookAt() {}
	update() {

		const R = new THREE.Matrix4().makeRotationY( this.yaw ), T = new THREE.Matrix4().makeTranslation( this.root.x, this.root.y, this.root.z ), S = new THREE.Matrix4().makeScale( this.facing, 1, 1 );
		this.world.forEach( ( m, i ) => m.makeTranslation( this.sk.rest[ i ] ).premultiply( R ).premultiply( S ).premultiply( T ) );

	}

}

class FighterView {

	constructor( engine, index, skeleton, animator, mesh ) {

		this.engine = engine; this.index = index; this.id = index ? 'enma' : 'raiken';
		this.sk = skeleton; this.anim = animator; this.mesh = mesh; this.rig = new Rig( skeleton, mesh.meta );
		this.root = new THREE.Object3D(); this.facing = index ? - 1 : 1; this.timeScale = 1;
		this.points = {}; this.prevPoints = {};
		for ( const n of [ ...Object.keys( POINTS ), 'headTop' ] ) { this.points[ n ] = new THREE.Vector3(); this.prevPoints[ n ] = new THREE.Vector3(); }
		this.caps = engine.capsules.group( 'fighter' + index, CAPS.length );
		this.colliders = CAPS.slice( 0, 11 ).map( ( [ a, b, r ], i ) => ( { a: this.points[ a ], b: this.points[ b ], r: CLOTHES[ index ][ i ] ?? r } ) );
		this.aura = 0; this.auraShown = 0; this.flash = 0; this.flashColor = new THREE.Color( 1, 1, 1 ); this.expression = null;
		const c = ENERGY[ index ].main; mesh.u.auraColor.value.set( c[ 0 ], c[ 1 ], c[ 2 ] );
		this.posed = mesh.posed; this.clips = animator.clips;

	}

	play( clip, o ) { this.anim.play( clip, o ); }
	setLocomotion( o ) { this.anim.setLocomotion( o ); }
	lookAt( p ) { this.anim.lookAt( p ); }
	setFlash( color, amount ) { this.flashColor.copy( color ); this.flash = amount; }
	setAura( level ) { this.aura = level; }
	setDamage( v ) { this.mesh.u.damage.value = v; }
	setExpression( n ) { this.expression = n; }
	setVisible( on ) { this.mesh.visible = on; this.mesh.caster.visible = on; }
	getPoint( name, out = new THREE.Vector3() ) { return out.copy( this.points[ name ] ?? this.root.position ); }
	getPrevPoint( name, out = new THREE.Vector3() ) { return out.copy( this.prevPoints[ name ] ?? this.root.position ); }

	update( dt, ground ) {

		const { anim, engine, index, points, prevPoints } = this, r = this.root.position;
		anim.root.copy( r ); anim.facing = this.facing; anim.timeScale = this.timeScale; anim.groundHeight = ground;
		anim.update( dt );

		for ( const n in POINTS ) {

			const [ bone, x, y, z ] = POINTS[ n ], p = points[ n ]; prevPoints[ n ].copy( p );
			p.set( x * this.sk.scale, y * this.sk.scale, z * this.sk.scale ).applyMatrix4( anim.world[ BONE[ bone ] ] );

		}

		prevPoints.headTop.copy( points.headTop ); points.headTop.set( 0, 0.13 * this.sk.scale, 0 ).applyMatrix4( anim.world[ BONE.head ] );
		CAPS.forEach( ( [ a, b, rad ], i ) => this.caps.set( i, points[ a ], points[ b ], rad * this.sk.scale * ( index ? 1.12 : 1 ), { owner: index, color: COLORS[ index ] } ) );

		const real = engine.time.realDt;
		this.auraShown += ( this.aura - this.auraShown ) * ( 1 - Math.exp( - real * 7 ) );
		this.rig.lift = this.auraShown * 1.15;
		this.rig.wind.set( - this.facing * 0.85, 0.12, 0.30 ); // hair and scarf always stream away from the opponent
		this.rig.update( anim.world, this.facing < 0, Math.max( dt * this.timeScale, Math.min( real, 1 / 30 ) * 0.4 ), this.colliders, ground ); // cloth never freezes completely

		this.flash *= Math.exp( - real * 40 );
		const u = this.mesh.u, c = this.flashColor;
		u.flash.value.set( c.r, c.g, c.b, this.flash * 1.7 ); u.aura.value = this.auraShown;
		const [ fx, fy ] = faceCell( this.expression ?? anim.expression ?? 'neutral' ); u.face.value.set( fx, fy );
		this.mesh.caster.center.copy( points.pelvis );
		const A = engine.fighterAura[ index ]; A.pos.copy( points.pelvis ); A.level = this.aura;

	}

}

export async function createFighters( engine, ctx ) {

	const q = new URLSearchParams( location.search ), viewer = q.has( 'model' );
	let Animator = null;
	if ( ! viewer ) try { ( { Animator } = await import( './anim/index.js' ) ); } catch ( e ) { console.warn( 'Animator not available, using the rest pose', e.message ); }
	const views = await Promise.all( [ 'raiken', 'enma' ].map( async ( id, i ) => {

		const sk = makeSkeleton( BUILDS[ id ] ), mesh = await CharacterMesh.load( engine, id, paintFaces( id ), paintEmblem( id ) );
		return new FighterView( engine, i, sk, Animator ? new Animator( sk, { index: i, style: id } ) : new RestPose( sk ), mesh );

	} ) );
	views[ 0 ].root.position.set( - 1.4, 0, 0 ); views[ 1 ].root.position.set( 1.4, 0, 0 );
	const flat = () => 0, ground = ( x, z ) => ( ctx.dirt?.groundHeight ?? flat )( x, z );

	engine.addPass( 'sim', 'fighter.skin', ( gpu ) => {

		for ( const v of views ) v.mesh.upload( gpu, v.rig.palette, v.facing < 0 );
		gpu.compute( 'fighter.skin', ( pass ) => { pass.setPipeline( CharacterMesh.pipeline() ); for ( const v of views ) v.mesh.skin( gpu, pass ); } );

	}, - 10 );

	engine.events.on( 'hit', ( e ) => views[ e.victim ]?.anim.impulse?.( e.dir, e.power ) );
	// shock waves blow hair and cloth away from the blast
	const gust = ( pos, power, reach = 4 ) => { for ( const v of views ) { const dx = v.root.position.x - pos.x, k = Math.max( 0, 1 - Math.abs( dx ) / reach ); if ( k > 0 ) v.rig.gust += ( dx < 0 ? - 1 : 1 ) * power * k; } };
	engine.events.on( 'hit', ( e ) => { if ( e.power > 0.45 ) gust( e.pos, 90 * e.power, 3.2 ); } );
	engine.events.on( 'beam:hit', ( e ) => gust( e.pos, 34, 5 ) );
	engine.events.on( 'super:beat', ( e ) => { if ( e.pos ) gust( e.pos, e.beat === 'finish' ? 150 : 60, 6 ); } );
	engine.events.on( 'match:reset', () => { for ( const v of views ) v.rig.fresh = true; } );

	const fighters = { views, update( dt ) { for ( const v of views ) v.update( dt, ground ); } };
	if ( viewer ) ( await import( './model/viewer.js' ) ).install( engine, fighters );
	return fighters;

}
