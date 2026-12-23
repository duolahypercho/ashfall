// The one skeleton that the animator, the character models, the hitboxes and the VFX all share.
//
// Rest pose, model space: the character faces +Z, its LEFT side is +X, feet on y = 0. Arms hang 40 degrees below horizontal (A-pose).
// Every bone has an identity rest rotation, so a bone's rest matrix is a pure translation and skin matrix = world * inverse(rest).
import * as THREE from 'three/webgpu';

// name, parent, rest position for a 1.80 m build
const A = 40 * Math.PI / 180, cx = Math.cos( A ), sy = - Math.sin( A );
const SHOULDER = [ 0.178, 1.455, - 0.012 ], arm = ( d ) => [ SHOULDER[ 0 ] + cx * d, SHOULDER[ 1 ] + sy * d, SHOULDER[ 2 ] ];
const side = ( s ) => {

	const S = s === 'L' ? 1 : - 1, m = ( p ) => [ p[ 0 ] * S, p[ 1 ], p[ 2 ] ];
	return [
		[ 'clavicle' + s, 'chest', m( [ 0.03, 1.462, 0.0 ] ) ],
		[ 'upperArm' + s, 'clavicle' + s, m( SHOULDER ) ],
		[ 'foreArm' + s, 'upperArm' + s, m( arm( 0.285 ) ) ],
		[ 'hand' + s, 'foreArm' + s, m( arm( 0.545 ) ) ],
		[ 'fingersA' + s, 'hand' + s, m( arm( 0.630 ) ) ],   // knuckles: curls all four fingers together
		[ 'fingersB' + s, 'fingersA' + s, m( arm( 0.672 ) ) ], // second joint
		[ 'thumb' + s, 'hand' + s, m( [ arm( 0.572 )[ 0 ], arm( 0.572 )[ 1 ], 0.022 ] ) ],
		[ 'thigh' + s, 'hips', m( [ 0.094, 0.925, 0.0 ] ) ],
		[ 'shin' + s, 'thigh' + s, m( [ 0.100, 0.505, 0.012 ] ) ],
		[ 'foot' + s, 'shin' + s, m( [ 0.104, 0.085, - 0.012 ] ) ],
		[ 'toe' + s, 'foot' + s, m( [ 0.108, 0.028, 0.118 ] ) ]
	];

};

const BONES = [
	[ 'hips', null, [ 0, 0.965, 0 ] ],
	[ 'spine', 'hips', [ 0, 1.085, 0.004 ] ],
	[ 'chest', 'spine', [ 0, 1.255, 0.0 ] ],
	[ 'neck', 'chest', [ 0, 1.505, - 0.012 ] ],
	[ 'head', 'neck', [ 0, 1.590, 0.004 ] ],
	...side( 'L' ), ...side( 'R' )
];

export const BONE_NAMES = BONES.map( ( b ) => b[ 0 ] );
export const BONE = Object.fromEntries( BONE_NAMES.map( ( n, i ) => [ n, i ] ) );

/** build: { height, shoulders, legs } scale factors relative to the 1.80 m base. */
export function makeSkeleton( { height = 1.8, shoulders = 1, legs = 1 } = {} ) {

	const k = height / 1.8;
	const rest = BONES.map( ( [ name, , p ] ) => {

		const v = new THREE.Vector3( ...p );
		if ( /clavicle|upperArm|foreArm|hand|fingers|thumb/.test( name ) ) v.x += Math.sign( v.x ) * SHOULDER[ 0 ] * ( shoulders - 1 ) * ( /clavicle/.test( name ) ? 0.15 : 1 );
		if ( ! /thigh|shin|foot|toe/.test( name ) ) v.y += 0.925 * ( legs - 1 ); else v.y *= legs;
		return v.multiplyScalar( k );

	} );
	const parent = BONES.map( ( b ) => ( b[ 1 ] === null ? - 1 : BONE[ b[ 1 ] ] ) );
	const local = rest.map( ( p, i ) => ( parent[ i ] < 0 ? p.clone() : p.clone().sub( rest[ parent[ i ] ] ) ) );
	return { names: BONE_NAMES, index: BONE, count: BONES.length, parent, rest, local, height, scale: k };

}

/** Point names that VFX, dirt, camera and hit detection ask for. Offsets are in rest-pose model space from the bone. */
export const POINTS = {
	pelvis: [ 'hips', 0, 0, 0 ], chest: [ 'chest', 0, 0.09, 0.02 ], neck: [ 'neck', 0, 0, 0 ], head: [ 'head', 0, 0.10, 0.01 ], face: [ 'head', 0, 0.075, 0.115 ],
	shoulderL: [ 'upperArmL', 0, 0, 0 ], elbowL: [ 'foreArmL', 0, 0, 0 ], handL: [ 'handL', cx * 0.075, sy * 0.075, 0 ],
	shoulderR: [ 'upperArmR', 0, 0, 0 ], elbowR: [ 'foreArmR', 0, 0, 0 ], handR: [ 'handR', - cx * 0.075, sy * 0.075, 0 ],
	hipL: [ 'thighL', 0, 0, 0 ], kneeL: [ 'shinL', 0, 0, 0.03 ], footL: [ 'footL', 0, - 0.04, 0.03 ], toeL: [ 'toeL', 0, 0, 0.06 ],
	hipR: [ 'thighR', 0, 0, 0 ], kneeR: [ 'shinR', 0, 0, 0.03 ], footR: [ 'footR', 0, - 0.04, 0.03 ], toeR: [ 'toeR', 0, 0, 0.06 ]
};

export const BUILDS = {
	raiken: { height: 1.80, shoulders: 1.06, legs: 1.03 },
	enma: { height: 1.93, shoulders: 1.24, legs: 1.0 }
};
