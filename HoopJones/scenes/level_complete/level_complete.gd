class_name LevelComplete
extends Node2D
## LEVEL COMPLETE (WINNER! after the last level).
##
## The flaming basketball fades in as it rises into place and loops, the text fades in, then both
## fade out. The original starts all of it the moment LEVEL COMPLETE begins and lets it run, with
## these timings. Fades are linear, the rise a sine ease-out. The original also drops the flame
## away at 4.15 s, after it has already faded out, so that part isn't recreated. The flame loops
## at 30 fps (win_level_frames.tres), as in the original.

## The flame's centre at rest: the original draws it 227x248 with its top-left at (132, 0).
@export var flame_rest := Vector2(245.5, 124)
## How far below rest the flame starts.
@export var slide := 300.0
## Flame fade in + rise.
@export var flame_in := 0.5
## Text fades in from text_in_at over text_fade, out from out_at.
@export var text_in_at := 0.5
@export var text_fade := 0.75
@export var out_at := 3.0
## Flame fades out from out_at over flame_out.
@export var flame_out := 0.4

var _tween: Tween

@onready var _flame: AnimatedSprite2D = $Flame
@onready var _label: Label = $Text


## Starts hidden until Game calls show_complete().
func _ready() -> void:
	hide()


## Runs the whole sequence and hides this node at the end.
func show_complete(text := "") -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_label.text = text if text != "" else tr("LEVEL COMPLETE")
	_flame.modulate.a = 0.0
	_flame.position = flame_rest + Vector2(0, slide)
	_label.modulate.a = 0.0
	show()
	_flame.play()
	_tween = create_tween().set_parallel()
	_tween.tween_property(_flame, "modulate:a", 1.0, flame_in)
	_tween.tween_property(_flame, "position:y", flame_rest.y, flame_in) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_label, "modulate:a", 1.0, text_fade).set_delay(text_in_at)
	_tween.tween_property(_label, "modulate:a", 0.0, text_fade).set_delay(out_at)
	_tween.tween_property(_flame, "modulate:a", 0.0, flame_out).set_delay(out_at)
	_tween.finished.connect(func() -> void:
		_flame.stop()
		hide())
