// Fight HUD: health, guard, names, pips, timer, meter, combo counters and call-outs.
import { el, put, pop, clamp01 } from './dom.js';
import { FIGHTERS, crest, brush } from './art.js';

const RANKS = [ [ 12, 'ASHFALL', '灰燼' ], [ 9, 'SAVAGE', '極' ], [ 6, 'BRUTAL', '猛' ], [ 4, 'GREAT', '剛' ], [ 2, 'GOOD', '良' ] ];
const CALL_KANJI = { COUNTER: '返し', PUNISH: '追撃', 'GUARD BREAK': '崩し', PERFECT: '完勝', ESCAPE: '抜け' };

export function createHud( root ) {

	const hud = el( 'div', 'hud', root );
	const top = el( 'div', 'hud-top', hud );
	const bottom = el( 'div', 'hud-bottom', hud );
	const mid = el( 'div', 'hud-mid', hud );

	const timer = el( 'div', 'timer', top );
	el( 'div', 'timer-plate', timer );
	const digits = el( 'div', 'timer-digits', timer, '99' );
	const roundTag = el( 'div', 'timer-round', timer, 'ROUND 1' );

	const sides = [ 0, 1 ].map( ( i ) => {

		const F = FIGHTERS[ i ], side = el( 'div', 'side p' + i, top );
		const emblem = el( 'div', 'crest', side, crest( i ) );
		el( 'div', 'crest-alarm', emblem );
		const shaker = el( 'div', 'shaker', side );
		const hp = el( 'div', 'hp', shaker );
		const recover = el( 'div', 'hp-layer hp-recover', hp );
		const trail = el( 'div', 'hp-layer hp-trail', hp );
		const trailHot = el( 'div', 'hp-hot', trail );
		const fill = el( 'div', 'hp-layer hp-fill', hp );
		el( 'div', 'hp-low', fill );
		el( 'div', 'hp-ticks', hp );
		const flash = el( 'div', 'hp-flash', hp );
		const under = el( 'div', 'under', shaker );
		const plate = el( 'div', 'nameplate', under );
		const name = el( 'span', 'name', plate, F.name );
		const sub = el( 'span', 'subname', plate, F.title );
		const guard = el( 'div', 'guard', under );
		const guardFill = el( 'div', 'guard-fill', guard );
		const pips = el( 'div', 'pips', under );
		const pip = [ el( 'i', 'pip', pips ), el( 'i', 'pip', pips ) ];

		const meter = el( 'div', 'meter p' + i, bottom );
		const stock = el( 'div', 'stock', meter );
		el( 'div', 'stock-plate', stock );
		const stockNum = el( 'b', '', stock, '0' );
		const column = el( 'div', 'meter-col', meter );
		const label = el( 'div', 'meter-label', column, 'ENERGY' );
		const bars = el( 'div', 'bars', column );
		const seg = [ 0, 1, 2 ].map( () => {

			const s = el( 'div', 'seg', bars ), f = el( 'div', 'seg-fill', s );
			el( 'div', 'seg-ready', s );
			return { s, f };

		} );
		el( 'div', 'meter-kanji', meter, F.kanji );

		const combo = el( 'div', 'combo p' + i, mid );
		const comboKanji = el( 'div', 'combo-kanji', combo );
		const comboHits = el( 'div', 'combo-hits', combo );
		const comboNum = el( 'b', '', comboHits );
		el( 'span', '', comboHits, 'HITS' );
		const comboDmg = el( 'div', 'combo-dmg', combo );
		const comboRank = el( 'div', 'combo-rank', combo );
		el( 'div', '', comboRank, brush( '#0b0810', 4 + i ) );
		const comboWord = el( 'span', '', comboRank );

		const call = el( 'div', 'call p' + i, mid );
		el( 'div', 'call-plate', call );
		const callKanji = el( 'small', '', call );
		const callText = el( 'b', '', call );

		return {
			side, emblem, shaker, hp, recover, trail, trailHot, fill, flash, name, sub, guardFill, pip, meter, stockNum, label, seg,
			combo, comboKanji, comboHits, comboNum, comboDmg, comboRank, comboWord, call, callKanji, callText,
			// animation state
			v: 1, shown: 1, hold: 0, hot: 0, shake: 0, flashT: 0, amp: 0,
			cHits: 0, cDmg: 0, cT: 9, cIdle: 9, cRank: '', rankT: 9, callT: 9, tag: null
		};

	} );

	// beam clash: a bar split where the beams meet, read left to right as on screen
	const clash = el( 'div', 'clash', mid );
	const clashKeys = [ 'JKL', '123' ].map( ( k, i ) => el( 'div', 'clash-keys p' + i, clash, k.replace( /./g, '<kbd>$&</kbd>' ) ) );
	el( 'small', '', clash, '激突' );
	const clashText = el( 'b', '', clash );
	const clashFill = el( 'div', 'clash-fill', el( 'div', 'clash-bar', clash ) );
	let clashT = 9;

	const api = {
		el: hud,

		callout( i, text ) {

			const s = sides[ i ];
			put.text( s.callText, text );
			put.text( s.callKanji, CALL_KANJI[ text ] ?? '' );
			s.callT = 0;

		},

		/** Instant refill without a damage trail (new round, mode change). */
		reset() {

			for ( const s of sides ) { s.v = s.shown = 1; s.hold = s.hot = s.shake = s.flashT = 0; s.cT = s.cIdle = s.callT = 9; s.cHits = 0; s.tag = null; put.op( s.call, 0 ); }
			clashT = 9; put.op( clash, 0 );

		},

		update( state, dt, calm ) {

			const training = state.mode === 'training';
			const time = training ? '∞' : Math.ceil( state.timer );
			if ( digits._v !== time ) { digits._v = time; digits.textContent = time; }
			put.cls( timer, 'urgent', ! training && state.timer <= 10 );
			if ( roundTag._r !== state.round || roundTag._m !== state.mode ) {

				roundTag._r = state.round; roundTag._m = state.mode;
				roundTag.textContent = training ? 'TRAINING' : state.mode === 'demo' ? 'DEMO · R' + state.round : 'ROUND ' + state.round;

			}

			for ( let i = 0; i < 2; i ++ ) {

				const s = sides[ i ], p = state.players[ i ];
				const v = clamp01( p.hp / p.maxHp );
				if ( v < s.v - 0.0005 ) {

					const loss = s.v - v;
					s.hold = 0.55; s.hot = 1; s.shake = 0.26; s.flashT = 0.14; s.amp = Math.min( 1, 0.35 + loss * 7 );

				}

				if ( v > s.shown ) s.shown = v;
				s.v = v;
				if ( s.hold > 0 ) s.hold -= dt; else if ( s.shown > v ) s.shown = Math.max( v, s.shown - dt * ( 0.22 + ( s.shown - v ) * 2.2 ) );
				put.sx( s.fill, v );
				put.sx( s.trail, s.shown );
				put.sx( s.recover, clamp01( ( p.recover ?? p.hp ) / p.maxHp ) );
				if ( s.hot > 0 ) s.hot = Math.max( 0, s.hot - dt * 4 );
				put.op( s.trailHot, s.hot );
				if ( s.flashT > 0 ) s.flashT -= dt;
				put.op( s.flash, ! calm && s.flashT > 0 ? Math.min( 1, s.flashT / 0.1 ) * 0.85 : 0 );
				if ( s.shake > 0 ) {

					s.shake -= dt;
					const k = Math.max( 0, s.shake / 0.26 ) * s.amp * ( calm ? 0.4 : 1 ), n = Math.floor( s.shake * 60 );
					put.tf( s.shaker, k > 0.01 ? `translate(calc(var(--u) * ${ ( ( n % 2 ? 1 : - 1 ) * k * 9 ).toFixed( 1 ) }), calc(var(--u) * ${ ( ( n % 3 - 1 ) * k * 7 ).toFixed( 1 ) }))` : 'none' );

				}

				put.cls( s.side, 'low', v > 0 && v <= 0.25 );
				put.sx( s.guardFill, ( p.guard ?? 100 ) / 100 );
				put.cls( s.guardFill, 'weak', ( p.guard ?? 100 ) < 35 );
				if ( s.name._t2 !== p.name ) { s.name._t2 = p.name; s.name.textContent = p.name; s.sub.textContent = p.title; }
				for ( let k = 0; k < 2; k ++ ) put.cls( s.pip[ k ], 'won', p.wins > k );

				// ---- meter
				const m = p.meter, full = Math.floor( m + 1e-4 );
				for ( let k = 0; k < 3; k ++ ) { put.sx( s.seg[ k ].f, m - k ); put.cls( s.seg[ k ].s, 'full', full > k ); }
				if ( s.stockNum._v !== full ) {

					s.stockNum._v = full; s.stockNum.textContent = full;
					s.label.textContent = full >= 3 ? 'MAX · ULTIMATE READY' : full >= 1 ? 'SUPER READY' : 'ENERGY';

				}

				put.cls( s.meter, 'ready', full >= 1 );
				put.cls( s.meter, 'max', full >= 3 );

				// ---- call-outs from the game's tags (COUNTER, PUNISH, GUARD BREAK)
				if ( p.tag && p.tag !== s.tag ) api.callout( i, p.tag.text );
				s.tag = p.tag;
				if ( s.callT < 2 ) {

					s.callT += dt;
					const t = s.callT, out = clamp01( ( t - 0.95 ) / 0.18 );
					const x = ( i ? 1 : - 1 ) * ( t < 0.1 ? ( 1 - t / 0.1 ) * 260 : out * 120 );
					put.tf( s.call, `translateX(calc(var(--u) * ${ x.toFixed( 0 ) })) scale(${ pop( t - 0.06, 1.25 ).toFixed( 3 ) })` );
					put.op( s.call, t < 1.15 ? 1 - out : 0 );

				}

				// ---- combo counter (lives on the attacker's side)
				if ( p.combo >= 2 ) {

					if ( p.combo !== s.cHits ) {

						s.cHits = p.combo; s.cT = 0;
						s.comboNum.textContent = p.combo;
						put.cls( s.combo, 'wide', p.combo > 9 );
						const rank = RANKS.find( ( r ) => p.combo >= r[ 0 ] );
						if ( rank[ 1 ] !== s.cRank || s.cIdle > 0 ) { s.cRank = rank[ 1 ]; s.rankT = 0; s.comboWord.textContent = rank[ 1 ]; s.comboKanji.textContent = rank[ 2 ]; put.cls( s.comboRank, 'gold', rank[ 0 ] >= 9 ); }

					}

					const dmg = Math.round( p.comboDamage );
					if ( dmg !== s.cDmg ) { s.cDmg = dmg; s.comboDmg.innerHTML = `<b>${ dmg }</b> DAMAGE`; }
					s.cIdle = 0;

				} else if ( s.cIdle < 9 ) { s.cIdle += dt; if ( p.combo < s.cHits ) s.cHits = 0; }

				const idle = s.cIdle;
				if ( idle < 1.4 ) {

					s.cT += dt; s.rankT += dt;
					const out = clamp01( ( idle - 0.9 ) / 0.3 );
					put.op( s.combo, 1 - out );
					put.tf( s.combo, `translateX(calc(var(--u) * ${ ( ( i ? 1 : - 1 ) * out * 60 ).toFixed( 0 ) }))` );
					put.tf( s.comboNum, `scale(${ pop( s.cT, 1.55 ).toFixed( 3 ) })` );
					put.tf( s.comboRank, `scale(${ pop( s.rankT, 2.1 ).toFixed( 3 ) })` );
					put.op( s.comboRank, clamp01( s.rankT / 0.03 ) );

				} else put.op( s.combo, 0 );

			}

			// ---- beam clash: who is winning the push, and what to press
			const c = state.clash;
			if ( c ) {

				clashT = 0;
				put.cls( clash, 'flip', c.flip );
				put.show( clashKeys[ 0 ], state.mode !== 'demo' );
				put.show( clashKeys[ 1 ], state.mode === 'versus' );
				put.text( clashText, state.mode === 'demo' ? 'CLASH' : 'MASH ATTACK' );
				put.tf( clashFill, `translateX(${ ( ( c.flip ? 1 - c.p : c.p ) * 100 - 100 ).toFixed( 1 ) }%)` );
				put.op( clash, 1 );

			} else if ( clashT < 1 ) { clashT += dt; put.op( clash, 1 - clamp01( ( clashT - 0.3 ) / 0.15 ) ); }

		}
	};

	return api;

}
