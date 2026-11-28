class_name ShotStaging
extends RefCounted
## Debug: shots staged on demand (the debug menu's Shot setting; Game holds one as `staging`).
## NORMAL plays as designed; ALWAYS_MAKE / ALWAYS_MISS nudge the judged result. The FORCE_* modes
## stage one specific outcome (Game snaps the hoop under the shooter so the animation plays where
## the ball is) to exercise every sound and animation on demand. CYCLE rotates through the
## FORCE_* outcomes, one per shot. For bonus baskets, set a Streak past bonus_after in the debug
## menu; any forced make then scores the bonus with its thunder.

enum Mode {
	NORMAL,
	ALWAYS_MAKE,
	ALWAYS_MISS,
	FORCE_AIRBALL,
	FORCE_RIM_OUT,
	FORCE_TWO,
	FORCE_THREE,
	FORCE_ROLL_IN,
	CYCLE,
}

## The FORCE_* outcomes in the order CYCLE plays them.
const CYCLE_ORDER: Array[Mode] = [
	Mode.FORCE_AIRBALL,
	Mode.FORCE_RIM_OUT,
	Mode.FORCE_TWO,
	Mode.FORCE_THREE,
	Mode.FORCE_ROLL_IN,
]

var mode := Mode.NORMAL
## Widens (>1) or narrows (<1) every shot zone.
var zone_scale := 1.0
## Read-out of the last shot: its offset and result.
var last_shot := ""

var _cycle_index := 0  # which FORCE_* outcome CYCLE plays next


## True when the mode stages a particular outcome (a FORCE_* mode or CYCLE).
func stages_outcome() -> bool:
	return mode not in [Mode.NORMAL, Mode.ALWAYS_MAKE, Mode.ALWAYS_MISS]


## The result and offset that stage the current FORCE_* outcome (CYCLE advances through them one
## per shot). `offset` drives the ball's miss side and whether it touches the rim
## (ShotRules.miss_for); `align` asks Game to snap the hoop under the shooter (off only for the
## airball, which should land away from the rim). The result is forced directly, so these offsets
## only shape the look, not the score. `roll_in_offset` is the round's roll-in column
## (ShotRules.centre_column).
func next_outcome(roll_in_offset: float) -> Dictionary:
	var staged := mode
	if staged == Mode.CYCLE:
		staged = CYCLE_ORDER[_cycle_index % CYCLE_ORDER.size()]
		_cycle_index += 1
	match staged:
		Mode.FORCE_AIRBALL:
			return { result = ShotRules.Shot.MISS, offset = -100.0, align = false }
		Mode.FORCE_RIM_OUT:
			# Right of the roll-in column but over the hoop in every round: off the right of
			# the rim.
			return { result = ShotRules.Shot.MISS, offset = 30.0, align = true }
		Mode.FORCE_THREE:
			return { result = ShotRules.Shot.THREE, offset = 0.0, align = true }
		Mode.FORCE_ROLL_IN:
			return { result = ShotRules.Shot.ROLL_IN, offset = roll_in_offset, align = true }
	# FORCE_TWO and any fallback: a clean centre make.
	return { result = ShotRules.Shot.TWO, offset = 0.0, align = true }


## A judged result as ALWAYS_MAKE (a miss becomes a 2) or ALWAYS_MISS turns it; unchanged
## otherwise.
func nudged(result: ShotRules.Shot) -> ShotRules.Shot:
	match mode:
		Mode.ALWAYS_MAKE:
			if result == ShotRules.Shot.MISS:
				return ShotRules.Shot.TWO
		Mode.ALWAYS_MISS:
			return ShotRules.Shot.MISS
	return result
