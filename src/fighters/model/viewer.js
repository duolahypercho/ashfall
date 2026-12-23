// ?model : character turntable for look development. G.turn(name, { who, views, framing }) renders several angles into one image.
import * as THREE from 'three/webgpu';

const FRAMING = { body: [ 0, 0.98, 4.1, 30 ], bust: [ 0, 1.52, 1.55, 28 ], face: [ 0, 1.66, 0.82, 26 ], legs: [ 0, 0.45, 2.0, 30 ], torso: [ 0, 1.25, 1.7, 30 ], hand: [ 0.68, 1.12, 0.75, 26 ] };

export function install( engine, fighters ) {

	let shot = { who: 0, yaw: 0, frame: 'body', dist: 1, ex: 'neutral' };
	fighters.shot = shot;
	const base = fighters.update.bind( fighters );
	fighters.update = ( dt ) => {

		fighters.views.forEach( ( v, i ) => { v.setVisible( i === shot.who ); v.root.position.set( i === shot.who ? 0 : 40, 0, 0 ); v.facing = shot.facing ?? 1; v.anim.yaw = 0; v.setExpression( shot.ex ); } );
		base( dt );
		const [ x, y, d, fov ] = FRAMING[ shot.frame ], a = shot.yaw * Math.PI / 180, cam = engine.camera, s = fighters.views[ shot.who ].sk.scale;
		const t = new THREE.Vector3( x * s, y * s, 0 ), e = ( shot.pitch ?? 6 ) * Math.PI / 180;
		cam.fov = fov; cam.position.set( t.x + Math.sin( a ) * Math.cos( e ) * d * s, t.y + Math.sin( e ) * d * s, t.z + Math.cos( a ) * Math.cos( e ) * d * s ); cam.lookAt( t );

	};

	const wait = () => new Promise( ( r ) => { const f = () => ( window.G ? r( window.G ) : setTimeout( f, 20 ) ); f(); } );
	wait().then( ( G ) => {

		G.turn = async ( name, { who = 0, frame = 'body', yaws = [ 0, 35, 90, 145, 180, 270 ], cols = 6, width = 2400, crop = null, ex = [ 'neutral' ], pitch = 6, settle = 8 } = {} ) => {

			const list = ex.length > 1 ? ex.map( ( e ) => [ yaws[ 0 ], e ] ) : yaws.map( ( y ) => [ y, ex[ 0 ] ] ), c = engine.gpu.canvas;
			const ar = crop ?? ( frame === 'body' ? 0.5 : 0.9 ), cw = Math.floor( width / Math.min( cols, list.length ) ), ch = Math.round( cw / ar ), rows = Math.ceil( list.length / cols );
			const o = document.createElement( 'canvas' ); o.width = cw * Math.min( cols, list.length ); o.height = ch * rows; const g = o.getContext( '2d' ); g.imageSmoothingQuality = 'high';
			for ( let i = 0; i < list.length; i ++ ) {

				Object.assign( shot, { who, frame, yaw: list[ i ][ 0 ], ex: list[ i ][ 1 ], pitch } );
				await G.step( settle );
				engine.frame( 1 / 60, ( dt ) => { engine.time.dt = dt; engine.time.game += dt; fighters.update( dt ); engine.ctx.post.update?.( dt ); } );
				const sw = c.height * ar; g.drawImage( c, ( c.width - sw ) / 2, 0, sw, c.height, ( i % cols ) * cw, Math.floor( i / cols ) * ch, cw, ch );

			}

			const blob = await new Promise( ( r ) => o.toBlob( r, 'image/png' ) );
			return ( await ( await fetch( '/__snap?name=' + encodeURIComponent( name ), { method: 'POST', body: blob } ) ).json() ).file;

		};

	} );

}
