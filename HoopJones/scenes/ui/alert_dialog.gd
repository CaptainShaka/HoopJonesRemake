class_name AlertDialog
extends Control
## An iPhone OS 3 style alert (UIAlertView): the screen darkens (ios_dim.gdshader), and a glossy
## translucent navy box (ios_face.gdshader) shows a title, a message and one or two buttons, used
## for "Quit Game / Are you sure?" and "Refreshed Failed". Runs while the game is paused. Sizes,
## colours and the darkening are measured on the author's iPhone screenshot of Quit Game
## (2026-10-24); the left button is the darker cancel button, the right one the lighter default.
##
## Usage: var yes: bool = await $AlertDialog.ask("Quit Game", "Are you sure?", "No", "Yes")
## Returns true when the second (right-hand) button is pressed.

signal _answered(index: int)

@export_group("Layout")
## Measured on the author's iPhone screenshot of Quit Game (2026-10-24), in game pixels: the box is
## 276 wide, centred, 131 tall for a one-line message, centred on y 156.5.
@export var centre_y := 156.5
## Height of one line of the message (a guess: the screenshot has only one line).
@export var line_height := 19.0
## From the top of the message label to the buttons, less its lines (screenshot: buttons 81 px
## below the box's top), and below the buttons (8 px).
@export var button_gap := 19.0
@export var bottom_padding := 8.0
## Buttons: 7 px in from the box's sides, 127 x 42 each with 8 px between (screenshot). One button
## (Refreshed Failed) spans both; not seen on the phone yet.
@export var button_left := 7.0
@export var single_button_width := 262.0
@export var pair_button_width := 127.0
@export var pair_button_gap := 8.0
## Tint of a button's face while it's held down (not measured).
@export var pressed_tint := Color(0.75, 0.75, 0.75)

@export_group("Animation")
## Pops in from this size.
@export var start_scale := 0.85
@export var fade_in := 0.15
@export var fade_out := 0.2

@onready var _title: Label = $Box/Title
@onready var _message: Label = $Box/Message
@onready var _left: Button = $Box/Left
@onready var _right: Button = $Box/Right


## Starts hidden and keeps running while paused; wires the buttons and their pressed tint.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	_left.pressed.connect(func() -> void: _answered.emit(0))
	_right.pressed.connect(func() -> void: _answered.emit(1))
	for b in [_left, _right]:
		var face: CanvasItem = b.get_node("Face")
		b.button_down.connect(func() -> void: face.modulate = pressed_tint)
		b.button_up.connect(func() -> void: face.modulate = Color.WHITE)


## Shows the alert and waits for a tap. With `right` left "" there's one wide button. Returns
## true for the right-hand button.
func ask(title: String, message: String, left: String, right := "") -> bool:
	_title.text = title
	_message.text = message
	_left.text = left
	_right.visible = right != ""
	_right.text = right
	_left.position.x = button_left
	_left.size.x = single_button_width if right == "" else pair_button_width
	_right.position.x = button_left + pair_button_width + pair_button_gap
	_right.size.x = pair_button_width
	_layout()

	modulate.a = 0.0
	scale = Vector2.ONE * start_scale
	pivot_offset = size / 2.0
	show()
	var t := create_tween().set_parallel()
	t.tween_property(self, "modulate:a", 1.0, fade_in)
	var pop := t.tween_property(self, "scale", Vector2.ONE, fade_in)
	pop.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var index: int = await _answered
	var t2 := create_tween()
	t2.tween_property(self, "modulate:a", 0.0, fade_out)
	await t2.finished
	hide()
	return index == 1


## Grows the box to fit the message, keeping it centred on the screen.
func _layout() -> void:
	var box: Control = $Box
	var lines := maxi(1, _message.get_line_count())
	# From the line count, not the label's height: a Label is never shorter than one font line.
	var buttons_y := _message.position.y + lines * line_height + button_gap
	_left.position.y = buttons_y
	_right.position.y = buttons_y
	box.size.y = buttons_y + _left.size.y + bottom_padding
	box.position.y = centre_y - box.size.y / 2.0
