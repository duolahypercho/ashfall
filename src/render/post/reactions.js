// Which gameplay moments get which piece of screen language. Restraint on purpose: light hits stay clean.
import * as THREE from 'three/webgpu';
import { ENERGY } from '../../core/palette.js';

export function installReactions( engine, ctx, fx ) {

	const ev = engine.events, a = new THREE.Vector3(), b = new THREE.Vector3();

	// chest of a fighter, with a fallback for load orders where fighters do not exist yet
	const chest = ( f, out = a ) => {

		const v = ctx.fighters?.views?.[ f ];
		return v ? out.copy( v.root.position ).setY( v.root.position.y + 1.2 ) : out.set( f ? 2 : - 2, 1.2, 0 );

	};

	ev.on( 'hit', ( h ) => {

		const p = h.power ?? 0.2;
		fx.chroma( 0.15 + p * 0.85, 0.1 + p * 0.14 );
		if ( p >= 0.35 ) fx.radialBlur( p * 0.55, 0.09 + p * 0.1, h.pos );
		if ( p >= 0.55 ) {

			// supers are drawn in the attacker's colour
			fx.impactFrame( { pos: h.pos, dir: h.dir, power: p, style: p >= 0.75 || h.counter ? h.attacker : 'mono' } );
			fx.speedLines( 0.35 + p * 0.45, 0.14 + p * 0.22, h.pos );
			fx.exposureKick( p * 0.35, 0.18 );

		}

		if ( h.launch && p >= 0.55 ) fx.speedLines( 0.8, 0.35, h.pos );

	} );

	ev.on( 'block', ( h ) => {

		fx.chroma( 0.2 + ( h.power ?? 0.3 ) * 0.3, 0.14 );
		if ( h.power >= 0.5 ) fx.radialBlur( 0.25, 0.1, h.pos );

	} );

	ev.on( 'clash', ( { pos, power = 0.8, hold } ) => {

		if ( hold ) { fx.chroma( 0.35, 0.14 ); fx.radialBlur( 0.2, 0.12, pos ); return; }
		fx.impactFrame( { pos, power, style: 'mono' } );
		fx.flash( [ 1.0, 0.85, 0.65 ], 0.5 * power, 0.12 );
		fx.chroma( power, 0.25 );
		fx.radialBlur( power * 0.6, 0.2, pos );
		fx.speedLines( power * 0.8, 0.35, pos );

	} );

	ev.on( 'super:start', ( { f } ) => {

		const p = chest( f );
		fx.letterbox( true );
		fx.desaturate( 0.6, 0.9 );
		fx.speedLines( 0.75, 0.75, p );
		fx.focus( p, 1 );
		fx.exposureKick( - 0.8, 0.7 );
		fx.chroma( 0.5, 0.3 );

	} );

	ev.on( 'super:beat', ( { f, beat, pos } ) => {

		const p = b.copy( pos ?? chest( f ) ); p.y += 1.1;
		if ( beat === 'slam' || beat === 'finish' ) {

			fx.radialBlur( 0.9, 0.25, p );
			fx.speedLines( 0.7, 0.3, p );
			fx.exposureKick( 0.3, 0.25 );

		} else {

			fx.speedLines( 0.5, 0.25, p );
			fx.radialBlur( 0.4, 0.18, p );

		}

		fx.focus( p, beat === 'slam' || beat === 'finish' ? 0 : 0.7 );

	} );

	ev.on( 'super:end', () => { fx.letterbox( false ); fx.focus( null, 0 ); } );

	ev.on( 'beam:start', ( { b: beam } ) => {

		const c = ENERGY[ beam.f ].hot;
		fx.focus( null, 0 );
		fx.flash( c, 0.5, 0.15 );
		fx.radialBlur( 1, 0.4, beam.origin );
		fx.chroma( 1, 0.45 );
		fx.speedLines( 0.55, 0.22, beam.origin );
		fx.exposureKick( 0.25, 0.2 );

	} );

	ev.on( 'powerup', ( { f, pos } ) => {

		const p = b.copy( pos ?? chest( f ) ); p.y += 1.1;
		fx.flash( ENERGY[ f ].main, 0.3, 0.16 );
		fx.radialBlur( 0.8, 0.35, p );
		fx.chroma( 0.8, 0.4 );
		fx.speedLines( 0.85, 0.6, p );
		fx.exposureKick( 0.45, 0.4 );

	} );

	ev.on( 'round:end', ( { winner, ko } ) => {

		fx.letterbox( false ); fx.focus( null, 0 );
		if ( ko ) {

			fx.impactFrame( { pos: chest( 1 - winner ), power: 0.9, style: winner === 0 || winner === 1 ? winner : 'mono' } );
			fx.desaturate( 0.7, 1.8 );
			fx.chroma( 0.6, 0.5 );

		}

	} );

	ev.on( 'slowmo', ( { ms = 400 } ) => { fx.desaturate( 0.3, ms / 1000 ); fx.chroma( 0.35, 0.35 ); } );

	ev.on( 'round:start', () => fx.reset() );
	ev.on( 'match:reset', () => fx.reset() );
	// every temporal pass, not only ours, has to drop its history on a cut
	ev.on( 'camera:cut', () => { engine.resetHistory = true; } );

}
