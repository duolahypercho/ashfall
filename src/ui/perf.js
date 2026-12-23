// Performance overlay (F1) and debug view switcher (F2 / F3). Does nothing at all while hidden.
import { el, put } from './dom.js';

const BUDGET = 10;
const VIEWS = [ 'Final', 'Albedo', 'Normal', 'Roughness / metal', 'Ambient occlusion', 'Shadow', 'GI irradiance', 'Probes', 'Motion vectors', 'Virtual shadow pages', 'Heightfield', 'Parallax depth', 'Emissive' ];

function group( label ) {

	if ( /ssgi/i.test( label ) ) return 'SSGI';
	const k = label.split( /[.\s:/_-]/ )[ 0 ].toLowerCase();
	return { vsm: 'Shadows', shadow: 'Shadows', fog: 'Volumetric', volumetric: 'Volumetric', gi: 'GI', dirt: 'Dirt', particles: 'Particles', energy: 'Energy', lighting: 'Lighting', light: 'Lighting', linearize: 'Lighting', lineardepth: 'Lighting', fighter: 'Fighters', post: 'Post', gbuffer: 'G-buffer', arena: 'Arena', sky: 'Arena', backdrop: 'Backdrop', fx: 'FX meshes', transparent: 'Transparent', distortion: 'Distortion', fighters: 'Fighters', skin: 'Fighters' }[ k ] ?? k;

}

export function createPerf( root, engine ) {

	const box = el( 'div', 'perf', root );
	const head = el( 'div', 'perf-head', box );
	const alone = el( 'div', 'perf-head', box );
	const graph = el( 'canvas', 'perf-graph', box );
	graph.width = 360; graph.height = 56;
	const info = el( 'div', 'perf-info', box );
	const table = el( 'div', 'perf-table', box );
	const label = el( 'div', 'viewlabel', root );
	put.show( box, false );
	put.show( label, false );

	let visible = false, timer = 0, frames = 0, last = performance.now(), view = 0;
	const g2 = graph.getContext( '2d' );

	function draw() {

		const now = performance.now(), fps = frames * 1000 / Math.max( 1, now - last );
		frames = 0; last = now;
		const T = engine.gpu.timer, gpu = engine.perf.gpu || 0;
		head.innerHTML = `<b>${ fps.toFixed( 0 ) }</b> fps <b class="${ gpu > BUDGET ? 'over' : 'ok' }">${ T.supported ? gpu.toFixed( 2 ) : 'n/a' }</b> ms GPU <i>/ ${ BUDGET }</i> <b>${ engine.perf.cpu.toFixed( 2 ) }</b> ms CPU`;
		// the time above includes waiting for other programs and a lowered clock
		const cost = T.supported ? engine.perf.cost : 0;
		put.show( alone, !! cost );
		if ( cost ) alone.innerHTML = `<b class="${ cost > BUDGET ? 'over' : 'ok' }">${ cost.toFixed( 1 ) }</b> ms alone, with the GPU at full speed`;

		const h = graph.height, w = graph.width, H = T.history, n = Math.min( 120, H.length ), max = BUDGET * 1.5;
		g2.clearRect( 0, 0, w, h );
		for ( let i = 0; i < n; i ++ ) {

			const v = H[ H.length - n + i ], bh = Math.min( h, v / max * h );
			g2.fillStyle = v > BUDGET ? '#ff4a3a' : '#54d6ff';
			g2.fillRect( i * 3, h - bh, 2, bh );

		}

		g2.fillStyle = '#ffc24a';
		g2.fillRect( 0, Math.round( h - BUDGET / max * h ), w, 1 );

		const out = engine.gpu.hdr.enabled ? 'HDR' : 'SDR';
		info.textContent = `${ engine.width }×${ engine.height } → ${ engine.outWidth }×${ engine.outHeight }  ${ out }${ engine.gpu.hdr.displayCapable ? ' (display HDR)' : '' }${ engine.quality.autoScale < 1 ? `  auto ${ Math.round( engine.quality.autoScale * 100 ) }%` : '' }`;

		const groups = {};
		for ( const k in T.smooth ) { const g = group( k ); groups[ g ] = ( groups[ g ] || 0 ) + T.smooth[ k ]; }
		let rows = Object.entries( groups ).sort( ( a, b ) => b[ 1 ] - a[ 1 ] ).map( ( [ k, v ] ) => `<span>${ k }</span><em>${ v.toFixed( 2 ) }</em>` ).join( '' );
		let extra = '';
		const stats = ( name, s ) => { if ( s ) extra += `<div>${ name } ${ Object.entries( s ).map( ( [ k, v ] ) => `${ k } ${ typeof v === 'number' ? Math.round( v * 100 ) / 100 : v }` ).join( '  ' ) }</div>`; };
		stats( 'VSM', engine.vsm?.stats );
		stats( 'GI', engine.gi?.stats );
		table.innerHTML = `<div class="perf-grid">${ rows }</div>${ extra }`;

	}

	return {
		set( on ) {

			on = !! on;
			if ( on === visible ) return;
			visible = on;
			put.show( box, on );
			if ( on ) { last = performance.now(); frames = 0; timer = 0.3; draw(); }

		},
		get visible() { return visible; },
		stepView( d ) {

			engine.debugView = ( ( engine.debugView + d ) % VIEWS.length + VIEWS.length ) % VIEWS.length;

		},
		update( dt ) {

			if ( engine.debugView !== view ) {

				view = engine.debugView;
				put.show( label, view !== 0 );
				label.textContent = `VIEW ${ view } · ${ VIEWS[ view ] ?? '?' }   [F2] / [F3]`;

			}

			if ( ! visible ) return;
			frames ++;
			timer -= dt;
			if ( timer <= 0 ) { timer = 0.25; draw(); }

		}
	};

}
