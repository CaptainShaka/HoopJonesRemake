class_name OnScreenKeyboard
extends Control
## A modern iPhone-style landscape keyboard, drawn by the game, for typing the name on the New Top
## 10 Score screen on every device (LeaderboardEntry.keyboard_mode). A computer's keyboard types
## into the box as well.
##
## A deliberate modernisation: the original used the iPhone OS 3 keyboard of 2009. This one follows
## today's iPhone keyboard instead: flat rounded keys, lower-case letters until Shift, a letter that
## pops up above the finger, a blue Done, and a dark or light look (dark by default, to suit the
## blue New Top 10 Score screen). Its colours are the modern iPhone keyboard's, approximated.
##
## The whole keyboard is drawn here in _draw() and takes its own taps, so the look and the touch
## rules live in one place. press() is what a tap on a key does.

## Tapped Done (only possible with something in the field).
signal done
## A key changed the target's text. Setting LineEdit.text from code doesn't emit its own
## text_changed, so whoever checks the text listens to this too.
signal changed

enum Page { LETTERS, NUMBERS, SYMBOLS }
enum Kind { CHARACTER, SPACE, FUNCTION, SHIFT, BACKSPACE, DONE }

const KEY_SHIFT := "shift"
const KEY_BACKSPACE := "backspace"
const KEY_MODE := "mode"          # 123 / ABC
const KEY_SYMBOLS := "symbols"    # #+= / 123, where Shift is on the number pages
const KEY_SPACE := " "
const KEY_DONE := "done"

## The field the keys type into.
@export var target: LineEdit:
	set(value):
		target = value
		_auto_shift()

@export_group("Keys")
## Letter rows, top to bottom. The last row sits between Shift and Backspace.
@export var letter_rows: PackedStringArray = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
## The 123 page and its #+= page. On these the last row has fewer, wider keys that share the
## letters' last-row span.
@export var number_rows: PackedStringArray = ["1234567890", "-/:;()$&@\"", ".,?!'"]
@export var symbol_rows: PackedStringArray = ["[]{}#%^*+=", "_\\|~<>€£¥•", ".,?!'"]
@export var mode_label_letters := "123"
@export var mode_label_numbers := "ABC"
@export var symbols_label := "#+="
@export var numbers_label := "123"
@export var space_label := "space"
@export var done_label := "done"
## Shift comes on by itself when the field is empty or ends in a space. Tapping it turns it off or
## on for the next letter; tapping it twice in a row within caps_lock_tap turns on caps lock,
## which stays until Shift is tapped again.
@export var auto_capitalize := true
@export var caps_lock_tap := 0.35
## Holding Backspace keeps deleting, after backspace_repeat_delay, every backspace_repeat_interval.
@export var backspace_repeat_delay := 0.5
@export var backspace_repeat_interval := 0.1

@export_group("Layout")
## A character key, and the distance from one key to the next (x) and one row to the next (y).
@export var key_size := Vector2(42, 32)
@export var key_pitch := Vector2(48, 40)
## Top of the first row, from the top of the keyboard.
@export var top_padding := 6.0
## Shift and Backspace: their width, and their gap from the screen edge.
@export var side_key_width := 54.0
@export var side_padding := 3.0
## Bottom row: 123 and done widths, their gap from the screen edge, and the gap to the space bar.
@export var mode_key_width := 88.0
@export var done_key_width := 88.0
@export var bottom_side_padding := 4.0
@export var bottom_gap := 8.0
@export var corner_radius := 5.0
## Lines per rounded corner.
@export var corner_segments := 5
## The letter that pops up above a held key: how much wider than the key, how far above the key's
## top it reaches, and its font size.
@export var popup_extra_width := 14.0
@export var popup_rise := 40.0
@export var popup_font_size := 32

@export_group("Look")
## Dark (the default, to suit the New Top 10 Score screen) or light, like the iPhone's two
## keyboard looks.
@export var dark := true
@export var letter_font: Font
@export var label_font: Font
@export var letter_font_size := 22
@export var label_font_size := 15
## The fonts' capital height as a share of the font size, to centre labels on their capitals.
@export var cap_height := 0.72
## The colours for each look: background, character keys, function keys (Shift, Backspace, 123,
## a greyed-out done), the line under every key, labels, a greyed-out done's label, done, and a
## lit Shift.
@export var dark_colors: Dictionary[String, Color] = {
	background = Color("2b2b2d"), key = Color("6b6b6e"), function_key = Color("464649"),
	key_shadow = Color(0, 0, 0, 0.5), text = Color.WHITE, disabled_text = Color("8e8e93"),
	done_key = Color("0a84ff"), done_text = Color.WHITE,
	shift_on = Color("ebebf0"), shift_on_text = Color.BLACK,
}
@export var light_colors: Dictionary[String, Color] = {
	background = Color("d1d3d9"), key = Color.WHITE, function_key = Color("acb1b9"),
	key_shadow = Color("898a8d"), text = Color.BLACK, disabled_text = Color("8e8e93"),
	done_key = Color("007aff"), done_text = Color.WHITE,
	shift_on = Color.WHITE, shift_on_text = Color.BLACK,
}

var _shift := false
var _caps_lock := false
var _last_shift_tap := -1.0
var _page := Page.LETTERS
var _keys: Array[Dictionary] = []   # {rect, kind, key, label, row}
var _held := -1                      # index in _keys of the key under the finger
var _repeat: Timer


## Sets up the Backspace repeat timer, follows the target's text, and lays out the keys.
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE   # taps mustn't take focus from the name field
	_repeat = Timer.new()
	_repeat.one_shot = true
	_repeat.timeout.connect(_on_repeat)
	add_child(_repeat)
	if target:
		target.text_changed.connect(func(_t: String) -> void:
			_auto_shift()
			_layout()
		)
	_layout()


## Shift, the page keys and Backspace act as the finger goes down (Backspace keeps going while
## held); a character, space or done is typed when the finger lifts, and it's the key under the
## finger at that moment that counts.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_held = _key_at(event.position)
			if _held >= 0 and _acts_on_down(_keys[_held].kind):
				var key: String = _keys[_held].key
				press(key)
				if key == KEY_BACKSPACE:
					_held = _key_at(event.position)
					_repeat.start(backspace_repeat_delay)
				else:
					_held = -1
		else:
			_repeat.stop()
			if _held >= 0 and not _acts_on_down(_keys[_held].kind):
				press(_keys[_held].key)
			_held = -1
		queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and _held >= 0:
		var under := _key_at(event.position)
		if _keys[_held].kind == Kind.BACKSPACE:
			if under != _held:
				_repeat.stop()
				_held = -1
		elif under >= 0 and not _acts_on_down(_keys[under].kind):
			_held = under
		queue_redraw()
		accept_event()


## Draws the background, every key, and the pop-up over a held character key.
func _draw() -> void:
	var c := _colors()
	draw_rect(Rect2(Vector2.ZERO, size), c.background)
	for i in _keys.size():
		_draw_key(_keys[i], i == _held)
	if _held >= 0 and _keys[_held].kind == Kind.CHARACTER:
		_draw_popup(_keys[_held])


## Shows the keyboard on the letters, Shift set for the next letter if the field calls for it.
func open() -> void:
	_page = Page.LETTERS
	_held = -1
	_caps_lock = false
	_auto_shift()
	_layout()
	show()


## What a key does. `key` is the character to type, or a KEY_* name.
func press(key: String) -> void:
	var before := target.text if target else ""
	match key:
		KEY_SHIFT:
			_tap_shift()
		KEY_MODE:
			_page = Page.LETTERS if _page != Page.LETTERS else Page.NUMBERS
			_auto_shift()
		KEY_SYMBOLS:
			_page = Page.SYMBOLS if _page == Page.NUMBERS else Page.NUMBERS
		KEY_BACKSPACE:
			if target and not target.text.is_empty():
				target.text = target.text.left(-1)
				target.caret_column = target.text.length()
		KEY_DONE:
			if can_submit():
				done.emit()
		_:
			_type(key)
	if key != KEY_SHIFT:
		# Caps lock takes two Shift taps in a row, with nothing typed between.
		_last_shift_tap = -1.0
	if target and target.text != before:
		_auto_shift()
		changed.emit()
	_layout()


## done only works with something in the field.
func can_submit() -> bool:
	return target != null and not target.text.is_empty()


## Whether the next letter comes out as a capital.
func is_upper() -> bool:
	return _shift or _caps_lock


## Whether caps lock is on.
func is_caps_lock() -> bool:
	return _caps_lock


## Shift: off with caps lock on; on to caps lock when tapped again quickly; otherwise flips.
func _tap_shift() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _caps_lock:
		_caps_lock = false
		_shift = false
	elif _last_shift_tap >= 0.0 and now - _last_shift_tap <= caps_lock_tap:
		_caps_lock = true
		_shift = true
	else:
		_shift = not _shift
	_last_shift_tap = now


## Types `key` into the target, as a capital with Shift or caps lock. Stops at the target's
## max_length.
func _type(key: String) -> void:
	if target == null:
		return
	if target.max_length > 0 and target.text.length() >= target.max_length:
		return
	target.text += key.to_upper() if is_upper() else key.to_lower()
	target.caret_column = target.text.length()


## Shift follows the field: on for the first letter and after a space, off otherwise. Caps lock
## stays on until Shift is tapped.
func _auto_shift() -> void:
	if _caps_lock:
		_shift = true
		return
	if not auto_capitalize or target == null:
		_shift = false
		return
	_shift = _page == Page.LETTERS and (target.text.is_empty() or target.text.ends_with(" "))


## Works out every key's rectangle for the current page and redraws.
func _layout() -> void:
	_keys.clear()
	var rows := letter_rows
	if _page == Page.NUMBERS:
		rows = number_rows
	elif _page == Page.SYMBOLS:
		rows = symbol_rows
	var gap := key_pitch.x - key_size.x
	for r in rows.size():
		var chars := rows[r]
		var y := top_padding + r * key_pitch.y
		# Keys are key_size wide and centred, except a last row shorter than the letters' last row:
		# its keys widen to fill the same span (the number pages' . , ? ! ').
		var span_keys := chars.length()
		if r == rows.size() - 1 and r < letter_rows.size():
			span_keys = maxi(span_keys, letter_rows[r].length())
		var span := span_keys * key_pitch.x - gap
		var w := (span - (chars.length() - 1) * gap) / chars.length()
		var x := (size.x - span) / 2.0
		for k in chars.length():
			var c := chars[k]
			# Letters show in the case they'll type in, as on today's iPhone.
			var label := c.to_upper() if is_upper() else c
			var rect := Rect2(round(x + k * (w + gap)), y, round(w), key_size.y)
			_add(rect, Kind.CHARACTER, c, label, r)
		if r == rows.size() - 1:
			var left := Rect2(side_padding, y, side_key_width, key_size.y)
			if _page == Page.LETTERS:
				_add(left, Kind.SHIFT, KEY_SHIFT, "", r)
			else:
				var label := symbols_label if _page == Page.NUMBERS else numbers_label
				_add(left, Kind.FUNCTION, KEY_SYMBOLS, label, r)
			var right_x := size.x - side_padding - side_key_width
			var right := Rect2(right_x, y, side_key_width, key_size.y)
			_add(right, Kind.BACKSPACE, KEY_BACKSPACE, "", r)
	var bottom_y := top_padding + rows.size() * key_pitch.y
	var mode := Rect2(bottom_side_padding, bottom_y, mode_key_width, key_size.y)
	var done_rect := Rect2(
			size.x - bottom_side_padding - done_key_width, bottom_y, done_key_width, key_size.y)
	var space_x := mode.end.x + bottom_gap
	var space := Rect2(space_x, bottom_y, done_rect.position.x - bottom_gap - space_x, key_size.y)
	var mode_label := mode_label_letters if _page == Page.LETTERS else mode_label_numbers
	_add(mode, Kind.FUNCTION, KEY_MODE, mode_label, rows.size())
	_add(space, Kind.SPACE, KEY_SPACE, space_label, rows.size())
	_add(done_rect, Kind.DONE, KEY_DONE, done_label, rows.size())
	queue_redraw()


## Adds one key to the layout.
func _add(rect: Rect2, kind: Kind, key: String, label: String, row: int) -> void:
	_keys.append({ rect = rect, kind = kind, key = key, label = label, row = row })


## Whether keys of this kind act as the finger goes down (Shift, page keys, Backspace).
func _acts_on_down(kind: Kind) -> bool:
	return kind == Kind.SHIFT or kind == Kind.FUNCTION or kind == Kind.BACKSPACE


## Backspace held: deletes again, and keeps repeating every backspace_repeat_interval until
## the field is empty.
func _on_repeat() -> void:
	press(KEY_BACKSPACE)
	if target and not target.text.is_empty():
		for i in _keys.size():
			if _keys[i].kind == Kind.BACKSPACE:
				_held = i
		_repeat.start(backspace_repeat_interval)
	queue_redraw()


## Index in _keys of the key at `pos`, or -1 for none.
func _key_at(pos: Vector2) -> int:
	for i in _keys.size():
		if _keys[i].rect.has_point(pos):
			return i
	return -1


## The colours of the current look.
func _colors() -> Dictionary[String, Color]:
	return dark_colors if dark else light_colors


## Draws one key: the line under it, its flat face and its label or icon. A held function key
## takes the character keys' colour, as on the iPhone; a held character key shows its pop-up
## instead (drawn after every key).
func _draw_key(k: Dictionary, held: bool) -> void:
	var c := _colors()
	var rect: Rect2 = k.rect
	var face: Color = c.key
	var text: Color = c.text
	match k.kind:
		Kind.FUNCTION, Kind.BACKSPACE:
			face = c.key if held else c.function_key
		Kind.SHIFT:
			if is_upper():
				face = c.shift_on
				text = c.shift_on_text
			else:
				face = c.key if held else c.function_key
		Kind.DONE:
			if can_submit():
				face = c.done_key
				text = c.done_text
			else:
				face = c.function_key
				text = c.disabled_text
	draw_colored_polygon(_rounded(rect.position + Vector2(0, 1), rect.size), c.key_shadow)
	draw_colored_polygon(_rounded(rect.position, rect.size), face)
	match k.kind:
		Kind.CHARACTER:
			_label(rect, k.label, letter_font, letter_font_size, text)
		Kind.SPACE, Kind.FUNCTION, Kind.DONE:
			_label(rect, k.label, label_font, label_font_size, text)
		Kind.SHIFT:
			_shift_icon(rect, text)
		Kind.BACKSPACE:
			_backspace_icon(rect, text, face)


## The pop-up over a held character key: a wider key-coloured shape reaching popup_rise above the
## key, joined to it, with the letter larger near its top.
func _draw_popup(k: Dictionary) -> void:
	var c := _colors()
	var rect: Rect2 = k.rect
	var top := Rect2(
			rect.position.x - popup_extra_width / 2.0, rect.position.y - popup_rise,
			rect.size.x + popup_extra_width, popup_rise + corner_radius)
	# Keep it on the keyboard's width.
	top.position.x = clampf(top.position.x, 0.0, size.x - top.size.x)
	for shape in [_rounded(top.position, top.size), _rounded(rect.position, rect.size)]:
		var shadow := PackedVector2Array()
		for p in shape:
			shadow.append(p + Vector2(0, 1))
		draw_colored_polygon(shadow, c.key_shadow)
	draw_colored_polygon(_rounded(top.position, top.size), c.key)
	draw_colored_polygon(_rounded(rect.position, rect.size), c.key)
	draw_rect(Rect2(rect.position.x, rect.position.y - corner_radius, rect.size.x,
			corner_radius * 2.0), c.key)
	var letter := Rect2(top.position, Vector2(top.size.x, popup_rise - corner_radius))
	_label(letter, k.label, letter_font, popup_font_size, c.text)


## A label centred on its capitals.
func _label(rect: Rect2, text: String, font: Font, font_size: int, color: Color) -> void:
	if font == null:
		font = ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pos := Vector2(
			round(rect.get_center().x - w / 2.0),
			round(rect.get_center().y + cap_height * font_size / 2.0))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


## Shift: an arrow, outlined when off, filled when on, and with a bar under it for caps lock.
func _shift_icon(rect: Rect2, color: Color) -> void:
	var c := rect.get_center() + Vector2(0, -1)
	var arrow := PackedVector2Array([
		Vector2(0, -8), Vector2(8.5, 1.5), Vector2(3.5, 1.5), Vector2(3.5, 7),
		Vector2(-3.5, 7), Vector2(-3.5, 1.5), Vector2(-8.5, 1.5),
	])
	for i in arrow.size():
		arrow[i] += c
	if is_upper():
		draw_colored_polygon(arrow, color)
	else:
		var outline := arrow.duplicate()
		outline.append(outline[0])
		draw_polyline(outline, color, 1.5, true)
	if _caps_lock:
		draw_rect(Rect2(c.x - 3.5, c.y + 9, 7, 2), color)


## Backspace: an outlined tag pointing left with an x in it.
func _backspace_icon(rect: Rect2, color: Color, _face: Color) -> void:
	var c := rect.get_center()
	var tag := PackedVector2Array([
		Vector2(-11, 0), Vector2(-4.5, -7), Vector2(11, -7), Vector2(11, 7), Vector2(-4.5, 7),
		Vector2(-11, 0),
	])
	for i in tag.size():
		tag[i] += c
	draw_polyline(tag, color, 1.5, true)
	var x := c + Vector2(3, 0)
	draw_line(x + Vector2(-3.5, -3.5), x + Vector2(3.5, 3.5), color, 1.5, true)
	draw_line(x + Vector2(-3.5, 3.5), x + Vector2(3.5, -3.5), color, 1.5, true)


## Outline points of a rounded rectangle at `pos`, `sz` in size, with corner_radius corners.
func _rounded(pos: Vector2, sz: Vector2) -> PackedVector2Array:
	var r := minf(corner_radius, minf(sz.x, sz.y) / 2.0)
	var pts := PackedVector2Array()
	var centres := [
		pos + Vector2(sz.x - r, r),
		pos + Vector2(sz.x - r, sz.y - r),
		pos + Vector2(r, sz.y - r),
		pos + Vector2(r, r),
	]
	for corner in 4:
		for s in corner_segments + 1:
			var a := -PI / 2.0 + (corner + float(s) / corner_segments) * PI / 2.0
			pts.append(centres[corner] + Vector2(cos(a), sin(a)) * r)
	return pts
