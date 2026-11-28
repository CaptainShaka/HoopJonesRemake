class_name GameClock
extends Node
## The game's clock: game time, which stops while the game is paused (How To Play, the quit
## dialog), and the waits the game's states run on. Game adds one as a child.
##
## A wait returns at the start of the frame after the one that reached its moment, before
## anything else in the frame moves, as in the original: there a state's timer running out asks
## for the next state, and the change comes at the start of the next frame.

## Emitted at the start of every frame, before anything is processed (the tree's process_frame).
## The waits listen to it rather than to the tree's signal, so a wait still going when the game
## is freed just ends with it.
signal frame_started

## Seconds within which a moment counts as reached. Frames of 1/60 s add up to a hair under a
## whole number of seconds in floating point; the original's timers run out on that frame.
const EPSILON := 0.000001

var _time := 0.0  # follows Engine.time_scale, unlike the system clock


## Counts each frame before anything else in the game runs, so all of a frame's processing sees
## that frame's time.
func _init() -> void:
	process_priority = -2


func _ready() -> void:
	get_tree().process_frame.connect(_on_process_frame)


func _process(delta: float) -> void:
	_time += delta


## Game time in seconds.
func now() -> float:
	return _time


## True once the clock has reached `moment` (within EPSILON).
func reached(moment: float) -> bool:
	return _time >= moment - EPSILON


## Waits `seconds` of game time; returns at once for 0 or less.
func wait(seconds: float) -> void:
	await wait_until(_time, seconds)


## Waits until `offset` seconds after `t0` (no-op if that moment has passed). Measured from t0,
## not from the call, so waits in a row don't drift.
func wait_until(t0: float, offset: float) -> void:
	while not reached(t0 + offset):
		await frame_started


func _on_process_frame() -> void:
	frame_started.emit()
