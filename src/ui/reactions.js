// What the UI does on gameplay events. Continuous values (health, meter, combo, tags) are read from game.state instead.

export function installReactions( engine, ctx, { hud, show } ) {

	const ev = engine.events;
	// the title screen has a fight running behind it: none of that belongs on screen
	const live = () => ctx.game?.state.phase !== 'title';
	// the stand-in game never sets state.announce, so letter the match events ourselves there
	const scripted = () => !! ctx.game?.scripted;

	ev.on( 'super:start', ( { f, name, title, tier } ) => { if ( live() ) show.cutin( f, name, title, tier ); } );
	ev.on( 'clash', ( { power = 0, hold } ) => { if ( power >= 1 && ! hold ) show.hurry(); } );
	ev.on( 'match:reset', () => { show.clear(); hud.reset(); } );
	ev.on( 'round:start', ( { round } ) => {

		hud.reset();
		if ( live() && scripted() ) show.announce( 'ROUND ' + round );

	} );
	ev.on( 'round:fight', () => { if ( live() && scripted() ) show.announce( 'FIGHT' ); } );
	ev.on( 'round:end', ( { winner, perfect, ko } ) => {

		if ( ! live() ) return;
		if ( scripted() ) show.announce( ko ? 'K.O.' : 'TIME' );
		if ( perfect && winner >= 0 ) hud.callout( winner, 'PERFECT' );

	} );

}
