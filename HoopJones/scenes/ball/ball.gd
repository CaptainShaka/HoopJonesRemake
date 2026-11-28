class_name Ball
extends AnimatedSprite2D
## A ball in flight, replaying the original's flight path. Like the
## original it knows nothing about the hoop while it flies: every shot follows the same path for
## its round, and Game judges it only when it reaches the rim, from where the ball and the hoop
## are on screen at that moment. Then:
##   make     -> the hoop's swish frames take over and draw the ball in the net
##   roll-in  -> bounce(ROLL_IN): hops on the middle of the rim, then the swish
##   rim miss -> bounce(LEFT / RIGHT): the original's bounce off that side of the rim
##   airball  -> fall_past(): carries on down its flight table and is gone
## The original moves every ball in the air together, once per ball update of one shared clock
## (40 / 35 / 30 ms in rounds 1 / 2 / 3, set back to a full 40 ms by every launch), and draws the
## sprite's top-left corner where its tables say. Here Game runs that clock and calls step() on
## every ball at each update; between updates the ball only glides (presentation). It draws the
## art's middle at the table's spot (the BALL frames shrink toward their top-left corner).
## Per-round lists have one entry per round (first = round 1).

signal arrived
signal _gone

## The original's three rim bounces.
enum Bounce { LEFT, ROLL_IN, RIGHT }
# What the ball is doing; step() advances it one ball update.
enum _Mode { IDLE, FLYING, BOUNCING, FALLING, DONE }

# Update times land exactly on table entries; without this, float rounding can floor() a time
# into the update before.
const _EPSILON := 0.000001

# Per-texture cache of where the ball sits inside each frame. Shared by every ball.
static var _centre_offsets := {}

@export_group("Flight")
## The original's flight path, y, one entry per ball update and per round. The sprite's top edge
## is y * table_scale + table_tops[round].
@export var table_y: Array[PackedFloat32Array] = [
	PackedFloat32Array([136, 96, 50, 16, 3, 8, 8, 25, 37, 67, 105, 144, 136]),
	PackedFloat32Array([135, 95, 49, 15, 2, 7, 17, 34, 40, 45, 60, 105, 137, 135]),
	PackedFloat32Array([
		138, 129, 115, 94, 68, 43, 24, 12, 7, 6, 11, 15, 22, 30, 38, 46, 60, 78, 101, 127, 138,
	]),
]
## The same table across (the sprite's left edge is x * table_scale + table_left, plus 120 px per
## column). Only used past the rim, for an airball: up to the rim the ball keeps `drifts`, which
## the scoring zones were measured with (it stays within 2 px of this table).
@export var table_x: Array[PackedFloat32Array] = [
	PackedFloat32Array([3, 4, 5, 7, 9, 10, 11, 18, 18, 18, 18, 18, 3]),
	PackedFloat32Array([7, 7, 8, 10, 11, 13, 14, 21, 25, 25, 24, 24, 24, 7]),
	PackedFloat32Array([0, 0, 1, 2, 4, 5, 7, 9, 9, 12, 14, 16, 17, 19, 23, 24, 24, 24, 26, 25, 0]),
]
## The tables are scaled by this. The original then rounds each position down to whole
## pixels.
@export var table_scale := 0.75
## Added to the scaled x for the first column.
@export var table_left := 30.0
## Added to the scaled y, per round: 30 in rounds 1 and 2, 0 in round 3.
@export var table_tops: PackedFloat32Array = [30.0, 30.0, 0.0]
## The update on which the ball reaches the rim and is judged, per round. That update
## doesn't move the ball: it stays where the update before put it, now with this update's frame.
@export var rim_frames: PackedInt32Array = [8, 9, 15]
## Time between ball updates, per round (40 / 35 / 30 ms).
@export var update_times: PackedFloat32Array = [0.04, 0.035, 0.03]
## Seconds from release to the rim for a ball alone in the air, per round: where the drawing
## timeline puts each update (the glide, the drift across). Game judges the shot when the shared
## ball clock delivers the rim update (8th / 9th / 15th), not at this time: alone, the first update
## comes a full 40 ms after the launch and the rest 40 / 35 / 30 ms apart, so 0.32 / 0.32 / 0.46 s
## plus the frame each lands on (about 0.33 / 0.33 / 0.47 at 60 fps).
@export var flight_times: PackedFloat32Array = [0.34, 0.335, 0.47]
## How far the ball drifts right on its way up, in px, per round. It starts this far LEFT of the
## shooter's column and reaches the column exactly at the rim, as the original's ball does.
@export var drifts: PackedFloat32Array = [9.4, 6.9, 10.3]
## On: glide from each of the original's positions to the next. Off: hold each one for a whole
## update and show nothing before the first one, exactly as the phone draws it (25-33 moves a
## second).
@export var glide := true

@export_group("Rim bounce")
## The original's bounce: one step per ball update after the rim, across bounce_x * table_scale px
## and down to bounce_y * table_scale + bounce_top. The 6th step is never drawn: the ball is put
## away on that update, so a bounce lasts 6 updates (0.24 / 0.21 / 0.18 s): down onto the rim,
## up again, hold, then down and gone.
@export var bounce_x: PackedFloat32Array = [3, 6, 9, 12, 15, 18]
@export var bounce_y: PackedFloat32Array = [-12, -24, -24, -12, 0, 12]
## The bounce's top, before bounce_y.
@export var bounce_top := 70.0
## Where each bounce starts, for LEFT / ROLL_IN / RIGHT: the sprite's left edge this far from the
## hoop's centre column H (H - 33, H - 16, H + 16) ...
@export var bounce_starts: PackedFloat32Array = [-33.0, -16.0, 16.0]
## ... and which way it steps across (bounce_x times -0.75 / not at all / +0.75).
@export var bounce_directions: PackedFloat32Array = [-1.0, 0.0, 1.0]
## The ball is put away early once its left edge is at or left of bounce_left_limit or right of
## bounce_right_limit (0, 446).
@export var bounce_left_limit := 0.0
@export var bounce_right_limit := 446.0

var _round := 1
var _column_x := 0.0
var _drift := 0.0
var _start := Vector2(INF, INF)  # the player's release point; the flight eases out of it
var _done := false
var _mode := _Mode.IDLE
var _updates := 0  # ball updates since the launch (FLYING) or since the rim (BOUNCING, FALLING)
var _since := 0.0  # seconds since the last update, for the glide
var _first_wait := 0.04  # seconds from the launch to the first update when nothing resets it
var _bounce_kind := Bounce.LEFT
var _hoop: Hoop
var _from := Vector2.ZERO  # where the rim update left the ball
var _shift := Vector2.ZERO  # an airball's table offset (see fall_past)


## Smoothstep: 0..1 -> 0..1 with zero slope at both ends.
static func _smooth(u: float) -> float:
	return u * u * (3.0 - 2.0 * u)


## How far to shift `tex` so the ball in it (not the whole frame) is centred on the node.
static func _centre_offset(tex: Texture2D) -> Vector2:
	if not _centre_offsets.has(tex):
		var used := tex.get_image().get_used_rect()
		var offset_px := Vector2.ZERO
		if used.size != Vector2i.ZERO:
			offset_px = tex.get_size() / 2.0 - (Vector2(used.position) + Vector2(used.size) / 2.0)
		_centre_offsets[tex] = offset_px
	return _centre_offsets[tex]


## Seconds from release to the rim in `round_number` (from flight_times).
func flight_time(round_number: int) -> float:
	return flight_times[round_number - 1]


## How long a rim bounce (or a roll-in) lasts in `round_number` (default: this ball's round).
func rim_out_time(round_number := _round) -> float:
	return bounce_x.size() * update_times[round_number - 1]


## How long an airball lasts after reaching the rim: it finishes its flight table, put away on
## the table's last update (4 / 4 / 5 more updates, 0.16 / 0.14 / 0.15 s).
func airball_out_time(round_number := _round) -> float:
	var last := table_y[round_number - 1].size() - 1
	return (last - rim_frames[round_number - 1]) * update_times[round_number - 1]


func _ready() -> void:
	# Glides before Game steps the balls each frame, so on the frame an update comes the ball is
	# drawn exactly where the original draws it (its table entry, or held at the rim), and glides
	# on from the next frame. Run after Game, the glide moved it one frame on before it was drawn.
	process_priority = -1


## Start flying up `column_x` (the shooter's column; the ball reaches it at the rim). `start` is
## the player's release point: with `glide` on, the ball eases out of it into the first table
## position rather than appearing there. Pass the default (infinite) to skip that. `first_wait` is
## how long the first update is expected to take (Game's ball clock restarts at the launch).
## Game's ball clock then calls step(); the rim update emits `arrived`.
func launch(column_x: float, round_number: int, start := Vector2(INF, INF),
		first_wait := 0.04) -> void:
	aim(column_x, round_number, start)
	_first_wait = maxf(first_wait, 0.001)
	_mode = _Mode.FLYING
	_updates = 0
	_since = 0.0
	_fly(0.0)


## One ball update of the shared clock (Game calls it for every ball at once): moves the ball to
## its next table entry or bounce step, judges it at the rim (`arrived`), or puts it away.
func step() -> void:
	_since = 0.0
	match _mode:
		_Mode.FLYING:
			_updates += 1
			if _updates >= rim_frames[_round - 1]:
				_mode = _Mode.IDLE   # Game decides what comes next (bounce, fall, or the net)
				_fly(1.0)
				arrived.emit()
			else:
				_fly(_seconds_now() / flight_time(_round))
		_Mode.BOUNCING:
			_updates += 1
			_bounce_at(_elapsed_now(), _bounce_kind, _hoop, _from)
		_Mode.FALLING:
			_updates += 1
			if _updates >= _fall_updates():
				_put_away()
			else:
				_fall_at(_elapsed_now(), _from, _shift)


## Between updates: the glide (presentation only; nothing is judged here).
func _process(delta: float) -> void:
	if not glide or _done:
		return
	_since += delta
	match _mode:
		_Mode.FLYING:
			_fly(_seconds_now() / flight_time(_round))
		_Mode.BOUNCING:
			_bounce_at(_elapsed_now(), _bounce_kind, _hoop, _from)
		_Mode.FALLING:
			_fall_at(_elapsed_now(), _from, _shift)


## Sets up a flight without starting it (launch() starts it).
func aim(column_x: float, round_number: int, start := Vector2(INF, INF)) -> void:
	_round = round_number
	_column_x = column_x
	_drift = drifts[round_number - 1]
	_start = start
	animation = StringName("round%d" % round_number)


## The BALL frame the original shows `t` (0..1) of the way through the flight: the table entry
## it is on, and at the rim (t = 1) the rim frame.
func flight_frame(t: float) -> int:
	if t >= 1.0:
		return rim_frames[_round - 1]
	return _update_at(_seconds(t))


## Where the ball is `t` (0..1) of the way through its flight, as set up by aim(). The same for
## every shot of a round: nothing about the hoop or the result changes it.
func flight_position(t: float) -> Vector2:
	var s := _seconds(t)
	var rim := rim_frames[_round - 1]
	var k := _update_at(s)
	var y: float
	var x_at := t
	if t >= 1.0:
		# The rim update: same spot, the rim frame.
		y = _table_point(rim - 1, rim).y
	elif k >= rim - 1:
		# The last move before the rim; the rim update holds it.
		y = _table_point(rim - 1, rim - 1).y
	else:
		var u := (s - _update_time(k)) / update_times[_round - 1] if glide else 0.0
		y = lerpf(_table_point(k, k).y, _table_point(k + 1, k + 1).y, clampf(u, 0.0, 1.0))
		if not glide:
			x_at = _update_time(k) / flight_time(_round)
	# Drifts steadily right onto the column. No steering toward the hoop.
	var pos := Vector2(_column_x - _drift * (1.0 - x_at), y)
	# Before the first update, ease out of the release point so the handover from the throw
	# sprite is continuous (the phone shows no ball until then).
	if _start.is_finite() and glide and s < _update_time(1):
		var first_x := _column_x - _drift * (1.0 - _update_time(1) / flight_time(_round))
		var first := Vector2(first_x, _table_point(1, 1).y)
		return _start.lerp(first, _smooth(s / _update_time(1)))
	return pos


## Missed off the rim (LEFT / RIGHT), or rolling in (ROLL_IN, Game then plays the swish). Steps
## through the original's bounce once per ball update, from the hoop's centre column as it is at
## each step, so the bounce moves with the hoop. The caller awaits this; the ball frees itself.
func bounce(kind: Bounce, hoop: Hoop) -> void:
	# Two balls are never at the rim at once: the players' columns are 120 px apart, and during a
	# bounce (0.24 s at most) the hoop moves 52 px at its fastest. So each ball bounces on its own.
	# The bounce keeps the rim frame, and the rim update leaves the ball where it was.
	frame = rim_frames[_round - 1]
	_recentre()
	_from = position
	_bounce_kind = kind
	_hoop = hoop
	_updates = 0
	_since = 0.0
	_mode = _Mode.BOUNCING
	await _gone
	queue_free()


## Where bounce step `step` (0-based) draws the ball's middle, for a hoop centred on `hoop_x`.
func bounce_point(kind: Bounce, step: int, hoop_x: float) -> Vector2:
	var top := bounce_y[step] * table_scale + bounce_top
	var top_left := Vector2(_bounce_left(kind, step, hoop_x), top)
	return top_left + _art_centre(rim_frames[_round - 1])


## False when bounce step `step` would put the ball's left edge off the court: the original puts
## the ball away on that update instead.
func bounce_in_bounds(kind: Bounce, step: int, hoop_x: float) -> bool:
	var left := _bounce_left(kind, step, hoop_x)
	return left > bounce_left_limit and left <= bounce_right_limit


## An airball: carries on down the rest of its flight table, one entry per update from the rim
## update on, and is put away on the table's last entry. The caller awaits this.
func fall_past() -> void:
	var rim := rim_frames[_round - 1]
	_from = position
	# The table moves across from here as it would from the last move before the rim.
	_shift = position - _table_point(rim - 1, rim)
	_updates = 0
	_since = 0.0
	_mode = _Mode.FALLING
	await _gone
	queue_free()


## Places the ball `t` (0..1) of the way through its flight: frame, position and whether it
## is drawn yet. step() and the glide call it.
func _fly(t: float) -> void:
	frame = flight_frame(t)
	_recentre()
	position = flight_position(t)
	visible = glide or _seconds(t) >= _update_time(1) - _EPSILON


## Converts `t` (0..1 of the flight) to seconds after the release.
func _seconds(t: float) -> float:
	return t * flight_time(_round)


## Where the drawing timeline is now, in seconds after the release: on the update the clock last
## delivered, gliding toward the next (never reaching it before it comes, whenever it comes).
func _seconds_now() -> float:
	var dt := update_times[_round - 1]
	if _updates <= 0:
		return _update_time(1) * clampf(_since / _first_wait, 0.0, 0.999)
	var before := _update_time(_updates)
	return minf(before + minf(_since, dt * 0.999), flight_time(_round) - _EPSILON)


## Seconds since the rim update on the bounce / fall timeline: whole updates delivered, plus the
## glide toward the next.
func _elapsed_now() -> float:
	var dt := update_times[_round - 1]
	return (_updates + minf(_since / dt, 0.999)) * dt


## Updates an airball takes after the rim before it is put away (4 / 4 / 5).
func _fall_updates() -> int:
	return table_y[_round - 1].size() - 1 - rim_frames[_round - 1]


## When the ball moves to table entry `k`, in seconds after the release: one update apart, so
## that the rim update lands exactly on flight_time.
func _update_time(k: int) -> float:
	return flight_time(_round) - (rim_frames[_round - 1] - k) * update_times[_round - 1]


## The table entry the ball is on `s` seconds after the release (1 = the first one drawn).
func _update_at(s: float) -> int:
	var k := 1 + floori((s - _update_time(1)) / update_times[_round - 1] + _EPSILON)
	return clampi(k, 1, rim_frames[_round - 1] - 1)


## Where the original draws table entry `k` with BALL frame `art`, as the art's middle: the
## sprite's top-left corner from the table, plus where the ball sits in that frame. x is for the
## first column (fall_past() moves it to the ball's own).
func _table_point(k: int, art: int) -> Vector2:
	var r := _round - 1
	var top_left := Vector2(
			table_x[r][k] * table_scale + table_left,
			table_y[r][k] * table_scale + table_tops[r])
	return top_left.floor() + _art_centre(art)


## The bounce `elapsed` seconds after the rim update.
func _bounce_at(elapsed: float, kind: Bounce, hoop: Hoop, from: Vector2) -> void:
	if _done:
		return
	var dt := update_times[_round - 1]
	var step := floori(elapsed / dt + _EPSILON) - 1  # -1: still the rim update
	var last := bounce_x.size() - 2  # the last step drawn
	if step > last:
		_put_away()
		return
	var centre := hoop.centre_column()
	if step >= 0 and not bounce_in_bounds(kind, step, centre):
		_put_away()
		return
	var here := from if step < 0 else bounce_point(kind, step, centre)
	if glide and step < last and bounce_in_bounds(kind, step + 1, centre):
		var u := elapsed / dt - (step + 1)
		here = here.lerp(bounce_point(kind, step + 1, centre), clampf(u, 0.0, 1.0))
	position = here


## The sprite's left edge, in whole px, at bounce step `step` for a hoop centred on `hoop_x`.
func _bounce_left(kind: Bounce, step: int, hoop_x: float) -> float:
	var across := bounce_directions[kind] * bounce_x[step] * table_scale
	return floorf(hoop_x + bounce_starts[kind] + across)


## The airball `elapsed` seconds after the rim update. Gliding, the first update goes straight
## from where the rim update left the ball (held, as for every shot) to the next table entry.
func _fall_at(elapsed: float, from: Vector2, shift: Vector2) -> void:
	if _done:
		return
	var rim := rim_frames[_round - 1]
	var dt := update_times[_round - 1]
	var last := table_y[_round - 1].size() - 2  # the last entry drawn
	var k := mini(rim + floori(elapsed / dt + _EPSILON), last)
	frame = k
	_recentre()
	var across := Vector2(shift.x, 0.0)
	var here := _table_point(k, k) + across
	if glide and k < last:
		var start := from if k == rim else here
		var u := clampf(elapsed / dt - (k - rim), 0.0, 1.0)
		here = start.lerp(_table_point(k + 1, k + 1) + across, u)
	position = here


## Hides the ball and emits _gone so bounce() / fall_past() can free it. Runs only once.
func _put_away() -> void:
	if _done:
		return
	_done = true
	_mode = _Mode.DONE
	hide()
	_gone.emit()


## Where the ball's middle is in BALL frame `art` of this round, from the frame's top-left corner.
func _art_centre(art: int) -> Vector2:
	var tex := sprite_frames.get_frame_texture(animation, art)
	if tex == null:
		return Vector2.ZERO
	return tex.get_size() / 2.0 - _centre_offset(tex)


## Shifts the sprite so the ball in the current frame is centred on the node.
func _recentre() -> void:
	var tex := sprite_frames.get_frame_texture(animation, frame)
	if tex != null:
		offset = _centre_offset(tex)
