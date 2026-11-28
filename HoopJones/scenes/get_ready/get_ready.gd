class_name GetReady
extends Node2D
## The GET READY overlay, also used for GAME OVER.
##
## The fence panel fades in as it rises into place, "N NEEDED FOR LEVEL M" and "GET READY!" fade
## in one after the other and later out, then the panel fades out as it drops away. GAME OVER uses
## the same panel with "N NEEDED FOR LEVEL M" over "GAME OVER". A touch skips GET READY; during
## GAME OVER a touch does nothing, as in the original.
##
## The original starts each sequence in one go (at round 1's start, and at GAME OVER) and lets it
## run; Game decides when it ends (its state timers). Fades are linear; rises are a sine ease-out
## and drops a sine ease-in. The timings are the original's.

## The panel's centre at rest: the original draws text_box.png 480x269 (stretched from 256 px
## tall) with its top-left at (0, 51).
@export var panel_rest := Vector2(240, 185.5)
## How far below rest the panel starts, and drops back to.
@export var slide := 300.0

@export_group("GET READY")
## Panel fade in + rise.
@export var panel_in := 0.5
## The needed line and GET READY! fade in from these times over text_fade, and out from these.
@export var needed_in_at := 0.7
@export var get_ready_in_at := 0.9
@export var text_fade := 0.75
@export var needed_out_at := 3.2
@export var get_ready_out_at := 3.4
## Panel fades out and drops from panel_out_at over panel_out.
@export var panel_out_at := 4.15
@export var panel_out := 0.4

@export_group("GAME OVER")
## Panel fade in + rise; both lines fade in from game_over_text_in_at over game_over_text_fade.
@export var game_over_panel_in := 0.5
@export var game_over_text_in_at := 0.5
@export var game_over_text_fade := 0.75

## Set once a touch asks to skip the current GET READY; Game ends it.
var skipped := false

var _tween: Tween
var _skippable := false

@onready var _panel: Sprite2D = $Panel
@onready var _needed: Label = $Needed
@onready var _get_ready: Label = $GetReady
@onready var _game_over_label: Label = $GameOver


## Starts hidden until Game shows GET READY or GAME OVER.
func _ready() -> void:
	hide()


## A touch during GET READY sets `skipped` for Game. (GAME OVER ignores touches.)
func _unhandled_input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if touch == null or not touch.pressed or not visible:
		return
	if _skippable:
		get_viewport().set_input_as_handled()
		skipped = true
		_skippable = false


## Starts GET READY with `needed_line` (e.g. "150 NEEDED FOR LEVEL 2", or empty). Game ends it
## with clear() when its timer runs out or after a touch (`skipped`).
func play(needed_line: String) -> void:
	_start()
	_needed.text = needed_line
	_get_ready.show()
	var t := _tween
	t.tween_property(_panel, "modulate:a", 1.0, panel_in)
	_rise(t, panel_in)
	t.tween_property(_needed, "modulate:a", 1.0, text_fade).set_delay(needed_in_at)
	t.tween_property(_get_ready, "modulate:a", 1.0, text_fade).set_delay(get_ready_in_at)
	t.tween_property(_needed, "modulate:a", 0.0, text_fade).set_delay(needed_out_at)
	t.tween_property(_get_ready, "modulate:a", 0.0, text_fade).set_delay(get_ready_out_at)
	t.tween_property(_panel, "modulate:a", 0.0, panel_out).set_delay(panel_out_at)
	t.tween_property(_panel, "position:y", panel_rest.y + slide, panel_out) \
			.set_delay(panel_out_at).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	# The original takes a touch at any time. On the 3GS the first ~0.65 s ignored
	# touches while the court loaded; not recreated.
	_skippable = true


## Everything off at once (the original switches the panel and both lines off).
func clear() -> void:
	_stop()
	_skippable = false
	hide()


## The panel rises in, then both lines fade in. Stays until the caller moves on.
func show_game_over(needed_line: String) -> void:
	_start()
	_needed.text = needed_line
	_game_over_label.show()
	var t := _tween
	t.tween_property(_panel, "modulate:a", 1.0, game_over_panel_in)
	_rise(t, game_over_panel_in)
	for n in [_needed, _game_over_label]:
		t.tween_property(n, "modulate:a", 1.0, game_over_text_fade).set_delay(game_over_text_in_at)


## Resets the overlay for a new sequence (everything transparent, the panel below rest)
## and makes a fresh parallel tween for the caller to fill.
func _start() -> void:
	_stop()
	skipped = false
	_skippable = false
	for n in [_panel, _needed, _get_ready, _game_over_label]:
		n.modulate.a = 0.0
	_get_ready.hide()
	_game_over_label.hide()
	_panel.show()
	_panel.position = panel_rest + Vector2(0, slide)
	show()
	_tween = create_tween().set_parallel()


## Adds the panel's rise to its rest position to `t`, over `duration` seconds.
func _rise(t: Tween, duration: float) -> void:
	t.tween_property(_panel, "position:y", panel_rest.y, duration) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## Kills the running sequence, if any.
func _stop() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null
