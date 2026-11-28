class_name Hoop
extends AnimatedSprite2D
## The hoop: slides left and right across the top of the court, bouncing at the edges. It also
## owns the hoop-side animations: the ball dropping through the net ("swish"), the electrified
## bonus backboard and the ball-over-rim overlay. As in the original, all three step together on
## one 54 ms basket tick (see _basket_tick), not on their own timers.
##
## The node origin is the top-centre of the backboard (see `offset` in hoop.tscn). Per-round
## lists have one entry per round (first = round 1); Game checks they cover every round. The rim
## point and overlay position are read from the art at run time (see _find_ball_in_art).

## The lit board's state: off, just lit by a bonus basket (the next
## tick restarts the lightning), on, or turning off after a miss (the next tick turns it off).
enum Board { OFF, ON, LIGHTING, TURNING_OFF }

# Per-round cache: the ball's bounding box in INNET frame 1.
static var _ball_in_art := {}

@export_group("Movement")
## Movement speed in 480x320 px/s. Game sets it per level.
@export var speed := 108.5
## Gap kept between the backboard and the screen edges, in pixels.
@export var edge_margin := 0.0
## The hoop only moves while play is running; it waits centred during GET READY.
@export var moving := false
## Which way the hoop sets off at the start of a level. Each round re-centres it and, when this
## is Random, re-picks the direction (matches the original: a fresh rand()%2 every round).
@export_enum("Left:-1", "Right:1", "Random:0") var start_direction := 0

@export_group("Points pop-up")
@export var popup_scene: PackedScene
## Where the pop-up's box sits, per round, from the board's top-left corner: the original draws
## it at the hoop sprite's position plus (0, 0), (-2, 0), (-4, -2) in rounds 1, 2, 3. Matches the
## author's iPhone screenshots of rounds 1 and 3 to a pixel.
@export var popup_offsets: Array[Vector2] = [Vector2(0, 0), Vector2(-2, 0), Vector2(-4, -2)]

@export_group("State")
## Which round's hoop is shown (1 = closest/largest). Picks the matching size.
@export_range(1, 1, 1, "or_greater") var round_number := 1:
	set(value):
		round_number = value
		if is_node_ready():
			_apply_round()
## Bonus mode: the electrified backboard is on. Setting it true (Game does on every bonus basket)
## lights it again: from the next basket tick the lightning plays once from light_first_frame and
## then holds the plain lit board. Setting it false turns it straight off (a new round; a miss
## goes through miss() instead).
@export var bonus := false:
	set(value):
		if value:
			_board = Board.LIGHTING
		else:
			_board = Board.OFF
			if is_node_ready():
				_light_board.hide()
	get:
		return _board != Board.OFF
## The basket animations step only while this is on: the original runs them during play only, so
## the tick starts from a full 54 ms when play starts. Game turns it on with play and off when the
## hoop stops after the round.
@export var animating := false

@export_group("Basket animations")
## Seconds between basket ticks. The original steps the net, the lit board and BALLOV together
## every 54 ms.
@export var basket_tick := 0.054
## Each bonus basket restarts the lightning from this LIGHTBK frame. It then steps once through to
## the last frame, the plain lit board, and holds it until a miss or the end of the round.
## About 0.5 s of lightning after each bonus basket, then the board stays blue with no lightning.
@export var light_first_frame := 2

## Position between the two edges: 0 = far left, 1 = far right. Read/set by the debug menu.
var travel: float:
	get:
		return inverse_lerp(_min_x(), _max_x(), position.x)
	set(value):
		position.x = lerpf(_min_x(), _max_x(), clampf(value, 0.0, 1.0))
## -1 = moving left, +1 = moving right.
var direction: float:
	get:
		return _direction
	set(value):
		_direction = 1.0 if value > 0.0 else -1.0

var _board := Board.OFF
var _basket := false  # the ball is dropping through the net
var _net_step := 0  # net animation step, 1 at the basket
var _ball_over_on := false  # BALLOV is playing over the lit board
var _tick_left := 0.0  # seconds to the next basket tick
var _popup: PointsPopup
var _direction := -1.0

@onready var _light_board: AnimatedSprite2D = $LightBoard
@onready var _ball_over: AnimatedSprite2D = $BallOver


## The centre point of `rect`.
static func _centre(rect: Rect2i) -> Vector2:
	return Vector2(rect.position) + Vector2(rect.size) / 2.0


## Centres the hoop, adds the points pop-up, applies the current round and clears the basket.
func _ready() -> void:
	# Moves ahead of Game every frame: the original moves the hoop before it steps the balls, so a
	# ball reaching the rim is judged against this frame's hoop.
	process_priority = -1
	reset_to_centre()
	_popup = popup_scene.instantiate()
	add_child(_popup)
	_apply_round()
	clear_basket()


## Constant speed with a hard bounce at each edge (a triangle wave, not a lerp or ease). The part
## of a step that goes past an edge is carried back the other way, so no distance is lost at a
## bounce: the hoop stays on the original's schedule.
func _process(delta: float) -> void:
	if not moving:
		return
	var moved := _travel(position.x, _direction, speed * delta)
	position.x = moved.x
	_direction = moved.y


## The basket tick runs in the physics step, ahead of the frame's ball flights, so a shot judged
## this frame is first seen by the next tick: the original steps the basket animations, then the
## pop-up (shown while a basket is in progress), then the balls.
func _physics_process(delta: float) -> void:
	if not animating:
		return
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left += basket_tick
		_basket_tick()
	_popup.visible = _basket


## Called by Game: reports any round whose art the hoop can't read.
func check_rounds(count: int) -> void:
	for r in range(1, count + 1):
		if not sprite_frames.has_animation(_round_anim(r)) or not _find_ball_in_art(r).has_area():
			push_error("Hoop: can't find the ball in the swish frames for round %d." % r)


## The point (in the parent's coordinates) where a ball should arrive to drop in.
func rim_point() -> Vector2:
	return position + _rim_offset()


## The hoop's centre column, in whole pixels: H = int(hoop left + 0.5 x width), which
## the rim bounce steps from.
func centre_column() -> float:
	return floorf(position.x)


## The width of this round's hoop frame (81 / 69 / 57 px).
func width() -> float:
	return _frame_width()


## Back to the middle, facing the start direction, ready for the next round.
func reset_to_centre() -> void:
	position.x = Screen.size().x / 2.0
	_direction = float(start_direction) if start_direction != 0 else (1.0 if randf() < 0.5 else -1.0)


## The points number for the basket just made. It shows from the next physics step until the net
## animation ends (see _physics_process).
func show_points(points: int, basket: ShotRules.Basket) -> void:
	_popup.set_basket(points, basket)


## A basket: the ball drops through the net. INNET frame 1 (the ball in the rim) shows at once,
## then each basket tick steps on to the empty net and back to frame 0, as in the original.
func play_swish() -> void:
	_basket = true
	_net_step = 1
	frame = 1


## A miss: the original turns a lit board off on the tick after next (it moves to "turning off"
## only once it is fully on).
func miss() -> void:
	if _board == Board.ON:
		_board = Board.TURNING_OFF


## A new round: everything back to rest at once and the tick restarted, as in the original.
func clear_basket() -> void:
	_board = Board.OFF
	_basket = false
	_net_step = 0
	_ball_over_on = false
	_tick_left = basket_tick
	frame = 0
	if is_node_ready():
		_light_board.hide()
		_ball_over.hide()
		_popup.hide()


## Moves `dist` px from `x` heading `dir` (-1 or +1), bouncing off the edges as often as needed
## (so a big frame hitch can't push the hoop off screen). Returns (new x, new direction).
func _travel(x: float, dir: float, dist: float) -> Vector2:
	var min_x := _min_x()
	var max_x := _max_x()
	if max_x <= min_x:
		# No room to move; only with a hoop wider than the screen.
		return Vector2(min_x, dir)
	while dist > 0.0:
		var room := (max_x - x) if dir > 0.0 else (x - min_x)
		if dist < room:
			x += dist * dir
			dist = 0.0
		else:
			x += room * dir
			dist -= room
			dir = -dir
	return Vector2(x, dir)


## One step of the basket animations, in the original's order.
func _basket_tick() -> void:
	var anim := _round_anim()
	var net_last := sprite_frames.get_frame_count(anim) - 1
	var over_last := _ball_over.sprite_frames.get_frame_count(anim) - 1
	var light_last := _light_board.sprite_frames.get_frame_count(anim) - 1
	if _basket:
		# A basket while the board is lit: BALLOV (the ball cut out) plays over the board, which
		# would otherwise cover the ball in the net.
		if _net_step == 1 and _board != Board.OFF:
			_ball_over.frame = 0
			_ball_over_on = true
			_ball_over.show()
		_net_step += 1
		if _net_step > net_last:
			_basket = false
			_net_step = 0
			frame = 0
		else:
			frame = mini(frame + 1, net_last)
		if _ball_over.frame >= over_last:
			_ball_over.frame = 0
			_ball_over_on = false
			_ball_over.hide()
	else:
		_ball_over.hide()
	_light_board.hide()
	if _board == Board.OFF:
		return
	_light_board.show()
	match _board:
		Board.ON:
			_light_board.frame = mini(_light_board.frame + 1, light_last)
		Board.LIGHTING:
			_light_board.frame = mini(light_first_frame, light_last)
			_board = Board.ON
		Board.TURNING_OFF:
			_board = Board.OFF
	if _ball_over_on:
		_ball_over.frame = mini(_ball_over.frame + 1, over_last)


## Switches the hoop, lit board and ball-over overlay to this round's art, and lines up the
## overlay and the points pop-up for this round's hoop size.
func _apply_round() -> void:
	var anim := _round_anim()
	animation = anim
	frame = 0
	var half_width := _frame_width() / 2.0
	# The overlays use centered = false, so `offset` is their top-left corner in hoop space.
	_light_board.animation = anim
	_light_board.offset = Vector2(-half_width, 0)
	_ball_over.animation = anim
	# BALLOV: centred on the ball sideways, top edge level with the ball's top.
	var ball := _find_ball_in_art(round_number)
	var over_width := _ball_over.sprite_frames.get_frame_texture(anim, 0).get_width()
	_ball_over.offset = Vector2(
			-half_width + _centre(ball).x - over_width / 2.0, ball.position.y)
	if _popup:
		var i := clampi(round_number - 1, 0, popup_offsets.size() - 1)
		_popup.place(Vector2(-half_width, 0) + popup_offsets[i])


## Where the ball sits in the rim, relative to the hoop origin (top-centre of the board).
func _rim_offset() -> Vector2:
	var ball := _find_ball_in_art(round_number)
	return _centre(ball) - Vector2(_frame_width() / 2.0, 0.0)


## Finds the ball in the swish animation's second frame by colour: the only orange in a hoop
## frame (the rim and board edge are red, the net white).
func _find_ball_in_art(r: int) -> Rect2i:
	var anim := _round_anim(r)
	if _ball_in_art.has(anim):
		return _ball_in_art[anim]
	var rect := Rect2i()
	if sprite_frames.has_animation(anim) and sprite_frames.get_frame_count(anim) > 1:
		var image := sprite_frames.get_frame_texture(anim, 1).get_image()
		for y in image.get_height():
			for x in image.get_width():
				# The art is prepared premultiplied (the "premultiply" stub field, as the original's
				# engine draws it): undo that so a half-transparent edge pixel keeps its real colour.
				var c := image.get_pixel(x, y)
				if c.a > 0.0:
					c = Color(c.r / c.a, c.g / c.a, c.b / c.a, c.a)
				var orange := (c.a > 0.5 and c.h > 0.02 and c.h < 0.08
						and c.s > 0.45 and c.v > 0.45)
				if not orange:
					continue
				if not rect.has_area():
					rect = Rect2i(x, y, 1, 1)
				else:
					rect = rect.expand(Vector2i(x + 1, y + 1)).expand(Vector2i(x, y))
	_ball_in_art[anim] = rect
	return rect


## The animation name for round `r` ("round1", "round2", ...).
func _round_anim(r := round_number) -> StringName:
	return StringName("round%d" % r)


## Edges come from the current frame's width, since the hoop narrows each round (81/69/57 px)
## as the camera pulls back.
func _min_x() -> float:
	return _frame_width() / 2.0 + edge_margin


## The furthest right the hoop's centre can go (see _min_x).
func _max_x() -> float:
	return Screen.size().x - _frame_width() / 2.0 - edge_margin


## Width in px of round `r`'s hoop frame; 0 if that round has no art.
func _frame_width(r := round_number) -> float:
	var tex := sprite_frames.get_frame_texture(_round_anim(r), 0)
	return float(tex.get_width()) if tex else 0.0
