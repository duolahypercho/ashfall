// The anime screen language: a small state machine that the composite pass reads once per frame.
// Everything runs on real time, so it behaves the same at any frame rate and during hitstop or slow motion.
import * as THREE from 'three/webgpu';
import { ENERGY } from '../../core/palette.js';

const IMPACT_POWER = 0.55;          // jabs and crosses never get a drawn frame
const IMPACT_GAP = 0.4;             // at most 2.5 per second, for photosensitive players

export function createFx( engine, post ) {

	const pulse = () => ( { amount: 0, age: 0, dur: 1, fresh: false, center: new THREE.Vector3(), hasCenter: false, color: [ 0, 0, 0 ] } );
	const P = { chroma: pulse(), radial: pulse(), flash: pulse(), lines: pulse(), desat: pulse(), expo: pulse() };
	const impact = { age: 0, fresh: false, frames: 0, pos: new THREE.Vector3(), color: [ 1, 1, 1 ], colored: false, seed: 0, since: 10 };
	const focusPos = new THREE.Vector3(), proj = new THREE.Vector3(), tmp = new THREE.Vector3();
	let letterTarget = 0, letter = 0, focusTarget = 0, focusAmt = 0, drawing = 0;

	const env = ( p ) => {

		const t = p.age / p.dur;
		return t >= 1 ? 0 : p.amount * ( 1 - t ) * ( 1 - t );

	};

	// a new pulse replaces the running one only if it is at least as strong as what is left of it
	const start = ( p, amount, seconds, center ) => {

		if ( Math.abs( amount ) < Math.abs( env( p ) ) ) return false;
		p.amount = amount; p.dur = Math.max( 1e-3, seconds ); p.age = 0; p.fresh = true;
		p.hasCenter = !! center;
		if ( center ) p.center.copy( center );
		return true;

	};

	const fx = {
		impactFrame( { pos, power = 1, style = 'mono' } = {} ) {

			if ( power < IMPACT_POWER || impact.since < IMPACT_GAP ) return;
			impact.frames = power >= 0.75 ? 3 : 2;
			impact.age = 0; impact.fresh = true; impact.since = 0;
			impact.pos.copy( pos ?? tmp.set( 0, 1.2, 0 ) );
			impact.seed = ( impact.seed + 7 ) % 97;
			const color = Array.isArray( style ) ? style : typeof style === 'number' ? ENERGY[ style ].main : null;
			impact.colored = !! color;
			if ( color ) impact.color = color;

		},
		speedLines( amount = 1, seconds = 0.4, center ) { start( P.lines, amount, seconds, center ); },
		radialBlur( amount = 1, seconds = 0.2, center ) { start( P.radial, amount, seconds, center ); },
		chroma( amount = 1, seconds = 0.2 ) { start( P.chroma, amount, seconds ); },
		flash( rgb = [ 1, 1, 1 ], amount = 1, seconds = 0.15 ) { if ( start( P.flash, amount, seconds ) ) P.flash.color = rgb; },
		desaturate( amount = 1, seconds = 0.5 ) { start( P.desat, amount, seconds ); },
		exposureKick( ev = 0.5, seconds = 0.3 ) { start( P.expo, ev, seconds ); },
		letterbox( on ) { letterTarget = on ? 1 : 0; },
		focus( worldPos, amount = 0 ) { focusTarget = worldPos ? amount : 0; if ( worldPos ) focusPos.copy( worldPos ); },
		reset() {

			for ( const k in P ) { P[ k ].amount = 0; P[ k ].age = 0; }
			impact.frames = 0; letterTarget = focusTarget = 0; letter = focusAmt = 0;

		}
	};

	const step = ( p, dt ) => { if ( p.fresh ) p.fresh = false; else p.age += dt; };

	function update( realDt ) {

		for ( const k in P ) step( P[ k ], realDt );
		if ( impact.fresh ) impact.fresh = false; else impact.age += realDt;
		impact.since += realDt;
		letter += ( letterTarget - letter ) * ( 1 - Math.exp( - realDt * 9 ) );
		focusAmt += ( focusTarget - focusAmt ) * ( 1 - Math.exp( - realDt * 6 ) );
		if ( Math.abs( letter - letterTarget ) < 0.002 ) letter = letterTarget;

	}

	const uvOf = ( out, p ) => {

		proj.copy( p ).project( engine.camera );
		// behind the camera or far off screen: keep it near the frame
		out[ 0 ] = Math.min( 1.3, Math.max( - 0.3, proj.z > 1 ? 0.5 : proj.x * 0.5 + 0.5 ) );
		out[ 1 ] = Math.min( 1.3, Math.max( - 0.3, proj.z > 1 ? 0.5 : 0.5 - proj.y * 0.5 ) );
		return out;

	};

	const uv = [ 0.5, 0.5 ];

	/** Writes chroma..focus into the composite uniform (offsets in floats) and returns the exposure multiplier. */
	function write( f ) {

		const on = engine.toggles.screenFx, k = on ? Math.max( 0, post.fxIntensity ) : 0;
		const c = env( P.chroma ) * k, r = env( P.radial ) * k;
		if ( P.radial.hasCenter ) uvOf( uv, P.radial.center ); else { uv[ 0 ] = uv[ 1 ] = 0.5; }
		f[ 8 ] = c; f[ 9 ] = r; f[ 10 ] = uv[ 0 ]; f[ 11 ] = uv[ 1 ];

		// a flash is one bright frame and a fast tail
		const fl = env( P.flash ) * Math.max( 0, 1 - P.flash.age / P.flash.dur ) * k, col = P.flash.color;
		f[ 12 ] = col[ 0 ] * fl; f[ 13 ] = col[ 1 ] * fl; f[ 14 ] = col[ 2 ] * fl;
		f[ 15 ] = Math.min( 1, env( P.desat ) ) * Math.min( 1, k );

		// speed lines hold, then thin out; a new drawing every 1/12 s (on twos)
		const lt = P.lines.age / P.lines.dur;
		const lines = lt >= 1 ? 0 : P.lines.amount * ( 1 - Math.max( 0, lt - 0.55 ) / 0.45 ) * Math.min( 1, k );
		drawing = Math.floor( engine.time.real * 12 + 1e-3 ) % 1024;
		if ( P.lines.hasCenter ) uvOf( uv, P.lines.center ); else { uv[ 0 ] = uv[ 1 ] = 0.5; }
		f[ 16 ] = lines; f[ 17 ] = drawing; f[ 18 ] = uv[ 0 ]; f[ 19 ] = uv[ 1 ];

		const n = Math.floor( impact.age * 60 + 0.05 );
		const live = n < impact.frames && k > 0;
		// drawings in order: ink on paper, inverted, two colour. Two-frame hits skip straight to the strong ones.
		let kind = impact.frames === 2 ? [ 1, 0 ][ n ] : [ 0, 1, 0 ][ n ];
		if ( impact.colored ) kind = impact.frames === 2 ? [ 1, 2 ][ n ] : [ 0, 1, 2 ][ n ];
		if ( k < 0.75 && kind === 1 ) kind = 0;            // no inverted flash when effects are turned down
		uvOf( uv, impact.pos );
		f[ 20 ] = live ? Math.min( 1, k ) : 0; f[ 21 ] = kind ?? 0; f[ 22 ] = uv[ 0 ]; f[ 23 ] = uv[ 1 ];
		f[ 24 ] = impact.color[ 0 ]; f[ 25 ] = impact.color[ 1 ]; f[ 26 ] = impact.color[ 2 ]; f[ 27 ] = impact.seed + n * 3;

		f[ 28 ] = on ? focusAmt * Math.min( 1, k ) : 0;
		f[ 29 ] = tmp.copy( focusPos ).sub( engine.camera.position ).dot( proj.setFromMatrixColumn( engine.camera.matrixWorld, 2 ).negate() );
		f[ 30 ] = on ? letter : 0;

		return Math.pow( 2, env( P.expo ) * Math.min( 1, k ) );

	}

	return { fx, update, write };

}
