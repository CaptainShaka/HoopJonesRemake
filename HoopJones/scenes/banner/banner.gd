class_name Banner
extends Node2D
## Stopwatch + big text: "BACK IT UP!" between rounds, "TIME'S UP!" after the last one.
##
## The original starts the whole sequence the moment the round clock reaches 0, the same for both
## texts, and lets it run: the stopwatch fades in as it rises into place, the text fades in and
## later out, then the stopwatch fades out as it drops away. Each step has its own delay from that
## moment, all running side by side. Fades are linear; the rise is a sine ease-out and the drop a
## sine ease-in. The timings are the original's.

## The stopwatch's centre at rest: the original puts the 192x227 stopwatch's top-left at (138, 20).
@export var watch_rest := Vector2(234, 133.5)
## How far below rest the stopwatch starts, and drops back to.
@export var slide := 300.0
## Stopwatch fade in + rise.
@export var watch_in := 0.5
## Text fades in from text_in_at over text_fade, out from text_out_at.
@export var text_in_at := 0.5
@export var text_fade := 0.75
@export var text_out_at := 3.0
## Stopwatch fades out and drops from watch_out_at over watch_out.
@export var watch_out_at := 4.15
@export var watch_out := 0.4

var _tween: Tween

@onready var _watch: Sprite2D = $Stopwatch
@onready var _label: Label = $Text


## Starts hidden until Game calls show_text().
func _ready() -> void:
	hide()


## Runs the whole sequence with `text` and hides the banner at the end. The tween belongs to this
## node, so it stands still while the game is paused.
func show_text(text: String) -> void:
	_stop()
	_label.text = text
	_label.modulate.a = 0.0
	_watch.modulate.a = 0.0
	_watch.position = watch_rest + Vector2(0, slide)
	show()
	_tween = create_tween().set_parallel()
	_tween.tween_property(_watch, "modulate:a", 1.0, watch_in)
	_tween.tween_property(_watch, "position:y", watch_rest.y, watch_in) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_label, "modulate:a", 1.0, text_fade).set_delay(text_in_at)
	_tween.tween_property(_label, "modulate:a", 0.0, text_fade).set_delay(text_out_at)
	_tween.tween_property(_watch, "modulate:a", 0.0, watch_out).set_delay(watch_out_at)
	_tween.tween_property(_watch, "position:y", watch_rest.y + slide, watch_out) \
			.set_delay(watch_out_at).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.finished.connect(hide)


## Gone at once, no fade or drop. A touch does this to BACK IT UP once the court has changed
## (as the original switches both off).
func cut() -> void:
	_stop()
	hide()


## Kills the running sequence, if any.
func _stop() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null
