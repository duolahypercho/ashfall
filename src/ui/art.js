// Procedural vector art: fighter crests, ink brush strokes, speed lines.

export const FIGHTERS = [
	{ name: 'RAIKEN', title: 'STORM FIST', kanji: '雷', main: '#2fa8ff', deep: '#0a3fae', pale: '#c9f1ff' },
	{ name: 'ENMA', title: 'CRIMSON ONI', kanji: '鬼', main: '#ff3a2a', deep: '#8e0c16', pale: '#ffd98a' }
];

export const INK = '#0b0810';

function rng( seed ) {

	let s = seed >>> 0 || 1;
	return () => { s ^= s << 13; s >>>= 0; s ^= s >> 17; s ^= s << 5; s >>>= 0; return s / 4294967296; };

}

let serial = 0;
// ids must be unique per copy: a gradient or clip path defined inside a hidden copy does not paint
const crestShell = ( id, a, b, trim, inner ) => ( serial ++, id += "-" + serial, `<svg viewBox="0 0 120 120" class="crest-svg">
<defs><linearGradient id="${ id }" x1="0" y1="0" x2="0.35" y2="1"><stop offset="0" stop-color="${ a }"/><stop offset="1" stop-color="${ b }"/></linearGradient>
<clipPath id="${ id }c"><path d="M30 6H116L90 114H4Z"/></clipPath></defs>
<path d="M30 6H116L90 114H4Z" fill="url(#${ id })"/>
<g clip-path="url(#${ id }c)">${ inner }</g>
<path d="M30 6H116L90 114H4Z" fill="none" stroke="${ INK }" stroke-width="7" stroke-linejoin="miter"/>
<path d="M33 11H110L87 109H10Z" fill="none" stroke="${ trim }" stroke-width="1.6"/>
</svg>` );

export function crest( i ) {

	if ( i === 0 ) {

		// thunder drum ring with a bolt struck through it
		let drums = '';
		for ( let k = 0; k < 8; k ++ ) {

			const a = k / 8 * Math.PI * 2 + 0.2, x = 60 + Math.cos( a ) * 39, y = 60 + Math.sin( a ) * 39;
			drums += `<circle cx="${ x.toFixed( 1 ) }" cy="${ y.toFixed( 1 ) }" r="7.5" fill="${ INK }"/><circle cx="${ x.toFixed( 1 ) }" cy="${ y.toFixed( 1 ) }" r="3" fill="#8fdcff"/>`;

		}

		return crestShell( 'cr0', '#1d7fe8', '#071a55', '#9fe4ff', `<circle cx="60" cy="60" r="39" fill="none" stroke="${ INK }" stroke-width="3"/>${ drums }
<path d="M74 4 33 66H56L40 118 91 48H66L88 4Z" fill="#f2fdff" stroke="${ INK }" stroke-width="5" stroke-linejoin="miter"/>
<path d="M76 9 42 61H62L52 98 82 52H59L80 9Z" fill="#aee9ff"/>` );

	}

	// oni mask: horns, brow, slit eyes, fangs
	return crestShell( 'cr1', '#d1202a', '#3a040c', '#ffc34d', `
<path d="M40 44C24 38 18 22 22 6C30 22 40 28 52 33Z M80 44C96 38 102 22 98 6C90 22 80 28 68 33Z" fill="#ffd36a" stroke="${ INK }" stroke-width="4"/>
<path d="M30 38 60 30 90 38 94 66 80 96 60 108 40 96 26 66Z" fill="#160a10" stroke="${ INK }" stroke-width="4"/>
<path d="M33 42 60 36 87 42 90 52 66 58 60 50 54 58 30 52Z" fill="#b3131f"/>
<path d="M36 57 55 63 50 70 39 66Z M84 57 65 63 70 70 81 66Z" fill="#ffe07a"/>
<path d="M40 80 60 76 80 80 74 94 60 98 46 94Z" fill="#b3131f"/>
<path d="M43 80 49 80 47 92Z M77 80 71 80 73 92Z M53 79 58 78 56 86Z M67 79 62 78 64 86Z M50 96 53 87 57 96Z M70 96 67 87 63 96Z" fill="#fff3d6"/>
<path d="M56 62 60 56 64 62 62 74 58 74Z" fill="#ffc34d"/>` );

}

/** A ragged ink brush stroke filling a 1000x200 box. Stretched with preserveAspectRatio="none". */
export function brush( color = INK, seed = 3, streaks = 7 ) {

	const r = rng( seed * 7919 );
	const top = [], bottom = [], N = 34;
	for ( let i = 0; i <= N; i ++ ) {

		const t = i / N, x = 40 + t * 920;
		const swell = Math.min( 1, t * 7 ) * ( 1 - Math.max( 0, t - 0.72 ) * 2.2 );
		top.push( `${ ( x + 26 ).toFixed( 0 ) } ${ ( 100 - 62 * swell - r() * 17 ).toFixed( 0 ) }` );
		bottom.unshift( `${ ( x - 26 ).toFixed( 0 ) } ${ ( 100 + 58 * swell + r() * 19 ).toFixed( 0 ) }` );

	}

	let extra = '';
	for ( let i = 0; i < streaks; i ++ ) {

		// dry bristle trails off both ends
		const right = i % 3 !== 0, y = 30 + r() * 140, len = 90 + r() * 260, x = right ? 1000 - len - r() * 30 : r() * 40, h = 2 + r() * 8;
		extra += `<path d="M${ x.toFixed( 0 ) } ${ y.toFixed( 0 ) }l${ len.toFixed( 0 ) } ${ ( - h ).toFixed( 0 ) }l${ ( - len * 0.2 ).toFixed( 0 ) } ${ ( h * 1.7 ).toFixed( 0 ) }Z"/>`;

	}

	return `<svg class="brush" viewBox="0 0 1000 200" preserveAspectRatio="none" fill="${ color }"><path d="M${ top.join( 'L' ) }L${ bottom.join( 'L' ) }Z"/>${ extra }</svg>`;

}

/** Jagged ink edge, 1000x40, solid below the teeth. Flip with CSS for the other side. */
export function inkEdge( color, seed = 5 ) {

	const r = rng( seed * 104729 );
	let d = 'M0 40';
	for ( let x = 0; x <= 1000; x += 12 ) d += `L${ x } ${ ( 8 + r() * 26 ).toFixed( 0 ) }L${ x + 6 } ${ ( r() * r() * 30 ).toFixed( 0 ) }`;
	return `<svg class="edge" viewBox="0 0 1000 40" preserveAspectRatio="none" fill="${ color }"><path d="${ d }L1000 40Z"/></svg>`;

}

/** Tapered horizontal speed lines over a 2000x600 sheet; the sheet is translated to animate. */
export function speedLines( color, seed = 11, n = 46 ) {

	const r = rng( seed * 31337 );
	let p = '';
	for ( let i = 0; i < n; i ++ ) {

		const y = r() * 600, len = 160 + r() * 700, x = r() * ( 2000 - len ), h = 1 + r() * r() * 9;
		p += `M${ x.toFixed( 0 ) } ${ y.toFixed( 0 ) }l${ len.toFixed( 0 ) } ${ ( - h / 2 ).toFixed( 1 ) }l0 ${ h.toFixed( 1 ) }Z`;

	}

	return `<svg class="lines" viewBox="0 0 2000 600" preserveAspectRatio="none" fill="${ color }"><path d="${ p }"/></svg>`;

}
