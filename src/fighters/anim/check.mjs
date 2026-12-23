// Headless checks of the Animator, no GPU needed:  node src/fighters/anim/check.mjs [-v]
import * as THREE from 'three/webgpu';
import { makeSkeleton, BUILDS, BONE, POINTS } from '../skeleton.js';
import { Animator } from './index.js';

const verbose = process.argv.includes( '-v' );
const DT = 1 / 60;
const NAMES = 'idle walkF walkB run backdash crouch jump fall land airdash block crouchBlock blockHit guardBreak jab cross roundhouse heavy sweep uppercut axekick throw airPunch airKick airSpike fireball charge powerup beamCharge beamFire teleport rushDash flurry finisher ultCharge ultSlam hitHigh hitLow hitHeavy launch wallSplat knockdown getup intro taunt win lose'.split( ' ' );
const AIR = new Set( [ 'jump', 'fall', 'airdash', 'airPunch', 'airKick', 'airSpike', 'launch', 'wallSplat' ] );
const SPEED = { walkF: 3, walkB: - 2.6, run: 10 };
let fails = 0;
const fail = ( msg ) => { fails ++; console.log( 'FAIL', msg ); };

const V = () => new THREE.Vector3();
const make = ( i, ground ) => {

	const sk = makeSkeleton( BUILDS[ i ? 'enma' : 'raiken' ] );
	const a = new Animator( sk, { index: i, style: i ? 'enma' : 'raiken' } );
	if ( ground ) a.groundHeight = ground;
	return a;

};
const joints = ( a ) => a.world.map( ( m ) => V().setFromMatrixPosition( m ) );
const point = ( a, name ) => { const [ b, x, y, z ] = POINTS[ name ]; return V().set( x, y, z ).multiplyScalar( a.skeleton.scale ).applyMatrix4( a.world[ BONE[ b ] ] ); };

function validate( a, tag, stats ) {

	const J = joints( a ), sk = a.skeleton;
	for ( let i = 0; i < sk.count; i ++ ) {

		if ( a.world[ i ].elements.some( ( e ) => ! Number.isFinite( e ) ) ) { fail( `${ tag }: NaN in ${ sk.names[ i ] }` ); return J; }
		const p = sk.parent[ i ];
		if ( p >= 0 ) {

			const want = sk.local[ i ].length(), got = J[ i ].distanceTo( J[ p ] ), err = Math.abs( got - want ) / want;
			if ( err > stats.len ) { stats.len = err; stats.lenAt = `${ tag } ${ sk.names[ i ] }`; }

		}

	}
	return J;

}

for ( const index of [ 0, 1 ] ) for ( const facing of [ 1, - 1 ] ) {

	const stats = { len: 0, lenAt: '', slide: 0, slideAt: '', low: 9, lowAt: '' };
	for ( const name of NAMES ) {

		const a = make( index );
		a.facing = facing;
		if ( ! a.clips[ name ] ) { fail( 'missing clip ' + name ); continue; }
		const vx = SPEED[ name ] ?? 0;
		const air = AIR.has( name );
		a.root.set( 0, air ? 0.9 : 0, 0 );
		a.setLocomotion( { vx, grounded: ! air } );
		for ( let i = 0; i < 40; i ++ ) a.update( DT );
		a.play( name, { restart: true } );
		const c = a.clips[ name ], frames = Math.ceil( ( c.loop ? Math.max( 1.5, c.duration * 2 ) : c.duration + 0.3 ) / DT );
		let prev = null, was = [ false, false ];
		for ( let f = 0; f < frames; f ++ ) {

			a.root.x += vx * facing * DT;
			a.update( DT );
			const J = validate( a, `${ a.style } ${ name } f${ f }`, stats );
			const planted = a.planted;
			[ 'toeL', 'toeR' ].forEach( ( t, k ) => {

				// the ball of the foot: sideways and along movement, while locked to the floor
				if ( planted[ k ] && was[ k ] && prev ) {

					const d = Math.hypot( J[ BONE[ t ] ].x - prev[ BONE[ t ] ].x, J[ BONE[ t ] ].z - prev[ BONE[ t ] ].z );
					if ( d > stats.slide ) { stats.slide = d; stats.slideAt = `${ name } f${ f } ${ t }`; }

				}

			} );
			was = planted; prev = J;
			if ( ! air ) for ( let i = 0; i < J.length; i ++ ) if ( J[ i ].y < stats.low ) { stats.low = J[ i ].y; stats.lowAt = `${ name } f${ f } ${ a.skeleton.names[ i ] }`; }

		}

	}
	console.log( `${ index ? 'enma' : 'raiken' } facing ${ facing }: bone length error ${ ( stats.len * 100 ).toFixed( 3 ) }% | planted foot slide ${ ( stats.slide * 100 ).toFixed( 2 ) } cm/frame (${ stats.slideAt }) | lowest joint ${ stats.low.toFixed( 3 ) } m (${ stats.lowAt })` );
	if ( stats.len > 0.005 ) fail( 'bone length ' + stats.lenAt );
	if ( stats.slide > 0.01 ) fail( 'foot slide ' + stats.slideAt );
	if ( stats.low < 0 ) fail( 'below ground ' + stats.lowAt );

}

// the strike pose is reached exactly at `startup`, whatever the durations
for ( const index of [ 0, 1 ] ) {

	const a = make( index ), lines = [];
	for ( const name of NAMES ) {

		const c = a.clips[ name ];
		if ( ! c.strike ) continue;
		for ( const S of [ c.strike, 0.07, 0.4 ] ) {

			const def = a._clips[ name ];
			a.play( name, { restart: true, startup: S, active: 0.1, recovery: 0.3 } );
			a.t = S; a.fadeDur = 0; a._sample( S );
			const key = def.keys.find( ( k ) => k.at[ 0 ] === 'h' && k.at[ 1 ] === 0 );
			let err = 0;
			for ( let j = 0; j < key.p.length; j ++ ) err = Math.max( err, Math.abs( a.target[ j ] - key.p[ j ] ) );
			if ( err > 1e-4 ) fail( `${ a.style } ${ name } S=${ S }: strike pose off by ${ err }` );

		}
		// where the striking limb is at contact, measured in front of the root
		const b = make( index );
		b.facing = 1;
		if ( AIR.has( name ) ) { b.root.y = 0.9; b.setLocomotion( { grounded: false } ); }
		for ( let i = 0; i < 40; i ++ ) b.update( DT );
		b.play( name, { restart: true, startup: c.strike, active: 0.1, recovery: 0.3 } );
		let t = 0;
		while ( t < c.strike - 1e-6 ) { const d = Math.min( DT, c.strike - t ); b.update( d ); t += d; }
		const limb = c.limb && c.limb !== 'body' ? c.limb : 'handR', p = point( b, limb );
		lines.push( `${ name } ${ limb } ${ p.x.toFixed( 2 ) }/${ ( p.y - b.root.y ).toFixed( 2 ) }` );

	}
	console.log( a.style, 'contact (forward/height m):', lines.join( ', ' ) );

}

// interrupting any clip with any other: how far does a joint jump in the first frame?
{

	const normal = NAMES.filter( ( n ) => ! AIR.has( n ) );
	let worst = 0, worstAt = '', sum = 0, count = 0, worstFirst = 0, worstFirstAt = '';
	const natural = new Map(), a = make( 0 ), rnd = ( () => { let s = 7; return () => ( s = ( s * 16807 ) % 2147483647 ) / 2147483647; } )();
	for ( const from of NAMES ) for ( const to of NAMES ) {

		a.play( from, { restart: true, fade: 0 } );
		const n = 2 + Math.floor( rnd() * 20 );
		for ( let i = 0; i < n; i ++ ) a.update( DT );
		let prev = joints( a ), before = 0;
		a.update( DT );
		let J = joints( a );
		for ( let i = 0; i < J.length; i ++ ) before = Math.max( before, J[ i ].distanceTo( prev[ i ] ) );
		a.play( to, { restart: true } );
		if ( ! natural.has( to ) ) {

			// how fast the incoming clip moves on its own, so a punch loop is not mistaken for a pop
			const b = make( 0 );
			b.play( to, { restart: true, fade: 0 } );
			let p = null, m = 0;
			for ( let f = 0; f < 20; f ++ ) { b.update( DT ); const q = joints( b ); if ( p ) for ( let i = 0; i < q.length; i ++ ) m = Math.max( m, q[ i ].distanceTo( p[ i ] ) ); p = q; }
			natural.set( to, m );

		}
		before = Math.max( before, natural.get( to ) );
		for ( let f = 0; f < 3; f ++ ) {

			prev = J; a.update( DT ); J = joints( a );
			let d = 0, who = 0;
			for ( let i = 0; i < J.length; i ++ ) { const x = J[ i ].distanceTo( prev[ i ] ); if ( x > d ) { d = x; who = i; } }
			const extra = d - before;
			if ( f === 0 ) { sum += Math.max( 0, extra ); count ++; if ( extra > worstFirst && ! /^hit|launch|wallSplat|knockdown/.test( to ) ) { worstFirst = extra; worstFirstAt = `${ from } -> ${ to } ${ a.skeleton.names[ who ] }`; } }
			// hit reactions are meant to snap, everything else has to ease in
			if ( extra > worst && ! /knockdown|getup|launch/.test( from ) && ! /^hit|teleport|rushDash|blockHit|launch|wallSplat|knockdown|guardBreak/.test( to ) && normal.includes( to ) && normal.includes( from ) && ! a.clips[ to ].strike ) { worst = extra; worstAt = `${ from } -> ${ to } f${ f } ${ a.skeleton.names[ who ] }`; }

		}

	}
	console.log( `transitions: ${ count } pairs, mean added first-frame step ${ ( sum / count * 100 ).toFixed( 2 ) } cm, worst into non-strike clips ${ ( worst * 100 ).toFixed( 1 ) } cm (${ worstAt }), worst first frame ${ ( worstFirst * 100 ).toFixed( 1 ) } cm (${ worstFirstAt })` );
	if ( worst > 0.4 ) fail( 'speed spike ' + worstAt );

}

// sloped, bumpy ground: planted feet sit on it and stay put. Hitstop: nothing breaks and the victim shudders.
for ( const index of [ 0, 1 ] ) {

	const ground = ( x, z ) => 0.12 * x + 0.04 * Math.sin( x * 3 ) - 0.06 * z;
	const a = make( index, ground );
	let off = 0, slide = 0, prev = null, was = [ false, false ];
	for ( const name of [ 'idle', 'walkF', 'walkB', 'jab', 'cross', 'crouch', 'idle' ] ) {

		const vx = SPEED[ name ] ?? 0;
		a.setLocomotion( { vx, grounded: true } );
		a.play( name, { restart: true } );
		for ( let f = 0; f < 60; f ++ ) {

			a.root.x += vx * DT;
			a.update( DT );
			const J = joints( a ), planted = a.planted;
			[ 'toeL', 'toeR' ].forEach( ( t, k ) => {

				const p = J[ BONE[ t ] ];
				if ( planted[ k ] ) { const e = Math.abs( p.y - ground( p.x, p.z ) - 0.028 * a.skeleton.scale ); if ( e > off ) { off = e; if ( verbose ) console.log( 'off', name, f, t, e.toFixed( 3 ), 'drop', a.solver.drop.toFixed( 3 ) ); } }
				if ( planted[ k ] && was[ k ] ) slide = Math.max( slide, Math.hypot( p.x - prev[ BONE[ t ] ].x, p.z - prev[ BONE[ t ] ].z ) );

			} );
			prev = J; was = planted;

		}

	}
	console.log( `${ a.style } on a slope: planted foot off the ground by at most ${ ( off * 100 ).toFixed( 1 ) } cm, slide ${ ( slide * 100 ).toFixed( 2 ) } cm/frame` );
	if ( off > 0.03 ) fail( 'feet off the slope' );
	if ( slide > 0.01 ) fail( 'slide on slope' );

	a.play( 'hitHigh', { restart: true } );
	for ( let f = 0; f < 4; f ++ ) a.update( DT );
	a.timeScale = 0;
	const h0 = joints( a )[ BONE.head ];
	let shake = 0;
	for ( let f = 0; f < 6; f ++ ) { a.update( DT ); validate( a, 'hitstop', { len: 0 } ); shake = Math.max( shake, joints( a )[ BONE.head ].distanceTo( h0 ) ); }
	if ( shake < 0.003 || shake > 0.12 ) fail( 'hitstop shudder ' + shake );

}

// CPU: both fighters, one frame
{

	const a = make( 0 ), b = make( 1 );
	const seq = [ 'idle', 'jab', 'walkF', 'roundhouse', 'run', 'beamFire', 'charge', 'knockdown' ];
	const run = ( n ) => {

		for ( let i = 0; i < n; i ++ ) {

			if ( i % 30 === 0 ) { const c = seq[ ( i / 30 ) % seq.length ]; a.play( c ); b.play( c ); }
			a.update( DT ); b.update( DT );

		}

	};
	run( 3000 );
	const t0 = performance.now();
	run( 20000 );
	const ms = ( performance.now() - t0 ) / 20000;
	console.log( `cpu: ${ ms.toFixed( 4 ) } ms per frame for both animators` );
	if ( ms > 0.4 ) fail( 'too slow' );

}

console.log( fails ? `${ fails } FAILURES` : 'all checks passed' );
if ( verbose ) console.log( NAMES.length, 'clips' );
process.exit( fails ? 1 : 0 );
