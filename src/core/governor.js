// Automatic resolution. Holds the GPU under its frame budget on a slower machine and stays out of the way otherwise.
// GPU time alone misleads: a mostly idle GPU lowers its clock, and other programs share it. Both make a frame look slower without it
// costing more, and a smaller picture would buy nothing. So two things are taken out. One pass does the same work in every frame, and
// its time tells how fast the GPU is running. And only the fastest tenth of the frames counts, because a slow GPU is slow in every
// frame, a shared one is not. If that still misjudges, the cut does not pay off and is taken back.

const STEPS = [ 1, 0.9, 0.8, 0.7, 0.6, 0.5 ];
const WINDOW = 45;               // frames per decision, or fewer after 3 s
const PATIENCE = 8;              // calm windows before a larger picture is tried again
const HOLD = 100;                // windows to leave the picture alone after a cut that did not help
const REFERENCE = 'gi.trace';    // a fixed number of rays, whatever is on screen

/** Mean of the values between two quantiles. An average, because browsers round GPU times to 0.07 ms. */
const mean = ( list, from, to ) => {

	const n = list.length, part = list.sort( ( a, b ) => a - b ).slice( Math.floor( from * n ), Math.floor( to * n ) + 1 );
	return part.reduce( ( sum, v ) => sum + v, 0 ) / part.length;

};

export class Governor {

	constructor( engine, budget = 10 ) {

		this.engine = engine;
		this.budget = budget;
		this.gpu = []; this.ref = []; this.time = 0; this.frames = 0; this.seen = 0;
		this.fastest = Infinity;     // the reference pass at full speed, ms per ray
		this.step = 0; this.over = 0; this.low = 0; this.calm = 0; this.hold = 0; this.trial = null;
		this.sinceRaise = 1e9; this.patience = PATIENCE;

	}

	set( step ) {

		const q = this.engine.quality;
		this.step = step;
		q.autoScale = STEPS[ step ];
		q.tier = step < 3 ? 3 : step < 5 ? 2 : 1;
		this.over = this.calm = 0;

	}

	clear() { this.gpu.length = this.ref.length = this.time = this.frames = 0; }

	/** Once per displayed frame, with the milliseconds since the previous one. */
	tick( gap ) {

		const { quality, perf, gi, gpu: { timer } } = this.engine;
		if ( ! quality.auto ) { if ( this.step ) this.set( 0 ); this.trial = null; this.hold = 0; }
		if ( gap > 500 ) return this.clear();      // the tab was hidden
		this.time += gap;
		if ( timer.supported && timer.results.frame !== this.seen ) {

			const { frame, total, passes } = timer.results;
			this.seen = frame;
			this.gpu.push( total );
			if ( passes[ REFERENCE ] ) this.ref.push( passes[ REFERENCE ] / gi.stats.rays );

		}

		if ( ++ this.frames < WINDOW && this.time < 3000 ) return;
		let cost = 0;
		if ( this.gpu.length ) cost = perf.cost = mean( this.gpu, 0, 0.1 ) * this.speed();
		else if ( ! timer.supported ) cost = this.time > this.frames * 20 ? this.time / this.frames : this.budget * 0.8;      // only the frame rate is known: up one step at a time
		if ( quality.auto && cost ) this.judge( cost );
		this.clear();

	}

	/** How fast the GPU ran in this window: 1 at its best, less when it was clocked down or shared. A guess when the GI is off. */
	speed() {

		if ( this.ref.length < WINDOW / 3 ) return 0.8;
		this.fastest = Math.min( this.fastest, mean( this.ref, 0, 0.2 ) );
		return this.fastest / mean( this.ref, 0.1, 0.5 );

	}

	/** cost: GPU milliseconds per frame at full speed. */
	judge( cost ) {

		const { budget, trial } = this, scale = STEPS[ this.step ];
		this.sinceRaise ++;
		if ( this.hold > 0 ) { this.hold --; return; }

		if ( trial ) {

			trial.after = Math.min( trial.after, cost );
			if ( ++ trial.windows < 2 ) return;
			this.trial = null;
			// about half of what that many fewer pixels should save
			if ( trial.after > trial.before * ( 0.6 + 0.4 * ( scale / STEPS[ trial.from ] ) ** 2 ) ) { this.set( trial.from ); this.hold = HOLD; return; }

		}

		// cost follows the pixel count
		const fits = ( share ) => { const i = STEPS.findIndex( ( s ) => cost * ( s / scale ) ** 2 <= budget * share ); return i < 0 ? STEPS.length - 1 : i; };

		if ( cost > budget ) {

			this.calm = 0;
			this.low = this.over ? Math.min( this.low, cost ) : cost;
			if ( ++ this.over < 2 || this.step === STEPS.length - 1 ) return;
			this.patience = this.sinceRaise < 4 ? Math.min( 80, this.patience * 2 ) : PATIENCE;      // the last raise was too much: wait longer
			this.trial = { from: this.step, before: this.low, after: Infinity, windows: 0 };
			this.set( Math.min( STEPS.length - 1, Math.max( fits( 0.85 ), this.step + 2 ) ) );

		} else {

			this.over = 0;
			if ( this.step === 0 || cost > budget * 0.8 ) { this.calm = 0; return; }
			if ( ++ this.calm < this.patience ) return;
			this.set( Math.min( fits( 0.85 ), this.step - 1 ) );
			this.sinceRaise = 0;

		}

	}

}
