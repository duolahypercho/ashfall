// TSL helper: builds a three.js NodeMaterial that writes the project's G-buffer.
//
//  target 0  rgba8unorm    sqrt(albedo).rgb, material id / 255
//  target 1  rgba16float   octahedral world normal.xy, roughness, metalness
//  target 2  rgba16float   emissive.rgb (HDR), ambient occlusion
//  target 3  rgba16float   motion (uv units, current - previous).xy, height offset (m, <= 0, parallax depth below the surface), aux
import * as THREE from 'three/webgpu';
import { Fn, vec2, vec3, vec4, float, abs, sqrt, max, clamp, select, sign, outputStruct, varying, positionWorld, normalWorld, Discard } from 'three/tsl';

/** Material ids. The lighting pass switches its shading model on them. */
export const MAT = {
	DEFAULT: 0, GROUND: 1, ROCK: 2, DEBRIS: 3, METAL: 4,
	TOON_SKIN: 10, TOON_CLOTH: 11, TOON_HAIR: 12, TOON_METAL: 13, TOON_FACE: 14, // cel shaded, 10..14
	OUTLINE: 15,  // ink outline: unlit, slightly tinted by ambient
	UNLIT: 16     // emissive only
};

export const octEncodeNode = /*@__PURE__*/ Fn( ( [ nIn ] ) => {

	const n = nIn.div( abs( nIn.x ).add( abs( nIn.y ) ).add( abs( nIn.z ) ) );
	const wrap = vec2( 1 ).sub( abs( n.yx ) ).mul( vec2( select( n.x.greaterThanEqual( 0 ), 1, - 1 ), select( n.y.greaterThanEqual( 0 ), 1, - 1 ) ) );
	return select( n.z.greaterThanEqual( 0 ), n.xy, wrap );

} );

/**
 * gbufferMaterial(engine, {
 *   albedo: vec3 node (LINEAR), roughness, metalness, emissive: vec3, ao, matId: number or float node,
 *   normal: vec3 node, WORLD space, normalized (default: normalWorld),
 *   worldPos: vec3 node (default positionWorld), prevWorldPos: vec3 node (default = worldPos, i.e. only camera motion),
 *   heightOff: float node (<= 0), aux: float node 0..1, discard: bool node,
 *   positionNode, vertexNode: forwarded to the material, side, depthWrite
 * })
 */
export function gbufferMaterial( engine, o = {} ) {

	const m = new THREE.NodeMaterial();
	m.name = o.name ?? 'gbuffer';
	m.side = o.side ?? THREE.FrontSide;
	m.lights = false;
	m.fog = false;
	if ( o.positionNode ) m.positionNode = o.positionNode;
	if ( o.vertexNode ) m.vertexNode = o.vertexNode;
	if ( o.depthWrite !== undefined ) m.depthWrite = o.depthWrite;

	const u = engine.u;
	const posW = o.worldPos ?? positionWorld;
	const prevW = o.prevWorldPos ?? posW;
	const cur = varying( u.viewProjNJ.mul( vec4( posW, 1 ) ), 'v_cur' );
	const prev = varying( u.prevViewProjNJ.mul( vec4( prevW, 1 ) ), 'v_prev' );
	const motion = cur.xy.div( cur.w ).sub( prev.xy.div( prev.w ) ).mul( vec2( 0.5, - 0.5 ) );

	let albedo = vec3( o.albedo ?? vec3( 0.5 ) );
	if ( o.discard ) { const a = albedo, d = o.discard; albedo = Fn( () => { Discard( d ); return a; } )(); }

	const n = ( o.normal ?? normalWorld ).normalize();
	const id = typeof o.matId === 'number' || o.matId === undefined ? float( ( o.matId ?? 0 ) / 255 ) : o.matId.div( 255 );

	m.fragmentNode = outputStruct(
		vec4( sqrt( max( albedo, 0 ) ), id ),
		vec4( octEncodeNode( n ), clamp( float( o.roughness ?? 0.8 ), 0.03, 1 ), float( o.metalness ?? 0 ) ),
		vec4( vec3( o.emissive ?? vec3( 0 ) ), float( o.ao ?? 1 ) ),
		vec4( motion, float( o.heightOff ?? 0 ), float( o.aux ?? 0 ) )
	);
	return m;

}
