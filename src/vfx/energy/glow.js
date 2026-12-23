// Emissive capsules for the GI probes: beams, eruption columns and projectiles become light-emitting volumes.
// (The dirt solver skips emitting capsules, and the aura only reads owners 0 and 1.)
const MAX = 10;

export class Glow {

	constructor( engine ) {

		this.group = engine.capsules.group( 'energy.glow', MAX );
		this.options = { owner: 2, emit: 0, color: null };
		this.n = 0;

	}

	begin() { this.n = 0; }

	/** Radiance seen by probe rays is color * emit. */
	add( a, b, radius, color, emit ) {

		if ( this.n >= MAX || emit <= 0.01 ) return;
		this.options.emit = emit; this.options.color = color;
		this.group.set( this.n ++, a, b, radius, this.options );

	}

	end() { this.group.count = this.n; }

	clear() { this.n = 0; this.group.clear(); }

}
