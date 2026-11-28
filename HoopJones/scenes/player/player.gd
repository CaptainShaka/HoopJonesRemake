class_name Player
extends AnimatedSprite2D
## One of the four shooters. A tap on its TapArea (or its key, see shoot_action) starts a throw;
## Game steps every player's throw together on one shared players tick (see step()), then the
## player snaps back to the idle pose (frame 0). A player holds one ball: shooting gives it up and
## the game hands it back with give_ball() once the ball is finished (scored, or a miss gone).
## Taps and key presses while the ball is away are ignored.
##
## The tap area is the TapArea child, a ReferenceRect (drawn in the editor only): drag or resize
## it in player.tscn. Every finger that comes down inside it is a tap, as in the original:
## several players can be tapped at once, and a second finger shoots the same player again while
## the first still rests on it. A finger sliding into it counts too, as in the original, so a
## finger dragged back and forth across the players shoots each one it passes over (once per
## entry, while that player holds its ball). Mouse clicks and drags arrive as touches because the
## project has "Emulate Touch From Mouse" on.

## The moment the player starts a shot (the tap; the throw itself starts on the next tick). A
## hook for tests.
signal shot
## The ball leaves the hands (the first shoot frame without it). Game launches the flying ball.
signal ball_released(player: Node2D)

## The throw, as the original steps it: a counter goes up by one on every players tick while the
## player is shooting, and the player shows frame `counter - 1`. The ball leaves the hands on the
## tick the counter reaches release_count (frame 4, the first frame without the ball), and the
## throw ends on the tick it reaches end_count: back to the idle pose (frame 0), counter 1. A tap
## doesn't move the counter, so after a throw the next one starts at frame 1 and releases on its
## 4th tick (120-160 ms after the tap, by where the free-running tick happens to be); the counter
## is reset to 0 at every round start, so each player's first throw of a round shows frame 0 for
## one tick and releases on its 5th (160-200 ms).
@export var release_count := 5
@export var end_count := 11
## Ball position at release, relative to the sprite centre (from the last frame still holding it).
@export var release_offset := Vector2(-13, -39)
## Input action that also shoots this player, like a tap. Set per player in game.tscn
## (shoot_1 ... shoot_4, left to right); the keys are in Project Settings > Input Map (1-4 on the
## top row or the numpad). Leave empty for taps only.
@export var shoot_action: StringName = &""
## Turn off to ignore taps (between rounds, during GET READY, etc.).
@export var can_shoot := true
## Debug: draw the tap area as a translucent box to check alignment.
@export var show_tap_area := false:
	set(value):
		show_tap_area = value
		queue_redraw()
@export var tap_area_fill := Color(1, 1, 0, 0.25)
@export var tap_area_outline := Color(1, 1, 0, 0.9)

## False from the moment this player shoots until the game hands the ball back.
var has_ball := true

var _shooting := false  # a throw is under way (set by a tap, cleared when the throw ends)
var _count := 0  # the throw counter; see release_count

@onready var _tap_area: ReferenceRect = $TapArea


## Puts the player in its idle pose (the frames are set by step(), not played).
func _ready() -> void:
	animation = &"shoot"
	stop()
	frame = 0


## Shoots on any finger that comes down inside the tap area, or slides into it, whatever other
## fingers are doing.
func _input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if touch and touch.pressed and _tap_rect().has_point(make_input_local(touch).position):
		try_shoot()
		return
	var drag := event as InputEventScreenDrag
	if drag:
		var local := make_input_local(drag) as InputEventScreenDrag
		var rect := _tap_rect()
		if rect.has_point(local.position) and not rect.has_point(local.position - local.relative):
			try_shoot()


## Draws the tap area box when show_tap_area is on.
func _draw() -> void:
	if show_tap_area and _tap_area:
		draw_rect(_tap_rect(), tap_area_fill)
		draw_rect(_tap_rect(), tap_area_outline, false, 1.0)


## Shoots on this player's key, and marks the key press handled if it did.
func _unhandled_input(event: InputEvent) -> void:
	if shoot_action != &"" and event.is_action_pressed(shoot_action) and try_shoot():
		get_viewport().set_input_as_handled()


## Shoots if allowed and holding the ball, and says whether it did.
func try_shoot() -> bool:
	if not can_shoot or not has_ball:
		return false
	_shoot()
	return true


## The game calls this when this player's last ball is finished.
func give_ball() -> void:
	has_ball = true


## Where the flying ball should start, in the parent's coordinates.
func release_point() -> Vector2:
	return position + release_offset


## One players tick (Game calls this for every player at once): advances a throw under way by one
## frame, releases the ball on release_count and ends the throw on end_count.
func step() -> void:
	if not _shooting:
		return
	_count += 1
	if _count >= end_count:
		_count = 1
		_shooting = false
	elif _count == release_count:
		ball_released.emit(self)
	frame = clampi(_count - 1, 0, sprite_frames.get_frame_count(animation) - 1)


## Back to the idle pose with no throw under way and the counter at 0, as the original does at the
## start and the end of every round. A throw cut off by the end of play stays frozen until then.
func reset_throw() -> void:
	_shooting = false
	_count = 0
	frame = 0


## Gives up the ball and marks the player as shooting; the throw starts on the next tick.
func _shoot() -> void:
	has_ball = false
	_shooting = true
	shot.emit()


## The tap area in the player's local coordinates (TapArea's rectangle).
func _tap_rect() -> Rect2:
	return Rect2(_tap_area.position, _tap_area.size)
