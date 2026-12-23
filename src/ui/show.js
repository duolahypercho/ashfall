// The big set pieces: announcer lettering and the super cut-ins. Both run on a clock fed by update(), so they freeze with the pause menu
// and can be stepped frame by frame in tests.
import { el, put, clamp01, easeOut, easeIn } from './dom.js';
import { FIGHTERS, brush, inkEdge, speedLines } from './art.js';

const ENGLISH = { raikouha: 'RAIKOUHA', gouen: 'GOUEN CANNON', tenrai: 'TENRAI SHINMETSU', jigoku: 'JIGOKU OTOSHI' };
const NUMERALS = [ '一', '二', '三', '四', '五' ];
const F = 1 / 60;

// How each line from the game is lettered.
function style( text, sub ) {

	if ( text.startsWith( 'ROUND' ) ) return { main: text, kanji: `第${ NUMERALS[ ( + text.split( ' ' )[ 1 ] || 1 ) - 1 ] ?? '' }戦`, kind: 'round', dur: 1.15 };
	if ( text === 'FIGHT' ) return { main: 'FIGHT!', kanji: '勝負', kind: 'fight', dur: 0.85 };
	if ( text.endsWith( 'K.O.' ) ) return { main: text, kanji: '一本', kind: 'ko', dur: 1.9 };
	if ( text === 'TIME' || text === 'TIME UP' ) return { main: 'TIME UP', kanji: '時間切れ', kind: 'round', dur: 1.9 };
	if ( text === 'PERFECT' ) return { main: 'PERFECT', kanji: '完勝', kind: 'perfect', dur: 1.6 };
	if ( text.includes( ' VS ' ) ) return { main: 'RAIKEN<em>VS</em>ENMA', kanji: '対決', kind: 'vs', sub, dur: 2.9 };
	if ( text.includes( 'WINS' ) || text === 'DRAW' ) return { main: text, kanji: text === 'DRAW' ? '引分' : '勝者', kind: 'win', sub, winner: text.startsWith( 'ENMA' ) ? 1 : 0, dur: 2.2 };
	return { main: text, kanji: '', kind: 'round', sub, dur: 1.2 };

}

export function createShow( root ) {

	const layer = el( 'div', 'show', root );

	// ---- announcer
	const ann = el( 'div', 'ann', layer );
	const annBrush = el( 'div', 'ann-brush', ann );
	const annBrush2 = el( 'div', 'ann-brush ann-brush2', ann );
	const annBox = el( 'div', 'ann-box', ann );
	const annKanji = el( 'div', 'ann-kanji', annBox );
	const annMain = el( 'div', 'ann-main', annBox );
	const annSub = el( 'div', 'ann-sub', annBox );
	annBrush.innerHTML = brush( '#0b0810', 8, 12 );
	put.show( ann, false );
	let A = null;

	function announce( text, sub = '' ) {

		const s = style( text, sub );
		A = { t: 0, dur: s.dur, kind: s.kind };
		ann.className = 'ann ' + s.kind + ( s.winner !== undefined ? ' w' + s.winner : '' );
		annMain.innerHTML = s.main;
		annKanji.textContent = s.kanji;
		annSub.textContent = s.sub ?? '';
		put.cls( annSub, 'perfect', s.sub === 'PERFECT' );
		annBrush2.innerHTML = brush( s.kind === 'ko' ? '#c9101c' : s.kind === 'win' ? FIGHTERS[ s.winner ].deep : s.kind === 'perfect' || s.kind === 'fight' ? '#e8a11c' : '#c9101c', 17, 9 );
		put.show( ann, true );
		renderAnn();

	}

	function renderAnn() {

		const { t, dur } = A;
		// three frames of anticipation (large, faint, pulling back), a two frame slam past the rest size, hold, cut out
		let s, o, x = 0, bx;
		if ( t < 3 * F ) { s = 2.1 + t / ( 3 * F ) * 0.45; o = 0.25 + t * 6; bx = 0.05; }
		else if ( t < 5 * F ) { s = 0.9; o = 1; bx = 1.12; }
		else if ( t < dur - 0.13 ) { s = 1 + ( 0.04 * ( t / dur ) ) - ( t < 8 * F ? 0.03 : 0 ); o = 1; bx = 1; }
		else { const k = easeIn( ( t - ( dur - 0.13 ) ) / 0.13 ); s = 1 + k * 0.1; x = k * 45; o = 1 - k; bx = 1 + k * 0.4; }

		put.tf( annBox, `translateX(${ x.toFixed( 1 ) }vw) scale(${ s.toFixed( 3 ) })` );
		put.op( annBox, o );
		put.tf( annBrush, `translateX(${ ( x * 1.4 ).toFixed( 1 ) }vw) skewX(-20deg) scale(${ bx.toFixed( 3 ) }, ${ ( t < 3 * F ? 0.15 : 1 ).toFixed( 2 ) })` );
		put.tf( annBrush2, `translateX(${ ( - x * 1.4 ).toFixed( 1 ) }vw) skewX(-20deg) scaleX(${ easeOut( ( t - 3 * F ) / 0.12 ).toFixed( 3 ) })` );
		put.op( annBrush, t < 3 * F ? 0.6 : o * 0.93 );
		put.op( annBrush2, t < 3 * F ? 0 : o );

	}

	// ---- super cut-in
	const cut = el( 'div', 'cut', layer );
	const veil = el( 'div', 'cut-veil', cut );
	const veilLines = el( 'div', 'cut-veil-lines', veil );
	const huge = el( 'div', 'cut-huge', cut );
	const bandTop = el( 'div', 'cut-band cut-top', cut );
	const band = el( 'div', 'cut-band cut-main', cut );
	const bodyOf = ( b, seed ) => {

		el( 'div', 'cut-edge up', b, inkEdge( '#0b0810', seed ) );
		el( 'div', 'cut-edge down', b, inkEdge( '#0b0810', seed + 1 ) );
		const body = el( 'div', 'cut-body', b );
		const lines = el( 'div', 'cut-lines', body );
		return { body, lines };

	};

	const main = bodyOf( band, 2 ), topB = bodyOf( bandTop, 9 );
	const mark = el( 'div', 'cut-mark', main.body );
	const text = el( 'div', 'cut-text', band );
	const who = el( 'div', 'cut-who', text );
	const title = el( 'div', 'cut-title', text );
	const english = el( 'div', 'cut-english', text );
	put.show( cut, false );
	let C = null;

	function cutin( f, name, titleText, tier ) {

		const P = FIGHTERS[ f ], en = ENGLISH[ name ] ?? String( name ).toUpperCase();
		C = { t: 0, f, tier, dur: tier >= 2 ? 1.35 : 0.9 };
		cut.className = `cut p${ f } tier${ tier >= 2 ? 2 : 1 }`;
		title.textContent = titleText;
		english.textContent = en;
		who.textContent = `${ P.name } · ${ tier >= 2 ? 'ULTIMATE ART 奥義' : 'SUPER ART 必殺' }`;
		mark.textContent = P.kanji;
		huge.innerHTML = [ ...titleText ].map( ( c ) => `<span>${ c }</span>` ).join( '' );
		huge.style.setProperty( '--n', titleText.length );
		main.lines.innerHTML = speedLines( P.pale, 3 + f, 40 );
		topB.lines.innerHTML = speedLines( P.pale, 13 + f, 26 );
		veilLines.innerHTML = speedLines( P.pale, 23 + f, 90 );
		put.show( cut, true );
		renderCut( false );

	}

	function renderCut( calm ) {

		const { t, dur, tier, f } = C, dir = f ? - 1 : 1;
		const big = tier >= 2;
		// tier 2 owns the whole screen for a third of a second, then clears the centre
		const bandStart = big ? 0.34 : 0;
		const b = t - bandStart;
		const inK = easeOut( b / 0.1 ), outK = easeIn( ( t - ( dur - 0.14 ) ) / 0.14 );
		const x = dir * ( ( inK - 1 ) * 110 + outK * 115 );
		const sy = Math.max( 0, ( 0.15 + 0.85 * inK ) * ( 1 - outK * 0.7 ) );
		put.tf( band, `rotate(-7deg) translateX(${ x.toFixed( 1 ) }%) scaleY(${ sy.toFixed( 3 ) })` );
		put.op( band, b < 0 ? 0 : 1 - outK * outK );
		put.tf( main.lines, `translateX(${ ( - dir * ( ( t * 160 ) % 45 ) ).toFixed( 1 ) }%)` );
		put.tf( text, `translateX(${ ( dir * ( ( 1 - easeOut( b / 0.16 ) ) * - 22 + b * 3 ) ).toFixed( 2 ) }vw)` );
		if ( big ) {

			put.tf( bandTop, `rotate(-7deg) translateX(${ ( - x ).toFixed( 1 ) }%) scaleY(${ sy.toFixed( 3 ) })` );
			put.op( bandTop, b < 0 ? 0 : 1 - outK );
			put.tf( topB.lines, `translateX(${ ( dir * ( ( t * 130 ) % 45 ) - 45 ).toFixed( 1 ) }%)` );
			const v = t < 0.3 ? 1 : clamp01( 1 - ( t - 0.3 ) / 0.07 );
			put.op( veil, v * ( calm ? 0.55 : 0.94 ) * clamp01( t / 0.04 ) );
			put.tf( veilLines, `translateX(${ ( - dir * ( ( t * 190 ) % 45 ) ).toFixed( 1 ) }%) rotate(-7deg) scale(1.3)` );
			put.op( huge, t < 0.31 ? 1 : clamp01( 1 - ( t - 0.31 ) / 0.05 ) );
			put.tf( huge, `translate(-50%, -50%) rotate(-7deg) scale(${ ( t < 0.08 ? 1.9 - easeOut( t / 0.08 ) * 0.9 : 1 + ( t - 0.08 ) * 0.25 ).toFixed( 3 ) })` );

		} else { put.op( veil, 0 ); put.op( huge, 0 ); put.op( bandTop, 0 ); }

	}

	return {
		announce, cutin,
		clear() { A = null; C = null; put.show( ann, false ); put.show( cut, false ); },
		clearAnnounce() { A = null; put.show( ann, false ); },
		/** Plays only the way out of a cut-in that is still on screen. */
		hurry() { if ( C ) C.t = Math.max( C.t, C.dur - 0.14 ); },
		get cutting() { return C; },
		update( dt, calm ) {

			if ( A ) { A.t += dt; if ( A.t >= A.dur ) { A = null; put.show( ann, false ); } else renderAnn(); }
			if ( C ) { C.t += dt; if ( C.t >= C.dur ) { C = null; put.show( cut, false ); } else renderCut( calm ); }

		}
	};

}
