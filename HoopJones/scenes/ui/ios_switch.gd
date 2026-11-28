@tool
extends Control
## An iPhone OS 3 style ON/OFF switch (94x27), drawn in code. Tap to flip; emits `toggled(on)`.

signal toggled(on: bool)

@export var on := true:
	set(v):
		on = v
		queue_redraw()

@export_group("Look")
@export var switch_size := Vector2(94, 27)
@export var font: Font = preload("res://assets/fonts/texgyreheros-bold.otf")
@export var font_size := 15
## Raises the text above the vertical centre by this share of the font size, for optical centring.
@export var baseline_shift := 0.36
## Width of the knob as a share of the whole switch.
@export var knob_share := 0.42
@export var corner_radius := 5
@export var on_color := Color(0.13, 0.42, 0.85)
@export var off_color := Color(0.93, 0.93, 0.93)
@export var track_border := Color(0.45, 0.45, 0.45)
@export var knob_color := Color(0.97, 0.97, 0.97)
@export var knob_border := Color(0.55, 0.55, 0.55)
@export var on_text_color := Color.WHITE
@export var off_text_color := Color(0.45, 0.45, 0.45)


## Sets the switch's size and makes it take taps.
func _ready() -> void:
	custom_minimum_size = switch_size
	mouse_filter = Control.MOUSE_FILTER_STOP


## A tap (left click) flips the switch and emits toggled.
func _gui_input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press and press.pressed and press.button_index == MOUSE_BUTTON_LEFT:
		on = not on
		toggled.emit(on)
		accept_event()


## Draws the track, the knob (right when ON, left when OFF) and the label beside it.
func _draw() -> void:
	var track := StyleBoxFlat.new()
	track.set_corner_radius_all(corner_radius)
	track.border_color = track_border
	track.set_border_width_all(1)
	track.bg_color = on_color if on else off_color
	draw_style_box(track, Rect2(Vector2.ZERO, size))

	var knob_w := size.x * knob_share
	var knob := StyleBoxFlat.new()
	knob.set_corner_radius_all(corner_radius)
	knob.bg_color = knob_color
	knob.border_color = knob_border
	knob.set_border_width_all(1)
	draw_style_box(knob, Rect2(Vector2(size.x - knob_w if on else 0.0, 0), Vector2(knob_w, size.y)))

	# The label sits in whichever side the knob isn't covering.
	var text := "ON" if on else "OFF"
	var text_area := Rect2(Vector2(0.0 if on else knob_w, 0), Vector2(size.x - knob_w, size.y))
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pos := Vector2(
			text_area.position.x + (text_area.size.x - w) / 2.0,
			size.y / 2.0 + font_size * baseline_shift)
	var color := on_text_color if on else off_text_color
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
