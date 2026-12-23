// Stand-in fighters: capsule mannequins with a tiny procedural pose system. Same FighterView interface as the real module.
import * as THREE from 'three/webgpu';
import { vec3, uniform } from 'three/tsl';
import { gbufferMaterial, MAT } from '../core/gbuffer.js';

const v = ( x, y, z ) => new THREE.Vector3( x, y, z );
const LIMBS = [ [ 'head', 'head2', 0.13 ], [ 'neck', 'chest', 0.07 ], [ 'chest', 'pelvis', 0.17 ], [ 'shoulderL', 'elbowL', 0.055 ], [ 'elbowL', 'handL', 0.05 ], [ 'shoulderR', 'elbowR', 0.055 ], [ 'elbowR', 'handR', 0.05 ], [ 'hipL', 'kneeL', 0.085 ], [ 'kneeL', 'footL', 0.06 ], [ 'hipR', 'kneeR', 0.085 ], [ 'kneeR', 'footR', 0.06 ], [ 'footL', 'toeL', 0.05 ], [ 'footR', 'toeR', 0.05 ] ];

// Poses in fighter space: +x forward (toward the opponent), +y up, +z toward the camera. [pelvis, chest, handL, handR, footL, footR]
const P = {
	idle: [ v( 0, 0.92, 0 ), v( 0.05, 1.34, 0 ), v( 0.38, 1.28, - 0.18 ), v( 0.26, 1.18, 0.22 ), v( 0.26, 0.05, - 0.16 ), v( - 0.28, 0.05, 0.18 ) ],
	punch: [ v( 0.12, 0.88, 0 ), v( 0.26, 1.3, 0 ), v( 0.12, 1.24, - 0.2 ), v( 0.98, 1.36, 0.04 ), v( 0.42, 0.05, - 0.14 ), v( - 0.42, 0.05, 0.2 ) ],
	kick: [ v( 0, 0.95, 0 ), v( - 0.22, 1.36, 0 ), v( 0.1, 1.4, - 0.3 ), v( - 0.5, 1.2, 0.3 ), v( - 0.05, 0.05, - 0.1 ), v( 0.95, 1.3, 0.08 ) ],
	guard: [ v( - 0.05, 0.86, 0 ), v( - 0.02, 1.26, 0 ), v( 0.24, 1.42, - 0.1 ), v( 0.24, 1.32, 0.12 ), v( 0.2, 0.05, - 0.18 ), v( - 0.34, 0.05, 0.2 ) ],
	hurt: [ v( - 0.12, 0.9, 0 ), v( - 0.3, 1.28, 0 ), v( 0.12, 1.1, - 0.4 ), v( - 0.1, 1.0, 0.42 ), v( 0.24, 0.05, - 0.16 ), v( - 0.3, 0.05, 0.18 ) ],
	air: [ v( 0, 1.0, 0 ), v( 0.05, 1.42, 0 ), v( 0.3, 1.3, - 0.3 ), v( - 0.2, 1.4, 0.35 ), v( 0.2, 0.42, - 0.14 ), v( - 0.16, 0.3, 0.16 ) ],
	charge: [ v( 0, 0.8, 0 ), v( 0.02, 1.22, 0 ), v( 0.22, 0.95, - 0.38 ), v( 0.22, 0.95, 0.38 ), v( 0.3, 0.05, - 0.34 ), v( - 0.3, 0.05, 0.36 ) ],
	beam: [ v( - 0.05, 0.84, 0 ), v( 0.12, 1.24, 0 ), v( 0.72, 1.22, - 0.06 ), v( 0.72, 1.18, 0.08 ), v( 0.4, 0.05, - 0.2 ), v( - 0.5, 0.05, 0.22 ) ],
	down: [ v( 0, 0.16, 0 ), v( - 0.44, 0.16, 0 ), v( - 0.6, 0.08, - 0.5 ), v( - 0.6, 0.08, 0.5 ), v( 0.8, 0.08, - 0.16 ), v( 0.8, 0.08, 0.2 ) ]
};
const MAP = { idle: 'idle', walkF: 'idle', walkB: 'idle', run: 'air', jab: 'punch', cross: 'punch', heavy: 'punch', uppercut: 'punch', kick: 'kick', roundhouse: 'kick', block: 'guard', blockHit: 'guard', hitHigh: 'hurt', hitLow: 'hurt', hitHeavy: 'hurt', launch: 'air', jump: 'air', fall: 'air', charge: 'charge', beamCharge: 'charge', beamFire: 'beam', fireball: 'beam', knockdown: 'down' };

function ik( a, c, la, lb, pole ) { // two-bone middle joint

	const d = c.clone().sub( a ), len = Math.min( d.length(), la + lb - 0.001 ), dir = d.normalize();
	const x = ( la * la - lb * lb + len * len ) / ( 2 * len ), h = Math.sqrt( Math.max( 0, la * la - x * x ) );
	const p = pole.clone().addScaledVector( dir, - pole.dot( dir ) ).normalize();
	return a.clone().addScaledVector( dir, x ).addScaledVector( p, h );

}

class StubView {

	constructor( engine, index ) {

		this.engine = engine; this.index = index; this.id = index ? 'enma' : 'raiken';
		this.root = new THREE.Object3D(); this.facing = index ? - 1 : 1; this.timeScale = 1;
		this.clip = 'idle'; this.pose = P.idle.map( ( p ) => p.clone() );
		this.points = {}; this.prev = {};
		this.flashU = uniform( new THREE.Vector3() );
		this.flash = 0; this.aura = 0; this.auraColor = new THREE.Color( index ? 0xff3a14 : 0x36c8ff );
		const c = index ? [ [ 0.55, 0.07, 0.06 ], [ 0.75, 0.55, 0.42 ], [ 0.08, 0.07, 0.08 ] ] : [ [ 0.05, 0.12, 0.42 ], [ 0.8, 0.6, 0.47 ], [ 0.75, 0.76, 0.8 ] ];
		const mats = [ [ c[ 0 ], MAT.TOON_CLOTH ], [ c[ 1 ], MAT.TOON_SKIN ], [ c[ 2 ], MAT.TOON_CLOTH ] ].map( ( [ a, id ] ) => gbufferMaterial( engine, { albedo: vec3( ...a ), matId: id, roughness: 0.7, emissive: this.flashU } ) );
		this.meshes = LIMBS.map( ( [ a, , r ], i ) => {

			const m = new THREE.Mesh( new THREE.CapsuleGeometry( 1, 1, 6, 16 ), mats[ i === 0 || i === 4 || i === 6 ? 1 : i > 6 ? 2 : 0 ] );
			m.userData.r = r; m.matrixAutoUpdate = false; m.frustumCulled = false; engine.scene.add( m ); return m;

		} );
		this.caps = engine.capsules.group( 'fighter' + index, LIMBS.length );
		this.t = Math.random() * 10;

	}

	play( clip ) { this.clip = clip; }
	setFlash( color, amount ) { this.flash = amount; this.flashU.value.set( color.r, color.g, color.b ).multiplyScalar( amount * 4 ); }
	setAura( level ) { this.aura = level; }
	setDamage() {} setExpression() {} setLocomotion() {}
	getPoint( name, out = new THREE.Vector3() ) { return out.copy( this.points[ name ] ?? this.root.position ); }
	getPrevPoint( name, out = new THREE.Vector3() ) { return out.copy( this.prev[ name ] ?? this.points[ name ] ?? this.root.position ); }

	update( dt ) {

		this.t += dt * this.timeScale;
		const target = P[ MAP[ this.clip ] ?? 'idle' ], k = 1 - Math.exp( - dt * this.timeScale * 28 );
		this.pose.forEach( ( p, i ) => p.lerp( target[ i ], k ) );
		const bob = Math.sin( this.t * 5 ) * 0.015;
		const W = ( p ) => v( p.x * this.facing, p.y + ( p.y > 0.3 ? bob : 0 ), p.z ).add( this.root.position );
		const [ pel, che, hL, hR, fL, fR ] = this.pose.map( W );
		const up = che.clone().sub( pel ).normalize(), q = {};
		q.pelvis = pel; q.chest = che; q.neck = che.clone().addScaledVector( up, 0.16 ); q.head = che.clone().addScaledVector( up, 0.27 ); q.head2 = q.head.clone().addScaledVector( up, 0.1 );
		q.shoulderL = che.clone().add( v( 0.04 * this.facing, 0.1, - 0.19 ) ); q.shoulderR = che.clone().add( v( 0.0, 0.1, 0.19 ) );
		q.hipL = pel.clone().add( v( 0, - 0.04, - 0.1 ) ); q.hipR = pel.clone().add( v( 0, - 0.04, 0.1 ) );
		q.handL = hL; q.handR = hR; q.footL = fL; q.footR = fR;
		const down = v( - 0.35 * this.facing, - 1, 0 ), fwd = v( this.facing, 0.1, 0 );
		q.elbowL = ik( q.shoulderL, hL, 0.29, 0.29, down ); q.elbowR = ik( q.shoulderR, hR, 0.29, 0.29, down );
		q.kneeL = ik( q.hipL, fL, 0.45, 0.45, fwd ); q.kneeR = ik( q.hipR, fR, 0.45, 0.45, fwd );
		q.toeL = fL.clone().add( v( 0.15 * this.facing, - 0.02, 0 ) ); q.toeR = fR.clone().add( v( 0.15 * this.facing, - 0.02, 0 ) );
		this.prev = this.points; this.points = q;
		const col = this.index ? [ 0.5, 0.1, 0.08 ] : [ 0.15, 0.2, 0.45 ];
		LIMBS.forEach( ( [ a, b, r ], i ) => {

			const A = q[ a ], B = q[ b ], m = this.meshes[ i ], len = Math.max( A.distanceTo( B ), 0.001 );
			const quat = new THREE.Quaternion().setFromUnitVectors( v( 0, 1, 0 ), B.clone().sub( A ).divideScalar( len ) );
			m.matrix.compose( A.clone().lerp( B, 0.5 ), quat, v( r, ( len + 2 * r ) / 3, r ) );
			this.caps.set( i, A, B, r, { owner: this.index, color: col } );

		} );
		this.flash *= Math.exp( - dt * 14 ); this.flashU.value.multiplyScalar( Math.exp( - dt * 14 ) );
		const A = this.engine.fighterAura[ this.index ]; A.pos.copy( pel ); A.level = this.aura;

	}

}

export async function createFighters( engine ) {

	const views = [ new StubView( engine, 0 ), new StubView( engine, 1 ) ];
	views[ 0 ].root.position.set( - 1.4, 0, 0 ); views[ 1 ].root.position.set( 1.4, 0, 0 );
	return { views, update( dt ) { for ( const f of views ) f.update( dt ); } };

}
