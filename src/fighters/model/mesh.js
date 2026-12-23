// GPU side of the characters: loads the baked mesh, skins it in one compute pass into world-space buffers, and draws body + ink outline into the G-buffer.
// The posed buffers are shared with the shadow map, the motion vectors and the afterimages.
import * as THREE from 'three/webgpu';
import { Fn, vec2, vec3, vec4, float, uint, storage, vertexIndex, varying, uniform, uniformArray, texture, fract, abs, fwidth, max, min, clamp, mix, smoothstep, select, positionWorld } from 'three/tsl';
import { gbufferMaterial, MAT } from '../../core/gbuffer.js';
import { PALETTE_FLOATS } from './rig.js';

const TOON = { skin: MAT.TOON_SKIN, cloth: MAT.TOON_CLOTH, hair: MAT.TOON_HAIR, metal: MAT.TOON_METAL, face: MAT.TOON_FACE };

const SKIN = /* wgsl */`
#include <frame>
struct Bone { r0 : vec4f, r1 : vec4f, r2 : vec4f, qr : vec4f, qd : vec4f };
struct Vert { p : vec3f, ao : f32, n : vec3f, outline : f32, joints : u32, weights : u32, pad0 : u32, pad1 : u32, attr : vec4f };
struct Params { count : u32, reset : u32, mirror : f32, dq : f32 };
@group(1) @binding(0) var<uniform> P : Params;
@group(1) @binding(1) var<storage, read> verts : array<Vert>;
@group(1) @binding(2) var<storage, read> bones : array<Bone>;
@group(1) @binding(3) var<storage, read_write> outPos : array<vec4f>;
@group(1) @binding(4) var<storage, read_write> outPrev : array<vec4f>;
@group(1) @binding(5) var<storage, read_write> outNrm : array<vec4f>;
@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x + id.y * 64u * 1024u; if (i >= P.count) { return; }
  let v = verts[i]; let w = unpack4x8unorm(v.weights);
  // linear blend loses volume at bent joints, dual quaternions gain some: half of each keeps elbows and knees full
  var m0 = vec4f(0.0); var m1 = vec4f(0.0); var m2 = vec4f(0.0); var qr = vec4f(0.0); var qd = vec4f(0.0);
  let q0 = bones[v.joints & 255u].qr;
  for (var k = 0u; k < 4u; k++) {
    if (w[k] <= 0.0) { continue; }
    let b = bones[(v.joints >> (8u * k)) & 255u]; let s = w[k] * select(-1.0, 1.0, dot(b.qr, q0) >= 0.0);
    m0 += b.r0 * w[k]; m1 += b.r1 * w[k]; m2 += b.r2 * w[k]; qr += b.qr * s; qd += b.qd * s;
  }
  let p = vec4f(v.p, 1.0);
  let lp = vec3f(dot(m0, p), dot(m1, p), dot(m2, p)); let ln = vec3f(dot(m0.xyz, v.n), dot(m1.xyz, v.n), dot(m2.xyz, v.n));
  let il = 1.0 / length(qr); qr *= il; qd *= il;
  let dp = v.p + 2.0 * cross(qr.xyz, cross(qr.xyz, v.p) + qr.w * v.p) + 2.0 * (qr.w * qd.xyz - qd.w * qr.xyz + cross(qr.xyz, qd.xyz));
  let dn = v.n + 2.0 * cross(qr.xyz, cross(qr.xyz, v.n) + qr.w * v.n);
  let S = vec3f(P.mirror, 1.0, 1.0);
  let o = mix(lp, dp, P.dq) * S; let n = normalize(mix(ln, dn, P.dq)) * S;
  outPrev[i] = select(outPos[i], vec4f(o, 1.0), P.reset == 1u);
  outPos[i] = vec4f(o, 1.0); outNrm[i] = vec4f(n, v.outline);
}`;

let skinPipe = null, skinBGL = null;

export class CharacterMesh {

	static async load( engine, id, faceTexture, emblemTexture ) {

		const base = new URL( 'fighters/', document.baseURI );
		const [ meta, bin ] = await Promise.all( [ fetch( new URL( id + '.json', base ) ).then( ( r ) => r.json() ), fetch( new URL( id + '.bin', base ) ).then( ( r ) => r.arrayBuffer() ) ] );
		if ( ! skinPipe ) {

			skinBGL = engine.gpu.bgl( 'fighter.skin', [ 'uniform', 'read', 'read', 'rw', 'rw', 'rw' ] );
			skinPipe = engine.gpu.computePipeline( 'fighter.skin', SKIN, [ skinBGL ] );

		}

		skinPipe = await skinPipe;
		return new CharacterMesh( engine, id, meta, bin, faceTexture, emblemTexture );

	}

	constructor( engine, id, meta, bin, faceTexture, emblemTexture ) {

		const { gpu } = engine, n = meta.vertexCount, S = meta.stride;
		this.engine = engine; this.meta = meta; this.count = n;

		// ---- unpack the 28-byte vertices
		const dv = new DataView( bin ), V = 16, buf = new ArrayBuffer( n * V * 4 ), f = new Float32Array( buf ), u = new Uint32Array( buf );
		const half = ( h ) => { const s = h & 0x8000 ? - 1 : 1, e = ( h >> 10 ) & 31, m = h & 1023; return e === 0 ? s * m * 2 ** - 24 : s * ( 1 + m / 1024 ) * 2 ** ( e - 15 ); };
		for ( let i = 0; i < n; i ++ ) {

			const o = i * S, d = i * V;
			for ( let k = 0; k < 3; k ++ ) f[ d + k ] = meta.lo[ k ] + dv.getUint16( o + k * 2, true ) / 65535 * meta.span;
			let x = dv.getInt16( o + 8, true ) / 32767, y = dv.getInt16( o + 10, true ) / 32767; const z = 1 - Math.abs( x ) - Math.abs( y );
			if ( z < 0 ) { const a = ( 1 - Math.abs( y ) ) * ( x >= 0 ? 1 : - 1 ), b = ( 1 - Math.abs( x ) ) * ( y >= 0 ? 1 : - 1 ); x = a; y = b; }
			const l = Math.hypot( x, y, z );
			f[ d + 3 ] = dv.getUint8( o + 24 ) / 255; f[ d + 4 ] = x / l; f[ d + 5 ] = y / l; f[ d + 6 ] = z / l; f[ d + 7 ] = dv.getUint8( o + 7 ) / 255;
			u[ d + 8 ] = dv.getUint32( o + 12, true ); u[ d + 9 ] = dv.getUint32( o + 16, true );
			f[ d + 12 ] = half( dv.getUint16( o + 20, true ) ); f[ d + 13 ] = half( dv.getUint16( o + 22, true ) ); f[ d + 14 ] = dv.getUint8( o + 6 ); f[ d + 15 ] = dv.getUint8( o + 25 ) / 255;

		}

		const idx = new Uint32Array( bin, n * S, meta.indexCount ), low = new Uint32Array( bin, n * S + meta.indexCount * 4, meta.shadowIndexCount );
		this.staticBuf = engine.sharedBuffer( id + '.verts', 4, n * 4, { data: f } );
		this.pos = engine.sharedBuffer( id + '.pos', 4, n ); this.prev = engine.sharedBuffer( id + '.prev', 4, n ); this.nrm = engine.sharedBuffer( id + '.nrm', 4, n );
		this.indexBuf = gpu.buffer( id + '.index', idx, 'index+storage' ); this.shadowIndex = gpu.buffer( id + '.shadowIndex', low, 'index+storage' );
		this.boneBuf = gpu.buffer( id + '.bones', ( meta.firstChain + meta.nodes.length ) * PALETTE_FLOATS * 4, 'storage' );
		this.params = gpu.buffer( id + '.params', 16, 'uniform' ); this.pf = new ArrayBuffer( 16 ); this.pu = new Uint32Array( this.pf ); this.ff = new Float32Array( this.pf );
		this.bg = gpu.bindGroup( id + '.skin', skinBGL, [ this.params, this.staticBuf.gpu, this.boneBuf, this.pos.gpu, this.prev.gpu, this.nrm.gpu ] );
		this.reset = 2;

		// ---- look
		this.u = { flash: uniform( new THREE.Vector4() ), aura: uniform( 0 ), auraColor: uniform( new THREE.Vector3() ), face: uniform( new THREE.Vector2() ), damage: uniform( 0 ), dissolve: uniform( 0 ), outline: uniform( 1 ) };
		const flip = Uint32Array.from( idx ); for ( let i = 0; i < flip.length; i += 3 ) { const t = flip[ i + 1 ]; flip[ i + 1 ] = flip[ i + 2 ]; flip[ i + 2 ] = t; }
		const body = this._material( id, faceTexture, emblemTexture ), ink = this._outline( id );
		this.meshes = [ idx, flip ].map( ( index, k ) => {

			const g = new THREE.BufferGeometry();
			g.setIndex( new THREE.BufferAttribute( index.slice(), 1 ) );
			g.setAttribute( 'position', new THREE.BufferAttribute( new Float32Array( 3 ), 3 ) ); // never read: vertices come from the posed buffers
			g.boundingSphere = new THREE.Sphere( new THREE.Vector3(), 1e5 );
			return [ body, ink ].map( ( m, j ) => { const mesh = new THREE.Mesh( g, m ); mesh.frustumCulled = false; mesh.matrixAutoUpdate = false; mesh.visible = k === 0; mesh.name = `${ id }.${ j ? 'ink' : 'body' }`; engine.scene.add( mesh ); return mesh; } );

		} );

		this.caster = engine.casters.add( { name: id, positions: this.pos.gpu, indices: this.shadowIndex, indexCount: meta.shadowIndexCount, center: new THREE.Vector3(), radius: 1.6, dynamic: true, visible: true } );
		this.posed = { positions: this.pos.gpu, prevPositions: this.prev.gpu, normals: this.nrm.gpu, indices: this.indexBuf, indexCount: meta.indexCount, vertexCount: n, shadowIndices: this.shadowIndex, shadowIndexCount: meta.shadowIndexCount };

	}

	_inputs() {

		const n = this.count, S = storage( this.staticBuf.attr, 'vec4', n * 4 ).toReadOnly(), at = ( b ) => storage( b.attr, 'vec4', n ).toReadOnly().element( vertexIndex );
		const v = uint( vertexIndex ).mul( 4 );
		return { P: at( this.pos ).xyz, Q: at( this.prev ).xyz, N: at( this.nrm ), rest: S.element( v ), restN: S.element( v.add( 1 ) ), attr: S.element( v.add( 3 ) ) };

	}

	_lut() {

		const list = []; const v4 = ( a, w ) => new THREE.Vector4( a[ 0 ], a[ 1 ], a[ 2 ], w );
		for ( const m of this.meta.materials ) list.push( v4( m.a, TOON[ m.toon ] ), v4( m.b ?? m.a, m.soft ?? 0 ), v4( m.line ?? m.a, m.line ? m.lineWidth ?? 0.001 : 0 ), new THREE.Vector4( m.toon === 'metal' ? 0.3 : 0.8, m.toon === 'metal' ? 1 : 0, m.glow ?? 0, { face: 1, emblem: 2, tattoo: 3 }[ m.decal ] ?? 0 ), new THREE.Vector4( m.layer ?? 0, 0, 0, 0 ) );
		return uniformArray( list, 'vec4' );

	}

	/** Outer cloth is drawn a little nearer along the view ray: same pixel, but trousers never show through a coat that rests on them. */
	_layered( P, lut, attr ) { return P.sub( P.sub( this.engine.u.camPos ).normalize().mul( lut.element( uint( attr.z.add( 0.5 ) ).mul( 5 ).add( 4 ) ).x ) ); }

	_material( id, faceTexture, emblemTexture ) {

		const { P, Q, N, rest, restN, attr } = this._inputs(), { u } = this, e = this.engine.u, lut = this._lut();
		const r = varying( rest ), rn = varying( restN.xyz ), at = varying( attr ), mat = varying( attr.z ).setInterpolation( 'flat' );
		const row = ( k ) => lut.element( uint( mat.add( 0.5 ) ).mul( 5 ).add( k ) );
		const A = row( 0 ).toVar(), B = row( 1 ).toVar(), C = row( 2 ).toVar(), D = row( 3 ).toVar();
		const worldP = varying( P ), pixel = worldP.sub( e.camPos ).length().mul( 0.6114 ).div( e.res.y ); // metres per pixel at fov 34
		const albedo = Fn( () => {

			// two-tone border and repeated seams come from interpolated distances, so they stay sharp at any zoom
			const tone = at.x, crisp = clamp( tone.div( max( fwidth( tone ), 1e-6 ) ).add( 0.5 ), 0, 1 ), soft = smoothstep( B.w.negate(), B.w, tone );
			const col = mix( A.rgb, B.rgb, select( B.w.greaterThan( 0 ), soft, crisp ) ).toVar();
			const px = abs( fract( at.y.add( 0.5 ) ).sub( 0.5 ) ).div( max( fwidth( at.y ), 1e-6 ) ), half = max( C.w.div( pixel ), 0.75 );
			col.assign( mix( col, C.rgb, clamp( half.sub( px ).add( 0.5 ), 0, 1 ).mul( min( C.w.div( pixel ).mul( 1.6 ), 1 ) ).mul( select( C.w.greaterThan( 0 ), 1, 0 ) ) ) );
			const { face, emblem } = this.meta.decals;
			if ( face && faceTexture ) {

				const uv = r.xy.sub( vec2( face.origin[ 0 ], face.origin[ 1 ] ) ).div( face.size ), cell = uv.clamp( 0.004, 0.996 ).add( u.face ).div( vec2( 3, 2 ) );
				const t = texture( faceTexture, vec2( cell.x, cell.y ) );
				col.assign( mix( col, t.rgb, t.a.mul( select( D.w.equal( 1 ), 1, 0 ) ).mul( smoothstep( 0.0, 0.25, rn.z ) ) ) );

			}

			if ( emblem && emblemTexture ) {

				const uv = r.xy.sub( vec2( emblem.origin[ 0 ], emblem.origin[ 1 ] ) ).div( emblem.size ), m = emblem.back ? vec2( uv.x.oneMinus(), uv.y ) : uv;
				const inside = select( uv.x.greaterThan( 0 ).and( uv.x.lessThan( 1 ) ).and( uv.y.greaterThan( 0 ) ).and( uv.y.lessThan( 1 ) ), 1, 0 );
				const t = texture( emblemTexture, m.clamp( 0.001, 0.999 ) );
				col.assign( mix( col, t.rgb, t.a.mul( select( D.w.equal( 2 ), 1, 0 ) ).mul( inside ).mul( smoothstep( 0.1, 0.3, rn.z.mul( emblem.back ? - 1 : 1 ) ) ) ) );

			}

			return col;

		} )();
		const tip = smoothstep( B.w.negate(), B.w.mul( 1.5 ), at.x ), glow = u.auraColor.mul( D.z.mul( tip ).mul( u.aura.mul( 5 ).add( 0.35 ) ) );
		return gbufferMaterial( this.engine, {
			name: id + '.body', positionNode: this._layered( P, lut, attr ), worldPos: P, prevWorldPos: Q, normal: varying( N.xyz ), albedo, matId: A.w, roughness: D.x, metalness: D.y, ao: r.w, aux: at.w,
			emissive: glow.add( u.flash.xyz.mul( u.flash.w ) )
		} );

	}

	/**
	 * Ink line: the same body, pushed out along its normals and seen from the inside. Constant width on screen, thinner at tips.
	 * It also sits slightly farther along the view ray, so small bumps (above all the nose) get a line only against what is well behind them.
	 */
	_outline( id ) {

		const { P, Q, N, attr } = this._inputs(), e = this.engine.u, lut = this._lut();
		const width = P.sub( e.camPos ).length().mul( 0.6114 / 1440 ).mul( 2.1 ).clamp( 0.0008, 0.0065 ).mul( N.w ).mul( this.u.outline );
		const slot = uint( attr.z.add( 0.5 ) ).mul( 5 ), A = lut.element( slot ), back = P.sub( e.camPos ).normalize().mul( select( lut.element( slot.add( 3 ) ).w.equal( 1 ), 0.034, 0.003 ) );
		const o = N.xyz.mul( width ).add( back );
		return gbufferMaterial( this.engine, { name: id + '.ink', side: THREE.BackSide, positionNode: this._layered( P.add( o ), lut, attr ), worldPos: P.add( o ), prevWorldPos: Q.add( o ), normal: varying( N.xyz ), albedo: varying( A.rgb.mul( 0.10 ).add( vec3( 0.004, 0.003, 0.008 ) ) ).setInterpolation( 'flat' ), matId: MAT.OUTLINE, roughness: 1, emissive: this.u.flash.xyz.mul( this.u.flash.w ).mul( 0.6 ) } );

	}

	/** Records the skinning pass. palette: Float32Array from the rig. */
	skin( gpu, pass, palette, mirrored ) {

		pass.setBindGroup( 1, this.bg );
		pass.dispatchWorkgroups( Math.min( 1024, Math.ceil( this.count / 64 ) ), Math.ceil( this.count / 65536 ) );

	}

	upload( gpu, palette, mirrored ) {

		this.pu[ 0 ] = this.count; this.pu[ 1 ] = this.reset > 0 ? 1 : 0; this.ff[ 2 ] = mirrored ? - 1 : 1; this.ff[ 3 ] = 0.5;
		if ( this.reset > 0 ) this.reset --;
		gpu.write( this.params, this.ff ); gpu.write( this.boneBuf, palette );
		this.meshes.forEach( ( pair, k ) => pair.forEach( ( m ) => { m.visible = this.visible !== false && k === ( mirrored ? 1 : 0 ); } ) );

	}

	static pipeline() { return skinPipe; }

}
