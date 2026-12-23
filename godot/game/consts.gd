extends RefCounted
## Shared numbers of the simulation. Units: metres, seconds, frames of the 60 Hz tick.

const TICK := 1.0 / 60.0
const STAGE_X := 12.0
const MAX_GAP := 8.4          # further apart the fighters get too small to read
const GRAVITY := 26.0
const MAX_METER := 3.0
const GUARD_MAX := 100.0
const ROUND_TIME := 99
const JUGGLE_LIMIT := 11
const TELEPORT_AT := 12       # frames between showing the destination and arriving
const SIDESTEP_END := 24
const SIDESTEP_EVADE := [2, 15]
const STANCE_WINDOW := [4, 30]
const STANCE_END := 52
const RELOAD := 100
const CLONE_LIFE := 90
const ICE_LIFE := 240         # 4 s
const BURN_LIFE := 120        # 2 s
const RETURN_WINDOW := 12     # seiran must have started guarding at most this many frames before the shot arrives
const MAX_LOCK := 150         # the defender is never without control for longer than 2.5 s outside an ultimate
