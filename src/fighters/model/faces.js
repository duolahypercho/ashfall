// Hand-drawn style faces and emblems, painted with vector strokes into textures at load. Six expressions per character in a 3 x 2 atlas.
import * as THREE from 'three/webgpu';

export const EXPRESSIONS = [ 'neutral', 'angry', 'shout', 'hurt', 'smirk', 'closed' ];
const SIZE = 1024, SPAN = 0.22, X0 = - 0.11, Y0 = - 0.05;

const LOOK = {
	raiken: { iris: [ '#0a4fae', '#25b6ff', '#c9f6ff' ], lash: '#141a2c', brow: '#93a4c6', browInk: '#2f3c5e', line: '#7a3a2c', lip: '#a4523f', slit: false, irisR: 0.0086, eyeOpen: 1.0, mark: 'bolt', white: '#f4f3f7', eye: [ 1.16, 1.24 ], base: { tilt: 0.22, brow: 0, up: 0.02 }, browW: 1 },
	enma: { iris: [ '#7a1200', '#ff7a18', '#ffe48a' ], lash: '#1c0a0a', brow: '#7a0f08', browInk: '#240403', line: '#5c241a', lip: '#7c3528', slit: true, irisR: 0.0074, eyeOpen: 0.86, mark: 'oni', white: '#1c0808', eye: [ 1.14, 1.12 ], base: { tilt: 0.62, brow: - 0.0030, up: 0.12 }, browW: 1.75 }
};

// eyelid shapes per expression: how far the upper lid drops, the lower lid rises, the brow tilts and lowers, the mouth
const POSE = {
	neutral: { up: 0, low: 0, tilt: 0.25, brow: 0, mouth: 'line' }, angry: { up: 0.22, low: 0.12, tilt: 0.95, brow: - 0.0045, mouth: 'grit' }, shout: { up: 0.05, low: 0.05, tilt: 1.0, brow: - 0.0035, mouth: 'open' },
	hurt: { up: 0.55, low: 0.40, tilt: - 0.5, brow: 0.001, mouth: 'wince' }, smirk: { up: 0.18, low: 0.10, tilt: 0.55, brow: - 0.001, mouth: 'smirk' }, closed: { up: 1, low: 0, tilt: 0.15, brow: - 0.001, mouth: 'line' }
};

function drawFace( g, look, expression ) {

	const pose = { ...expression, tilt: expression.tilt + look.base.tilt, brow: expression.brow + look.base.brow, up: Math.min( 1, expression.up + look.base.up ) };
	const s = SIZE / SPAN, X = ( x ) => ( x - X0 ) * s, Y = ( y ) => SIZE - ( y - Y0 ) * s, W = ( w ) => w * s;
	const path = ( pts, close ) => { g.beginPath(); g.moveTo( X( pts[ 0 ][ 0 ] ), Y( pts[ 0 ][ 1 ] ) ); for ( const p of pts.slice( 1 ) ) if ( p.length === 2 ) g.lineTo( X( p[ 0 ] ), Y( p[ 1 ] ) ); else if ( p.length === 4 ) g.quadraticCurveTo( X( p[ 0 ] ), Y( p[ 1 ] ), X( p[ 2 ] ), Y( p[ 3 ] ) ); else g.bezierCurveTo( X( p[ 0 ] ), Y( p[ 1 ] ), X( p[ 2 ] ), Y( p[ 3 ] ), X( p[ 4 ] ), Y( p[ 5 ] ) ); if ( close ) g.closePath(); };
	const fill = ( c ) => { g.fillStyle = c; g.fill(); }, stroke = ( c, w ) => { g.strokeStyle = c; g.lineWidth = W( w ); g.lineCap = 'round'; g.lineJoin = 'round'; g.stroke(); };

	for ( const m of [ 1, - 1 ] ) {

		const o = look.eyeOpen, q = ( x, y ) => [ x * m, y ], F = ( ...a ) => a.map( ( v, i ) => i % 2 ? v : v * m );
		const top = 0.0835 * 1, bot = 0.0640, mid = 0.0725, up = mid + ( top - mid ) * o * ( 1 - pose.up * 1.25 ), low = bot + ( mid - bot ) * ( pose.low + ( 1 - o ) );
		const inner = [ 0.0140, 0.0695 ], outer = [ 0.0520, 0.0755 - pose.up * 0.004 ];
		const lid = [ F( 0.0215, up + 0.0005, 0.0400, up + 0.0035, ...outer ) ], under = [ F( 0.0430, low - 0.0010, 0.0240, low - 0.0012, ...inner ) ];

		const ex = X( 0.0325 * m ), ey = Y( 0.0715 ); g.save(); g.translate( ex, ey ); g.scale( ...look.eye ); g.translate( - ex, - ey );
		// warm shade around the eye, then the white, then the iris clipped to the lids
		path( [ q( ...inner ), ...lid, ...under ], true ); g.save(); g.shadowColor = 'rgba(120,45,40,.55)'; g.shadowBlur = W( 0.006 ); fill( 'rgba(150,70,60,.6)' ); g.restore();
		if ( pose.up < 0.95 ) {

			g.save(); path( [ q( ...inner ), ...lid, ...under ], true ); fill( look.white ); g.clip();
			const cx = X( 0.0322 * m ), cy = Y( 0.0733 ), rx = W( look.irisR ), ry = W( look.irisR * 1.22 );
			const gr = g.createLinearGradient( 0, cy - ry, 0, cy + ry ); look.iris.forEach( ( c, i ) => gr.addColorStop( i / 2, c ) );
			g.beginPath(); g.ellipse( cx, cy, rx, ry, 0, 0, 7 ); fill( gr ); stroke( look.lash, 0.0011 );
			g.beginPath(); if ( look.slit ) g.ellipse( cx, cy, rx * 0.20, ry * 0.78, 0, 0, 7 ); else g.ellipse( cx, cy + ry * 0.04, rx * 0.42, ry * 0.46, 0, 0, 7 ); fill( '#050812' );
			g.beginPath(); g.ellipse( cx, cy + ry * 0.62, rx * 0.62, ry * 0.26, 0, 0, 7 ); fill( 'rgba(255,255,255,.35)' );
			g.beginPath(); g.ellipse( cx - rx * 0.36, cy - ry * 0.40, rx * 0.30, ry * 0.26, 0, 0, 7 ); fill( '#ffffff' );
			g.beginPath(); g.ellipse( cx + rx * 0.40, cy + ry * 0.36, rx * 0.13, ry * 0.12, 0, 0, 7 ); fill( 'rgba(255,255,255,.9)' );
			path( [ q( ...inner ), ...lid, F( 0.052, up + 0.012 ), F( 0.014, up + 0.012 ) ].slice( 0, 2 ) ); g.save(); g.translate( 0, W( 0.0022 ) ); stroke( 'rgba(40,40,80,.38)', 0.0050 ); g.restore(); // shadow of the lid
			g.restore();

		}

		// upper lash: thick, tapered, with a wing. Lower lash: thin, only the outer half
		path( [ q( 0.0122, 0.0672 ), F( 0.0200, up + 0.0032, 0.0400, up + 0.0062, 0.0560, 0.0800 - pose.up * 0.005 ), F( 0.0535, 0.0742 - pose.up * 0.004 ), F( 0.0410, up + 0.0018, 0.0225, up - 0.0010, 0.0122, 0.0672 ) ], true ); fill( look.lash );
		path( [ q( 0.0505, 0.0742 - pose.up * 0.004 ), F( 0.0440, low - 0.0006, 0.0330, low - 0.0012 ) ] ); stroke( look.lash, 0.0011 );
		path( [ q( 0.0190, up + 0.0070 ), F( 0.0330, up + 0.0108, 0.0480, up + 0.0072 ) ] ); stroke( 'rgba(130,60,50,.55)', 0.0009 ); // crease

		g.restore();

		// brow: one sharp blade
		const b = pose.brow + 0.0042, t = pose.tilt * 0.0075;
		path( [ q( 0.0095, 0.0955 + b - t ), F( 0.0290, 0.1035 + b - t * 0.2, 0.0585, 0.0965 + b + t * 0.55 ), F( 0.0330, 0.1035 + 0.0050 * look.browW + b + t * 0.1, 0.0100, 0.0955 + 0.0070 * look.browW + b - t ) ], true ); fill( look.brow ); stroke( look.browInk, 0.0010 );
		if ( look.mark === 'oni' ) { path( [ q( 0.0048, 0.0930 + b - t ), F( 0.0030, 0.1000 + b - t, 0.0052, 0.1065 + b - t ) ] ); stroke( look.line, 0.0011 ); } // furrow

	}

	// nose: a short shade under the tip and one stroke on the shaded side
	path( [ [ - 0.0052, 0.0452 ], [ 0, 0.0428, 0.0050, 0.0455 ] ] ); stroke( look.line, 0.0012 );
	path( [ [ 0.0060, 0.0480 ], [ 0.0085, 0.0510, 0.0062, 0.0560 ] ] ); stroke( 'rgba(130,60,45,.55)', 0.0010 );

	const lip = ( pts, w = 0.0015 ) => { path( pts ); stroke( look.line, w ); };
	if ( pose.mouth === 'line' && look.mark === 'oni' ) { // grim mouth, tusks showing

		lip( [ [ - 0.0225, 0.0128 ], [ - 0.012, 0.0185, 0.0, 0.0172 ], [ 0.012, 0.0185, 0.0225, 0.0128 ] ], 0.0019 );
		for ( const x of [ - 0.0135, 0.0135 ] ) { path( [ [ x - 0.0026, 0.0166 ], [ x + 0.0026, 0.0166 ], [ x + Math.sign( x ) * 0.0010, 0.0262 ] ], true ); fill( '#fffaf0' ); stroke( look.line, 0.0008 ); }
		path( [ [ - 0.0080, 0.0070 ], [ 0, 0.0050, 0.0080, 0.0070 ] ] ); stroke( 'rgba(90,35,25,.6)', 0.0013 );

	} else if ( pose.mouth === 'line' ) { lip( [ [ - 0.0175, 0.0168 ], [ - 0.004, 0.0148, 0.0, 0.0158 ], [ 0.006, 0.0148, 0.0170, 0.0172 ] ] ); path( [ [ - 0.0065, 0.0078 ], [ 0, 0.0066, 0.0065, 0.0078 ] ] ); stroke( 'rgba(130,60,45,.45)', 0.0011 ); }
	else if ( pose.mouth === 'smirk' ) { lip( [ [ - 0.0170, 0.0150 ], [ 0.002, 0.0125, 0.0215, 0.0215 ] ], 0.0017 ); path( [ [ 0.0235, 0.0245 ], [ 0.0262, 0.0205, 0.0240, 0.0165 ] ] ); stroke( 'rgba(130,60,45,.6)', 0.0011 ); }
	else {

		const open = pose.mouth === 'open', h = open ? 0.0215 : 0.0092, w = open ? 0.0190 : 0.0205, yT = open ? 0.0235 : 0.0195;
		const shape = pose.mouth === 'wince' ? [ [ - w, yT - 0.004 ], [ - 0.006, yT + 0.004, 0.004, yT - 0.001 ], [ 0.012, yT - 0.003, w * 0.9, yT + 0.002 ], [ w * 0.8, yT - h, 0.0, yT - h ], [ - w * 0.8, yT - h, - w, yT - 0.004 ] ] : [ [ - w, yT ], [ 0, yT + 0.0035, w, yT ], [ w * 0.92, yT - h * 1.05, 0, yT - h ], [ - w * 0.92, yT - h * 1.05, - w, yT ] ];
		path( shape, true ); fill( '#3a0b10' ); g.save(); g.clip();
		const teeth = open ? 0.0052 : h; g.beginPath(); g.rect( X( - w ), Y( yT + 0.004 ), W( w * 2 ), W( teeth + 0.004 ) ); fill( '#f6f1ea' );
		if ( open ) { g.beginPath(); g.ellipse( X( 0 ), Y( yT - h * 0.98 ), W( 0.0115 ), W( 0.0075 ), 0, 0, 7 ); fill( '#b8423e' ); } else for ( const x of [ - 0.012, - 0.006, 0, 0.006, 0.012 ] ) { path( [ [ x, yT + 0.004 ], [ x, yT - h ] ] ); stroke( 'rgba(90,50,50,.35)', 0.0007 ); }
		if ( look.mark === 'oni' ) for ( const x of [ - 0.0105, 0.0105 ] ) { path( [ [ x - 0.0024, yT + 0.002 ], [ x + 0.0024, yT + 0.002 ], [ x, yT - 0.0095 ] ], true ); fill( '#ffffff' ); }
		g.restore(); path( shape, true ); stroke( look.line, 0.0016 );

	}

	if ( look.mark === 'bolt' ) { path( [ [ 0.0560, 0.0560 ], [ 0.0480, 0.0420 ], [ 0.0525, 0.0425 ], [ 0.0455, 0.0290 ], [ 0.0590, 0.0465 ], [ 0.0535, 0.0465 ] ], true ); fill( '#1fb4ff' ); } // small lightning mark on the cheek
	else for ( const m of [ 1, - 1 ] ) { path( [ [ 0.0180 * m, 0.0590 ], [ 0.0260 * m, 0.0420, 0.0300 * m, 0.0220 ], [ 0.0340 * m, 0.0430, 0.0300 * m, 0.0585 ] ], true ); fill( '#c3160e' ); path( [ [ 0.0395 * m, 0.0600 ], [ 0.0470 * m, 0.0480, 0.0480 * m, 0.0330 ], [ 0.0525 * m, 0.0490, 0.0500 * m, 0.0620 ] ], true ); fill( '#c3160e' ); }

}

const canvasTexture = ( c ) => { const t = new THREE.CanvasTexture( c ); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 8; t.generateMipmaps = true; t.minFilter = THREE.LinearMipmapLinearFilter; return t; };

/** Atlas cell of an expression: uv = (local uv + cell) / (3, 2). */
export const faceCell = ( name ) => { const i = Math.max( 0, EXPRESSIONS.indexOf( name ) ); return [ i % 3, 1 - Math.floor( i / 3 ) ]; };

export function paintFaces( id ) {

	const c = document.createElement( 'canvas' ); c.width = SIZE * 3; c.height = SIZE * 2;
	const g = c.getContext( '2d' );
	EXPRESSIONS.forEach( ( n, i ) => { g.save(); g.translate( ( i % 3 ) * SIZE, Math.floor( i / 3 ) * SIZE ); g.beginPath(); g.rect( 0, 0, SIZE, SIZE ); g.clip(); drawFace( g, LOOK[ id ], POSE[ n ] ); g.restore(); } );
	return canvasTexture( c );

}

/** Back emblem: a brush-written character in a broken ring. */
export function paintEmblem( id ) {

	const c = document.createElement( 'canvas' ); c.width = c.height = 1024;
	const g = c.getContext( '2d' ), col = id === 'raiken' ? '#e6edf8' : '#e8a728';
	g.translate( 512, 512 ); g.strokeStyle = col; g.lineCap = 'round';
	for ( let i = 0; i < 26; i ++ ) { g.globalAlpha = 0.5 + 0.5 * Math.abs( Math.sin( i * 1.7 ) ); g.lineWidth = 7 + 6 * Math.sin( i * 2.1 ) ** 2; g.beginPath(); g.arc( 0, 0, 424 + ( i - 13 ) * 2.6, 0.35 + i * 0.012, Math.PI * 2 - 0.28 - ( i % 7 ) * 0.03 ); g.stroke(); }
	g.globalAlpha = 1; g.fillStyle = col; g.textAlign = 'center'; g.textBaseline = 'middle';
	g.font = '900 600px "Hiragino Mincho ProN", "Yu Mincho", "Noto Serif CJK JP", serif';
	g.fillText( id === 'raiken' ? '雷' : '鬼', 0, 24 );
	return canvasTexture( c );

}
