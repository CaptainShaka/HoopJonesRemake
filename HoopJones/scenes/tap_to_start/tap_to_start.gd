class_name TapToStart
extends Control
## Web builds only: holds the loading screen with "TAP TO START" until the first tap.
##
## Browsers won't play sound until the player touches the page (Godot's web build turns its audio
## on at the first touch, click or key). Spending that tap here means the main menu shows up with
## its music already playing, like on the iPhone.

signal tapped

## AUTO shows it in web builds only; ALWAYS is handy for trying it on desktop.
enum Mode { AUTO, ALWAYS, NEVER }

@export var mode := Mode.AUTO
## The text fades down and back up once per this many seconds, to invite a tap.
@export var pulse_period := 1.2
## How far it fades at the bottom of each pulse (0 = invisible, 1 = no pulse).
@export var pulse_min_alpha := 0.35

var _pulse: Tween

@onready var _label: Label = $Text


## The rule on its own: whether TAP TO START is needed for a mode and platform.
static func needed_for(screen_mode: Mode, is_web: bool) -> bool:
	match screen_mode:
		Mode.ALWAYS:
			return true
		Mode.NEVER:
			return false
	return is_web


## Starts hidden; run() shows it.
func _ready() -> void:
	hide()


## While showing, takes every touch and emits tapped when a finger lifts or a key is pressed.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	# Act on the finger lifting, so the whole tap is spent here and its release can't land on the
	# menu underneath. Mouse clicks arrive as touches too ("Emulate Touch From Mouse").
	var touch := event as InputEventScreenTouch
	var key := event as InputEventKey
	if (touch and not touch.pressed) or (key and key.pressed and not key.echo):
		get_viewport().set_input_as_handled()
		tapped.emit()
	elif touch:
		# The press half of the tap.
		get_viewport().set_input_as_handled()


## Whether this build shows the screen (by `mode`, and whether it's a web build).
func is_needed() -> bool:
	return needed_for(mode, OS.has_feature("web"))


## Shows the screen and returns once the player has tapped (or pressed a key).
func run() -> void:
	_label.text = tr("TAP TO START")
	_label.modulate.a = 1.0
	show()
	_pulse = create_tween().set_loops()
	_pulse.tween_property(_label, "modulate:a", pulse_min_alpha, pulse_period / 2.0) \
			.set_trans(Tween.TRANS_SINE)
	_pulse.tween_property(_label, "modulate:a", 1.0, pulse_period / 2.0) \
			.set_trans(Tween.TRANS_SINE)
	await tapped
	_pulse.kill()
	hide()
