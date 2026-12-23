// Small DOM helpers. All writes that happen during play go through `put`, which skips values that did not change.

export function el( tag, cls = '', parent = null, html ) {

	const n = document.createElement( tag );
	if ( cls ) n.className = cls;
	if ( html !== undefined ) n.innerHTML = html;
	if ( parent ) parent.appendChild( n );
	return n;

}

/** Cached writers: put.text / put.tf (transform) / put.op (opacity) / put.cls. */
export const put = {
	text( n, v ) { if ( n._t !== v ) { n._t = v; n.textContent = v; } },
	html( n, v ) { if ( n._h !== v ) { n._h = v; n.innerHTML = v; } },
	tf( n, v ) { if ( n._tf !== v ) { n._tf = v; n.style.transform = v; } },
	op( n, v ) { const r = v <= 0.004 ? 0 : v >= 0.996 ? 1 : Math.round( v * 200 ) / 200; if ( n._op !== r ) { n._op = r; n.style.opacity = r; } },
	sx( n, v ) { const r = Math.round( Math.max( 0, Math.min( 1, v ) ) * 1000 ) / 1000; if ( n._sx !== r ) { n._sx = r; n.style.transform = `scaleX(${ r })`; } },
	cls( n, name, on ) { const k = '_c_' + name; on = !! on; if ( n[ k ] !== on ) { n[ k ] = on; n.classList.toggle( name, on ); } },
	show( n, on ) { on = !! on; if ( n._shown !== on ) { n._shown = on; n.style.display = on ? '' : 'none'; } }
};

export const clamp01 = ( v ) => ( v < 0 ? 0 : v > 1 ? 1 : v );
export const easeOut = ( t ) => 1 - ( 1 - clamp01( t ) ) ** 3;
export const easeIn = ( t ) => clamp01( t ) ** 3;

/** Overshooting pop used by the combo counter and call-outs: 1.6 -> 0.9 -> 1. */
export function pop( t, from = 1.6 ) {

	if ( t < 0.07 ) return from + ( 0.9 - from ) * easeOut( t / 0.07 );
	if ( t < 0.16 ) return 0.9 + 0.1 * ( ( t - 0.07 ) / 0.09 );
	return 1;

}
