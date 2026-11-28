extends Control
## "New Top 10 Score" and the Enter Name box, shown after a game that made the leaderboard.
## The original starts the whole intro in one go; times are from the moment the screen appears:
##
##   0.0  animated blue background (15 frames looping at 30 fps, as in the original) + jingle;
##        the back layer of the Megatouch logo fades in (1 s)
##   1.0  the front layer of the logo fades in (1 s); a comet (winner_flair, stretched to 328x61)
##        sweeps from off the right to off the left in 1 s, easing out, along "New Top 10 Score",
##        which fades in (1 s); 0.33 s later the same for the place, 0.33 s after that the score
##   2.0  the Hoop Jones logo fades in (1 s, no comet)
##   5.5  the three lines and the Hoop Jones logo fade out (0.5 s); the Megatouch logo stays
##   6.0  the state ends and name entry begins
##   A tap before that switches the comets, lines and Hoop Jones logo off at once and goes straight
##   to name entry.
##   Done (only with something typed) -> returns the name; close() then takes the bar away (and
##        slides the drawn keyboard away) over the My Top 10 screen.
##
## Every change to the name goes through Leaderboard.fit_name (any characters, like Steam names,
## but no line breaks or invisible ones, at most Leaderboard.name_max_length), and Done saves
## Leaderboard.clean_name of it.
##
## The screen is laid out for a keyboard under the bar, so the game's drawn one (on_screen_keyboard.gd,
## a modern iPhone style keyboard) slides up there on every device, phones and browsers included
## (a phone browser's own keyboard covered the whole game in landscape). A computer's keyboard
## types into the box too, and Enter works like done. keyboard_mode DEVICE uses a phone's own
## keyboard instead.

signal _name_done(player_name: String)

## Which keyboard types the name: DRAWN the game's (every device), DEVICE a phone's or tablet's own
## (the bar moves up above it if it would cover the box; in an app only, as a browser doesn't say
## how tall its keyboard is).
enum KeyboardMode { DRAWN, DEVICE }

@export_group("Timeline")
## The Megatouch logo: back layer (winner_megatouch2) and front layer (winner_megatouch1) fade in
## from these times over logo_fade.
@export var logo_back_in_at := 0.0
@export var logo_front_in_at := 1.0
@export var logo_fade := 1.0
## "New Top 10 Score", the place, the score and the Hoop Jones logo fade in from these times
## over line_fade.
@export var line_in_at: PackedFloat32Array = [1.0, 1.33, 1.66, 2.0]
@export var line_fade := 1.0
## How long the screen lasts; the lines and logo start fading out line_fade_out before its end.
## Name entry comes when it ends. (On the 3GS the Enter Name bar took another 1.5-1.9 s
## to load; that's the old hardware and isn't recreated.)
@export var state_time := 6.0
@export var line_fade_out := 0.5

@export_group("Comets")
## Each comet's top edge, one per line, and its size: the
## 256x64 winner_flair is drawn 328x61.
@export var comet_rows: PackedFloat32Array = [90.0, 120.0, 159.0]
@export var comet_size := Vector2(328, 61)
## Each sweeps its left edge from comet_from to comet_to in comet_time (1 s), easing out (a sine),
## starting at the line's time (line_in_at).
@export var comet_from := 524.0
@export var comet_to := -336.0
@export var comet_time := 1.0
## The comet moves in steps this long, as the phone drew it: the original redraws about every
## 33 ms. Moving it every screen refresh instead made it look smoother and sharper than the rest
## of the game. 0 moves it every frame.
@export var comet_step := 0.033

@export_group("Keyboard")
@export var keyboard_mode := KeyboardMode.DRAWN
## Space kept between the box and a phone's or browser's on-screen keyboard, in game px.
@export var device_keyboard_gap := 4.0
## The keyboard starts sliding up this long after the bar appears, and takes slide_in to get there.
@export var keyboard_delay := 0.1
@export var keyboard_slide_in := 0.3
## After Done: the screen goes black behind the bar and keyboard for blackout, then the bar goes
## and the keyboard slides down (slide_out) over the screen behind.
@export var blackout := 0.1
@export var keyboard_slide_out := 0.25
## Gap between the caret and the start of the grey PLAYER NAME when the box is empty (the iPhone
## puts the caret at the left of the centred placeholder).
@export var placeholder_caret_gap := 6.0
@export_group("")

var _comets: Array[Sprite2D] = []
var _timeline: Tween   # the intro, kept so tests can step it
var _skipped := false
var _in_intro := false
var _keyboard_y := 0.0
var _drawn := false        # this name entry uses the game's drawn keyboard
var _entering := false     # the bar is up and waiting for the name
var _name_bar_y := 0.0
var _field_style: StyleBoxFlat

@onready var _logo: Control = $MegatouchLogo
@onready var _logo_back: CanvasItem = $MegatouchLogo/Back
@onready var _logo_front: CanvasItem = $MegatouchLogo/Front
@onready var _lines: Array[CanvasItem] = [$Title, $Place, $Score, $HoopLogo]
@onready var _flair: Sprite2D = $Flair
@onready var _place: Label = $Place
@onready var _score: Label = $Score
@onready var _name_bar: Control = $NameBar
@onready var _name: LineEdit = $NameBar/Name
@onready var _placeholder: Label = $NameBar/Name/Placeholder
@onready var _keyboard: OnScreenKeyboard = $Keyboard
@onready var _blackout: ColorRect = $Blackout


## Starts hidden; hooks up the name box and the keyboard, and makes one comet per line.
func _ready() -> void:
	hide()
	_keyboard_y = _keyboard.position.y
	_name_bar_y = _name_bar.position.y
	_name.max_length = 0   # fit_name limits it, counting an emoji as one character
	_name.text_changed.connect(func(_t: String) -> void: _fit_name())
	_keyboard.changed.connect(_fit_name)
	_name.text_submitted.connect(func(_t: String) -> void: _submit())
	_keyboard.done.connect(_submit)
	_field_style = (_name.get_theme_stylebox(&"normal") as StyleBoxFlat).duplicate()
	for state in [&"normal", &"focus", &"read_only"]:
		_name.add_theme_stylebox_override(state, _field_style)
	# One comet per line: the Flair node and copies of it.
	_flair.hide()
	_flair.scale = comet_size / _flair.texture.get_size() if _flair.texture else Vector2.ONE
	for i in comet_rows.size():
		var c: Sprite2D = _flair if i == 0 else _flair.duplicate()
		if i > 0:
			add_child(c)
			move_child(c, _flair.get_index() + i)
		_comets.append(c)


## A tap during the intro (before name entry) ends it, as in the original. Taken here, before the
## screen's controls see it (they'd keep it from ever reaching _unhandled_input).
func _input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if _in_intro and touch and touch.pressed:
		get_viewport().set_input_as_handled()
		_skipped = true


## Plays the whole sequence; returns the name typed.
func run(place: int, score: int) -> String:
	_place.text = Leaderboard.ordinal(place)
	_score.text = Leaderboard.with_commas(score)
	$Background.show()
	$Background.play()
	_logo.show()
	_logo_back.modulate.a = 0.0
	_logo_front.modulate.a = 0.0
	for n in _lines:
		n.show()
		n.modulate.a = 0.0
	for c in _comets:
		c.hide()
	_name_bar.hide()
	_keyboard.hide()
	_blackout.hide()
	show()
	Sfx.play(&"leaderboard_jingle")

	var t := create_tween().set_parallel()
	_timeline = t
	t.tween_property(_logo_back, "modulate:a", 1.0, logo_fade).set_delay(logo_back_in_at)
	t.tween_property(_logo_front, "modulate:a", 1.0, logo_fade).set_delay(logo_front_in_at)
	var out_at := state_time - line_fade_out
	for i in _lines.size():
		t.tween_property(_lines[i], "modulate:a", 1.0, line_fade).set_delay(line_in_at[i])
		t.tween_property(_lines[i], "modulate:a", 0.0, line_fade_out).set_delay(out_at)
		if i < _comets.size():
			_fly_comet(t, _comets[i], comet_rows[i], line_in_at[i])

	# Until the state ends, or a tap ends it early.
	_skipped = false
	_in_intro = true
	var waited := create_tween()
	waited.tween_interval(state_time)
	while not _skipped and waited.is_running():
		await get_tree().process_frame
	_in_intro = false
	if waited.is_valid():
		waited.kill()
	if _skipped:
		# Everything but the background and the Megatouch logo goes at once, and name entry comes
		# with the next frame, as in the original.
		t.kill()
		for n in _lines:
			n.hide()
		for c in _comets:
			c.hide()
		await get_tree().process_frame

	_name.text = Leaderboard.fit_name(Leaderboard.last_name)
	_name_bar.position.y = _name_bar_y
	_name_bar.show()
	_drawn = uses_drawn_keyboard()
	# Set before the focus: taking focus is what brings a phone's or browser's keyboard up.
	_name.virtual_keyboard_enabled = not _drawn
	_name.grab_focus()
	_name.caret_column = _name.text.length()
	_fit_name()
	_entering = true
	if _drawn:
		_keyboard.open()
		_keyboard.position.y = size.y
		var k := create_tween()
		k.tween_interval(keyboard_delay)
		var slide := k.tween_property(_keyboard, "position:y", _keyboard_y, keyboard_slide_in)
		slide.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var player_name: String = await _name_done
	_entering = false
	_name.release_focus()
	return player_name


## Whether the name is typed on the game's drawn keyboard (keyboard_mode DRAWN, the default).
func uses_drawn_keyboard() -> bool:
	return keyboard_mode == KeyboardMode.DRAWN


## While the name is typed on a phone's or browser's own keyboard: keeps the bar above it.
## (A computer has no on-screen keyboard to ask about; asking anyway prints a warning.)
func _process(_delta: float) -> void:
	if not _entering or _drawn \
			or not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	var keyboard_px := DisplayServer.virtual_keyboard_get_height()
	var y := _name_bar_y
	if keyboard_px > 0:
		# The keyboard's top edge, from window pixels to this screen's own (game) pixels; the
		# screen transform takes the scaling and any black bars into account.
		var window_y := float(DisplayServer.window_get_size().y - keyboard_px)
		var to_game := get_global_transform_with_canvas().affine_inverse() \
				* get_viewport().get_screen_transform().affine_inverse()
		var keyboard_top := (to_game * Vector2(0.0, window_y)).y
		var box_bottom := _name_bar_y + _name.position.y + _name.size.y
		y = minf(_name_bar_y, _name_bar_y + keyboard_top - device_keyboard_gap - box_bottom)
	_name_bar.position.y = y


## After the name is in: the screen behind goes black, then the bar goes and the drawn keyboard
## (if used) slides down over whatever is behind this screen (the My Top 10 list). Hides itself at
## the end.
func close() -> void:
	$Background.stop()
	$Background.hide()
	_logo.hide()
	for n in _lines:
		n.hide()
	_blackout.show()
	var t := create_tween()
	t.tween_interval(blackout)
	t.tween_callback(func() -> void:
		_blackout.hide()
		_name_bar.hide()
	)
	if _drawn:
		var slide := t.tween_property(_keyboard, "position:y", size.y, keyboard_slide_out)
		slide.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_callback(func() -> void:
		_keyboard.hide()
		_keyboard.position.y = _keyboard_y
		hide()
	)


## A comet sweeping along row `y` from comet_from to comet_to, easing out, starting at `delay`.
func _fly_comet(t: Tween, comet: Sprite2D, y: float, delay: float) -> void:
	comet.position = Vector2(comet_from, y)
	t.tween_callback(comet.show).set_delay(delay)
	var move := func(elapsed: float) -> void:
		if comet_step > 0.0:
			elapsed = floorf(elapsed / comet_step) * comet_step
		var eased := sin(clampf(elapsed / comet_time, 0.0, 1.0) * PI / 2.0)
		comet.position.x = lerpf(comet_from, comet_to, eased)
	t.tween_method(move, 0.0, comet_time, comet_time).set_delay(delay)
	t.tween_callback(comet.hide).set_delay(delay + comet_time)


## Done or Enter: emits the cleaned name (spaces kept as typed). Does nothing while the box is
## empty, so Leaderboard.add only falls back to Leaderboard.empty_name, "Player", for a name with
## nothing in it that can go in a name.
func _submit() -> void:
	# done is greyed out while the box is empty; Enter on a keyboard does nothing then too.
	if _name.text.is_empty():
		return
	_name_done.emit(Leaderboard.clean_name(_name.text))


## Keeps the box to what Leaderboard.fit_name allows: whatever was typed or pasted that can't
## go in a name is taken straight back out. Also places the caret and placeholder like the iPhone:
## text centred with the caret after it, or (empty) the grey placeholder centred with the caret
## just left of it.
func _fit_name() -> void:
	var fitted := Leaderboard.fit_name(_name.text)
	if fitted != _name.text:
		var caret := mini(_name.caret_column, fitted.length())
		_name.text = fitted
		_name.caret_column = caret
	var empty := _name.text.is_empty()
	_placeholder.visible = empty
	if empty:
		var ls := _placeholder.label_settings
		var w := ls.font.get_string_size(
				_placeholder.text, HORIZONTAL_ALIGNMENT_LEFT, -1, ls.font_size).x
		_name.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_field_style.content_margin_left = (_name.size.x - w) / 2.0 - placeholder_caret_gap
	else:
		_name.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_field_style.content_margin_left = -1
	_keyboard.queue_redraw()
