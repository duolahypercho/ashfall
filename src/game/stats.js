// Counters for tests and tuning: what happened in a match, and how far the striking limb was from the body when a hit registered.
export class Stats {

	constructor() { this.clear(); }

	clear() {

		this.ticks = 0; this.counts = {}; this.hits = {}; this.combos = []; this.reaches = {};

	}

	count( group, name ) { const g = this.counts[ group ] ??= {}; g[ name ] = ( g[ name ] ?? 0 ) + 1; }

	hit( attacker, move ) { this.hits[ move ] = ( this.hits[ move ] ?? 0 ) + 1; }

	combo( f, hits, damage ) { if ( this.combos.length < 4000 ) this.combos.push( { f, hits, damage } ); }

	reach( move, d ) { const r = this.reaches[ move ] ??= { n: 0, sum: 0, max: 0 }; r.n ++; r.sum += d; r.max = Math.max( r.max, d ); }

	summary() {

		const hist = {};
		for ( const c of this.combos ) { const k = c.hits >= 10 ? '10+' : String( c.hits ); hist[ k ] = ( hist[ k ] ?? 0 ) + 1; }
		return {
			seconds: Math.round( this.ticks / 60 ), ...this.counts, hits: this.hits, comboHits: hist,
			bestCombo: this.combos.reduce( ( a, c ) => Math.max( a, c.hits ), 0 ), bestDamage: this.combos.reduce( ( a, c ) => Math.max( a, c.damage ), 0 ),
			reach: Object.fromEntries( Object.entries( this.reaches ).map( ( [ k, r ] ) => [ k, { avg: + ( r.sum / r.n ).toFixed( 2 ), max: + r.max.toFixed( 2 ) } ] ) )
		};

	}

}
