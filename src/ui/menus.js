// Menus: title, mode select, difficulty, pause, move list, settings, HDR calibration, result.
// One navigation model for keyboard, mouse and gamepad: a flat list of items, up/down moves, left/right adjusts, confirm, back.
import { el, put } from './dom.js';
import { FIGHTERS, crest, brush } from './art.js';
import { TOGGLE_LABELS, DIFFICULTIES } from './settings.js';

const keycap = ( s ) => `<kbd>${ s }</kbd>`;
const hint = ( keys, label ) => `<span>${ keys.map( keycap ).join( '' ) }${ label }</span>`;

export function createMenus( root, engine, ctx, S ) {

	const layer = el( 'div', 'menus', root );
	const ev = engine.events;
	let screen = null, items = [], focus = 0, stack = [], refresh = [], tab = null;
	const pad = { held: new Set(), now: new Set(), repeat: 0 };
	const game = () => ctx.game;

	// ---- framework ------------------------------------------------------------------------------

	function setFocus( i, sound = true ) {

		if ( ! items.length ) return;
		i = ( i + items.length ) % items.length;
		if ( sound && i !== focus ) ev.emit( 'ui:move', {} );
		items[ focus ]?.el.classList.remove( 'focus' );
		focus = i;
		const n = items[ i ].el;
		n.classList.add( 'focus' );
		n.scrollIntoView?.( { block: 'nearest' } );

	}

	function addItem( parent, spec ) {

		const n = el( 'button', 'item ' + ( spec.cls ?? '' ), parent );
		n.type = 'button';
		n.tabIndex = - 1;
		const it = { el: n, ...spec };
		const index = items.push( it ) - 1;
		el( 'span', 'item-label', n, spec.label );
		if ( spec.note ) el( 'span', 'item-note', n, spec.note );

		if ( spec.options ) {

			// choice: < value >
			const box = el( 'span', 'item-value choice', n );
			const left = el( 'i', '', box, '‹' ), val = el( 'b', '', box ), right = el( 'i', '', box, '›' );
			const show = () => put.text( val, spec.options[ spec.get() ] ?? '' );
			it.adjust = ( d ) => { const k = spec.options.length; spec.set( ( spec.get() + d + k ) % k ); show(); refreshAll(); ev.emit( 'ui:move', {} ); };
			it.act = () => it.adjust( 1 );
			left.onclick = ( e ) => { e.stopPropagation(); setFocus( index ); it.adjust( - 1 ); };
			right.onclick = ( e ) => { e.stopPropagation(); setFocus( index ); it.adjust( 1 ); };
			refresh.push( show );

		} else if ( spec.range ) {

			const [ min, max, step ] = spec.range;
			const box = el( 'span', 'item-value slider', n );
			const track = el( 'span', 'track', box ), fill = el( 'span', 'track-fill', track ), val = el( 'b', '', box );
			const show = () => { const v = spec.get(); put.sx( fill, ( v - min ) / ( max - min ) ); put.text( val, spec.format( v ) ); };
			const setv = ( v ) => { spec.set( Math.round( Math.max( min, Math.min( max, v ) ) / step ) * step ); show(); refreshAll(); };
			it.adjust = ( d ) => { setv( spec.get() + d * step ); ev.emit( 'ui:move', {} ); };
			const drag = ( e ) => { const r = track.getBoundingClientRect(); setv( min + ( e.clientX - r.left ) / r.width * ( max - min ) ); };
			track.onpointerdown = ( e ) => { e.stopPropagation(); setFocus( index ); track.setPointerCapture( e.pointerId ); drag( e ); track.onpointermove = drag; };
			track.onpointerup = () => { track.onpointermove = null; };
			refresh.push( show );

		} else if ( spec.check ) {

			const box = el( 'span', 'item-value check', n );
			const val = el( 'b', '', box );
			const show = () => { const on = spec.get(); put.cls( box, 'on', on ); put.text( val, on ? 'ON' : 'OFF' ); };
			it.adjust = it.act = () => { spec.set( ! spec.get() ); show(); refreshAll(); ev.emit( 'ui:confirm', {} ); };
			refresh.push( show );

		}

		n.onpointerenter = () => setFocus( index );
		n.onclick = () => { setFocus( index, false ); confirm(); };
		return n;

	}

	const refreshAll = () => { for ( const fn of refresh ) fn(); };

	function confirm() {

		const it = items[ focus ];
		if ( ! it ) return;
		if ( it.adjust ) return it.act?.();
		ev.emit( 'ui:confirm', {} );
		it.act?.();

	}

	function hints( parent, extra = '' ) {

		el( 'div', 'hints', parent, `${ hint( [ '↑', '↓' ], 'Select' ) }${ extra }${ hint( [ 'Enter' ], 'Confirm' ) }${ hint( [ 'Esc' ], 'Back' ) }<span class="pad-hint">Gamepad: <kbd>A</kbd>Confirm <kbd>B</kbd>Back</span>` );

	}

	function open( name, { push = true, keepFocus = 0 } = {} ) {

		if ( screen === 'calibrate' && name !== 'calibrate' ) setPattern( 0 );
		if ( push && screen && screen !== name ) stack.push( { name: screen, focus } );
		screen = name;
		items = []; refresh = []; focus = 0;
		layer.textContent = '';
		layer.className = 'menus on menu-' + name;
		const wrap = el( 'div', 'screen', layer );
		SCREENS[ name ]( wrap );
		refreshAll();
		setFocus( Math.min( keepFocus, items.length - 1 ), false );
		// whatever is held right now (Start, A) belongs to the game, not to this menu
		pollPad( pad.held );

	}

	function close() {

		if ( ! screen ) return;
		if ( screen === 'calibrate' ) setPattern( 0 );
		screen = null; stack = []; items = []; refresh = [];
		layer.textContent = '';
		layer.className = 'menus';

	}

	function back() {

		const prev = stack.pop();
		if ( prev ) { ev.emit( 'ui:move', {} ); open( prev.name, { push: false, keepFocus: prev.focus } ); return; }
		if ( screen === 'pause' ) { ev.emit( 'ui:confirm', {} ); resume(); }
		else if ( screen === 'modes' ) { ev.emit( 'ui:move', {} ); open( 'title', { push: false } ); }

	}

	// ---- game actions ---------------------------------------------------------------------------

	const resume = () => { game().pause?.( false ); close(); };

	function start( mode ) {

		const g = game();
		close();
		g.setMode?.( mode );
		g.setDifficulty?.( S.difficulty );
		g.start?.();

	}

	function quit() {

		const g = game();
		close();
		g.pause?.( false );
		if ( g.title ) g.title(); else { g.setMode?.( 'demo' ); g.start?.(); }

	}

	const setPattern = ( v ) => { const p = S.post(); if ( p ) p.testPattern = v; put.cls( root, 'calibrating', v ); };

	// ---- screens --------------------------------------------------------------------------------

	const wordmark = ( parent ) => {

		const w = el( 'div', 'wordmark', parent );
		el( 'div', 'wordmark-brush', w, brush( '#c9101c', 29, 11 ) );
		el( 'h1', '', w, 'ASHFALL' );
		el( 'div', 'wordmark-jp', w, '灰燼ノ拳' );

	};

	const header = ( parent, title, kanji ) => {

		const h = el( 'div', 'header', parent );
		el( 'div', 'header-brush', h, brush( '#c9101c', 41, 8 ) );
		el( 'h2', '', h, title );
		el( 'span', '', h, kanji );

	};

	const SCREENS = {

		title( w ) {

			el( 'div', 'shade-left', w );
			wordmark( w );
			const press = el( 'button', 'press', w, 'PRESS ANY KEY' );
			press.tabIndex = - 1;
			press.onclick = () => { ev.emit( 'ui:confirm', {} ); open( 'modes', { push: false } ); };
			el( 'div', 'title-foot', w, 'RAIKEN 雷 &nbsp;vs&nbsp; 鬼 ENMA' );

		},

		modes( w ) {

			el( 'div', 'shade-left', w );
			wordmark( w );
			const list = el( 'div', 'list big', w );
			addItem( list, { label: 'VS CPU', note: 'You are RAIKEN', act: () => open( 'difficulty' ) } );
			addItem( list, { label: '2P VERSUS', note: 'Keyboard or gamepads', act: () => start( 'versus' ) } );
			addItem( list, { label: 'TRAINING', note: 'Endless health and energy', act: () => start( 'training' ) } );
			addItem( list, { label: 'WATCH DEMO', note: 'CPU against CPU', act: () => start( 'demo' ) } );
			addItem( list, { label: 'MOVE LIST', cls: 'small', act: () => open( 'moves' ) } );
			addItem( list, { label: 'SETTINGS', cls: 'small', act: () => open( 'settings' ) } );
			hints( w );

		},

		difficulty( w ) {

			el( 'div', 'shade-left', w );
			header( w, 'CPU STRENGTH', '難易度' );
			const list = el( 'div', 'list big', w );
			const notes = [ 'Slow to react, rarely guards', 'A fair fight', 'Punishes mistakes', 'No mercy' ];
			DIFFICULTIES.forEach( ( d, i ) => addItem( list, { label: d, note: notes[ i ], act: () => { S.set( 'difficulty', i ); start( 'cpu' ); } } ) );
			setTimeout( () => screen === 'difficulty' && setFocus( S.difficulty, false ) );
			focus = 0;
			hints( w );

		},

		pause( w ) {

			el( 'div', 'shade-left', w );
			header( w, 'PAUSE', '一時停止' );
			const list = el( 'div', 'list big', w );
			addItem( list, { label: 'RESUME', act: resume } );
			addItem( list, { label: 'MOVE LIST', act: () => open( 'moves' ) } );
			addItem( list, { label: 'SETTINGS', act: () => open( 'settings' ) } );
			addItem( list, { label: 'QUIT TO TITLE', act: quit } );
			hints( w );

		},

		moves( w ) {

			const panel = el( 'div', 'panel', w );
			header( panel, 'MOVE LIST', '技表' );
			const tabs = el( 'div', 'tabs', panel );
			const body = el( 'div', 'table-wrap', panel );
			const g = game();
			const names = [ 'RAIKEN', 'ENMA', 'CONTROLS' ];
			const render = () => {

				body.textContent = '';
				const t = el( 'table', tab === 2 ? 'controls' : 'moves p' + tab, body );
				if ( tab === 2 ) {

					const rows = g.controls ?? [];
					t.innerHTML = `<tr><th>Action</th><th>Player 1</th><th>Player 2</th><th>Gamepad</th></tr>` + ( rows.length ? rows.map( ( c ) => `<tr><td>${ c.label ?? c.action }</td><td>${ keycap( c.p1 ?? '' ) }</td><td>${ keycap( c.p2 ?? '' ) }</td><td>${ c.pad ? keycap( c.pad ) : '' }</td></tr>` ).join( '' ) : '<tr><td colspan="4">The game does not publish its controls.</td></tr>' );

				} else {

					const rows = g.moves?.[ tab ] ?? [];
					t.innerHTML = `<tr><th>Move</th><th>Input (P1)</th><th>Type</th><th>Notes</th></tr>` + ( rows.length ? rows.map( ( m ) => `<tr class="k-${ m.kind }"><td>${ m.name }</td><td>${ keycap( m.input ) }</td><td>${ m.kind }</td><td>${ m.note ?? '' }</td></tr>` ).join( '' ) : '<tr><td colspan="4">No move list available.</td></tr>' );

				}

			};

			tab ??= 0;
			const tabItem = { el: tabs, adjust( d ) { tab = ( tab + d + 3 ) % 3; mark(); render(); ev.emit( 'ui:move', {} ); }, act() { this.adjust( 1 ); } };
			const chips = names.map( ( n, i ) => { const c = el( 'button', 'tab t' + i, tabs, n ); c.tabIndex = - 1; c.onclick = ( e ) => { e.stopPropagation(); tab = i; mark(); render(); ev.emit( 'ui:move', {} ); }; return c; } );
			const mark = () => chips.forEach( ( c, i ) => c.classList.toggle( 'sel', i === tab ) );
			items.push( tabItem );
			mark(); render();
			addItem( panel, { label: 'BACK', cls: 'back', act: back } );
			hints( panel, hint( [ '←', '→' ], 'Tab' ) );

		},

		settings( w ) {

			const panel = el( 'div', 'panel wide', w );
			header( panel, 'SETTINGS', '設定' );
			const cols = el( 'div', 'cols', panel );
			const left = el( 'div', 'col', cols ), right = el( 'div', 'col', cols );
			el( 'h3', '', left, 'Graphics' );
			for ( const key in engine.toggles ) addItem( left, { label: TOGGLE_LABELS[ key ] ?? key, check: true, get: () => engine.toggles[ key ], set: ( v ) => S.toggle( key, v ) } );

			const pct = ( v ) => Math.round( v * 100 ) + '%';
			el( 'h3', '', right, 'Comfort and sound' );
			addItem( right, { label: 'Reduced flashing', check: true, get: () => S.reduced, set: ( v ) => S.set( 'reduced', v ) } );
			addItem( right, { label: 'Effect intensity', range: [ 0, 1, 0.05 ], format: ( v ) => S.reduced && v > 0.4 ? '40% cap' : pct( v ), get: () => S.fx, set: ( v ) => S.set( 'fx', v ) } );
			for ( const [ key, label ] of [ [ 'volume', 'Volume (M mutes)' ], [ 'music', 'Music' ], [ 'sfx', 'Sound effects' ] ] ) addItem( right, { label, range: [ 0, 1, 0.05 ], format: pct, get: () => S[ key ], set: ( v ) => S.set( key, v ) } );
			if ( engine.quality?.renderScale !== undefined ) addItem( right, { label: 'Render scale', range: [ 0.5, 1, 0.05 ], format: pct, get: () => S.scale, set: ( v ) => S.set( 'scale', v ) } );
			if ( engine.quality?.auto !== undefined ) addItem( right, { label: 'Auto resolution (holds 10 ms)', check: true, get: () => S.auto, set: ( v ) => S.set( 'auto', v ) } );
			addItem( right, { label: 'Performance overlay (F1)', check: true, get: () => S.perf, set: ( v ) => S.set( 'perf', v ) } );

			el( 'h3', '', right, 'HDR display' );
			const hdr = S.hdr();
			const status = el( 'p', 'status', right );
			if ( hdr && S.post().setHDR ) {

				refresh.push( () => {

					const cap = !! hdr.displayCapable, on = !! hdr.enabled;
					put.html( status, `<b class="${ cap ? 'yes' : 'no' }">${ cap ? 'This display reports HDR.' : 'This display does not report HDR.' }</b> ${ on ? ( cap ? 'Output is HDR (extended range).' : 'HDR output is forced on; this screen will clip it.' ) : 'Output is SDR.' }` );

				} );
				const modes = [ 'auto', 'on', 'off' ];
				addItem( right, { label: 'HDR output', options: [ 'AUTO', 'ON', 'OFF' ], get: () => Math.max( 0, modes.indexOf( S.hdrMode ) ), set: ( i ) => S.set( 'hdrMode', modes[ i ] ) } );
				addNits( right, hdr );
				addItem( right, { label: 'Calibration test pattern', note: 'Opens full screen', act: () => open( 'calibrate' ) } );

			} else status.textContent = 'The renderer in use has no HDR controls.';

			addItem( panel, { label: 'BACK', cls: 'back', act: back } );
			hints( panel, hint( [ '←', '→' ], 'Change' ) );

		},

		calibrate( w ) {

			const panel = el( 'div', 'calib', w );
			el( 'p', '', panel, 'Raise <b>peak brightness</b> until the brightest patches stop getting brighter. Set <b>paper white</b> so menus and HUD look comfortably white.' );
			const hdr = S.hdr();
			if ( hdr ) addNits( panel, hdr );
			addItem( panel, { label: 'DONE', cls: 'back', act: back } );
			hints( panel, hint( [ '←', '→' ], 'Adjust' ) );
			setPattern( 1 );

		},

		result( w ) {

			const g = game(), [ a, b ] = g.state.players;
			const win = a.wins === b.wins ? - 1 : a.wins > b.wins ? 0 : 1;
			el( 'div', 'shade-left', w );
			const r = el( 'div', 'result ' + ( win < 0 ? 'draw' : 'w' + win ), w );
			el( 'div', 'result-kanji', r, win < 0 ? '引分' : '勝' );
			if ( win >= 0 ) el( 'div', 'result-crest', r, crest( win ) );
			el( 'div', 'result-tag', r, win < 0 ? 'NO WINNER' : 'WINNER' );
			el( 'h2', '', r, win < 0 ? 'DRAW' : FIGHTERS[ win ].name );
			el( 'div', 'result-score', r, `${ a.name } <b>${ a.wins }</b> : <b>${ b.wins }</b> ${ b.name }` );
			const list = el( 'div', 'list big', w );
			addItem( list, { label: 'REMATCH', act: () => { close(); g.start?.(); } } );
			addItem( list, { label: 'TITLE', act: quit } );
			hints( w );

		}

	};

	function addNits( parent, hdr ) {

		addItem( parent, { label: 'Peak brightness', range: [ 400, 4000, 50 ], format: ( v ) => Math.round( v ) + ' nits', get: () => hdr.peakNits, set: ( v ) => S.set( 'peak', v ) } );
		addItem( parent, { label: 'Paper white', range: [ 80, 400, 10 ], format: ( v ) => Math.round( v ) + ' nits', get: () => hdr.paperWhiteNits, set: ( v ) => S.set( 'paper', v ) } );

	}

	// ---- input ----------------------------------------------------------------------------------

	function command( c ) {

		if ( screen === 'title' ) { ev.emit( 'ui:confirm', {} ); open( 'modes', { push: false } ); return; }
		if ( c === 'up' ) setFocus( focus - 1 );
		else if ( c === 'down' ) setFocus( focus + 1 );
		else if ( c === 'left' ) items[ focus ]?.adjust?.( - 1 );
		else if ( c === 'right' ) items[ focus ]?.adjust?.( 1 );
		else if ( c === 'confirm' ) confirm();
		else if ( c === 'back' ) back();

	}

	const KEYS = { ArrowUp: 'up', KeyW: 'up', ArrowDown: 'down', KeyS: 'down', ArrowLeft: 'left', KeyA: 'left', ArrowRight: 'right', KeyD: 'right', Enter: 'confirm', NumpadEnter: 'confirm', Space: 'confirm', KeyJ: 'confirm', Escape: 'back', Backspace: 'back', KeyK: 'back' };

	// capture phase, so that Escape inside a menu never also reaches the game's pause handler
	window.addEventListener( 'keydown', ( e ) => {

		if ( ! screen || e.metaKey || e.ctrlKey || e.altKey || /^(F\d+|Shift|Control|Alt|Meta|CapsLock)/.test( e.code ) ) return;
		let c = KEYS[ e.code ];
		if ( e.code === 'Tab' ) c = e.shiftKey ? 'up' : 'down';
		if ( e.code === 'Escape' ) e.stopPropagation();
		if ( screen === 'title' ) { e.preventDefault(); if ( ! e.repeat ) command( 'confirm' ); return; }
		if ( ! c ) return;
		e.preventDefault();
		if ( e.repeat && ( c === 'confirm' || c === 'back' ) ) return;
		command( c );

	}, true );

	const PAD = { 0: 'confirm', 1: 'back', 12: 'up', 13: 'down', 14: 'left', 15: 'right' };

	function pollPad( out ) {

		out.clear();
		const list = navigator.getGamepads?.();
		if ( ! list ) return;
		for ( const g of list ) {

			if ( ! g ) continue;
			for ( let i = 0; i < g.buttons.length; i ++ ) if ( g.buttons[ i ].pressed ) out.add( PAD[ i ] ?? 'other' );
			if ( g.axes[ 0 ] < - 0.5 ) out.add( 'left' ); else if ( g.axes[ 0 ] > 0.5 ) out.add( 'right' );
			if ( g.axes[ 1 ] < - 0.6 ) out.add( 'up' ); else if ( g.axes[ 1 ] > 0.6 ) out.add( 'down' );

		}

	}

	return {
		open, close, back,
		get screen() { return screen; },
		/** Root screens are entered fresh, without a way back to whatever was shown before. */
		root( name ) { stack = []; screen = null; open( name, { push: false } ); },
		update( dt ) {

			if ( ! screen ) return;
			pollPad( pad.now );
			pad.repeat -= dt;
			for ( const c of pad.now ) {

				const fresh = ! pad.held.has( c );
				const repeats = c === 'up' || c === 'down' || c === 'left' || c === 'right';
				if ( fresh ) { pad.repeat = 0.35; if ( screen === 'title' || c !== 'other' ) command( c ); }
				else if ( repeats && pad.repeat <= 0 ) { pad.repeat = 0.11; command( c ); }
				if ( ! screen ) break;

			}

			pad.held.clear();
			for ( const c of pad.now ) pad.held.add( c );

		}
	};

}
