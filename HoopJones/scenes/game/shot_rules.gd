class_name ShotRules
## Pure scoring rules: which zone a shot lands in and what a made shot counts as.
## No nodes, timing or sound, so the rules live in one place and are unit-testable on their own.

## How a shot ends, judged when the ball reaches the rim.
enum Shot { MISS, TWO, THREE, ROLL_IN }

## What a made shot counts as. Game turns this into points; the pop-up turns it into a colour.
enum Basket { TWO, THREE, BONUS }

## How a missed ball leaves the rim: off its left or right side, or past it.
enum Miss { LEFT, RIGHT, AIRBALL }


## Which zone `offset` (ball x - rim x as the ball reaches the rim, +px = right) falls in.
## `zone` is (left edge, 3-from, 3-to, right edge):
##   left edge .. 3-from -> TWO (clean swish)
##   3-from .. 3-to      -> THREE (clean swish)
##   3-to .. right edge  -> ROLL_IN (sits on the rim, then drops in for 2)
##   outside             -> MISS
static func shot_for(offset: float, zone: Vector4) -> Shot:
	if offset < zone.x or offset > zone.w:
		return Shot.MISS
	if offset < zone.y:
		return Shot.TWO
	if offset <= zone.z:
		return Shot.THREE
	return Shot.ROLL_IN


## `streak` includes this basket, so with `bonus_after` = 3 the 4th basket in a row is the first
## bonus (Game passes 4 at the start of a round, 3 after a miss).
static func basket_for(shot: Shot, streak: int, bonus_after: int) -> Basket:
	if streak > bonus_after:
		return Basket.BONUS
	return Basket.THREE if shot == Shot.THREE else Basket.TWO


## Where a missed shot goes, from the same `offset` and `zone` as shot_for and the hoop frame's
## width. As in the original, with d = the ball's column - the hoop's centre column H (d = 0 is the
## roll-in column, the middle of the zone's roll-in band): an airball when the ball's left edge is
## outside the hoop frame, |d| > width / 2 (no rim sound, it falls on past); else off the right of
## the rim when d > 0 (rimout1), off the left when d < 0 (rimout2).
static func miss_for(offset: float, zone: Vector4, hoop_width: float) -> Miss:
	var d := offset - centre_column(zone)
	if absf(d) > hoop_width / 2.0:
		return Miss.AIRBALL
	return Miss.RIGHT if d > 0.0 else Miss.LEFT


## The offset at which the ball is on the hoop's centre column: the middle of the roll-in band.
static func centre_column(zone: Vector4) -> float:
	return (zone.z + zone.w) / 2.0
