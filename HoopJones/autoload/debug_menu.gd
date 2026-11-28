extends CanvasLayer
## Debug menu and debug keys: live view and control of the running game's settings.
##
## Opens with F1 (or `) on desktop, or a three-finger tap on a phone. Debug builds only (from the
## editor, or exported with "Export With Debug"); in a release build this node frees itself and
## every debug control and key goes with it. Game scripts only expose plain hooks (game.gd's
## debug_* functions) and never check for debug builds themselves.
##
## To add a debug key, add an entry in _make_shortcuts(): it's registered as an input action at
## startup and listed in the menu's KEYS section.
##
## An autoload, so it's there on every screen. It finds the game through the "game" group; game
## rows grey out while no game is running. Values refresh every frame, except the control being
## edited.

const PANEL_WIDTH := 250.0
const LABEL_WIDTH := 84.0
const VALUE_WIDTH := 62.0
## Leaderboard samples, each ten [name, score] rows; the dates come from SAMPLE_DATES. Every case
## My Top 10 has to show: long and short names, long and short scores, emoji, and mixes of them.
const SAMPLES := {
	"Mixed": [
		["Alexandria Josephine Smi", 1234567], ["👨‍👩‍👧 The Whole Family Team", 99999],
		["Casey 🏀", 34240], ["WWWWWWWWWWWWWWWWWWWWWWWW", 9999], ["Zoë", 2982],
		["🇺🇸🇯🇵🇧🇷🇩🇪", 1000], ["José García-Núñez", 750], ["Mom ❤️", 150], ["A", 5],
		["MEGATOUCH", 0],
	],
	"Long names": [
		["WWWWWWWWWWWWWWWWWWWWWWWW", 3000], ["MMMMMMMMMMMMMMMMMMMMMMMM", 2550],
		["Alexandria Josephine Smi", 2150], ["Christopher Montgomery J", 1800],
		["The Quick Brown Fox Jump", 1450], ["iiiiiiiiiiiiiiiiiiiiiiii", 1100],
		["Coach Kay's Hoop Squad 1", 750], ["Bartholomew Fitzgerald I", 400],
		["Grandma's Basketball Tea", 150], ["Supercalifragilisticexpi", 0],
	],
	"Long scores": [
		["Casey", 99999999], ["Ann", 12345678], ["Bob", 9999999], ["Sam", 1234567],
		["Kiddo", 999999], ["Mom", 100000], ["Dad", 99999], ["Zoë", 10000], ["Ed", 9999],
		["Al", 1000],
	],
	"Short": [
		["A", 9], ["B", 8], ["C", 7], ["D", 6], ["E", 5], ["F", 4], ["G", 3], ["H", 2],
		["I", 1], ["J", 0],
	],
	"Emoji": [
		["🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀🏀", 3000], ["👍🏻👍🏼👍🏽👍🏾👍🏿", 2550],
		["👩‍❤️‍👨 Us", 2150], ["🇺🇸🇬🇧🇯🇵🇰🇷🇧🇷🇩🇪🇫🇷🇮🇹", 1800], ["Kiddo 🦖", 1450],
		["😀😂🥹😎🤩🥳", 1100], ["#️⃣1️⃣2️⃣3️⃣", 750], ["👨‍👩‍👧‍👦", 400], ["❤️", 150], ["🐱🐱", 0],
	],
	"Widest": [
		["WWWWWWWWWWWWWWWWWWWWWWWW", 99999999], ["WWWWWWWWWWWWWWWWWWWWWWWW", 88888888],
		["WWWWWWWWWWWWWWWWWWWWWWWW", 77777777], ["WWWWWWWWWWWWWWWWWWWWWWWW", 66666666],
		["WWWWWWWWWWWWWWWWWWWWWWWW", 55555555], ["WWWWWWWWWWWWWWWWWWWWWWWW", 44444444],
		["WWWWWWWWWWWWWWWWWWWWWWWW", 33333333], ["WWWWWWWWWWWWWWWWWWWWWWWW", 22222222],
		["WWWWWWWWWWWWWWWWWWWWWWWW", 11111111], ["WWWWWWWWWWWWWWWWWWWWWWWW", 10000000],
	],
}
const SAMPLE_NAMES: Array[String] = [
	"Mixed", "Long names", "Long scores", "Short", "Emoji", "Widest",
]
## Dates for the sample rows: one- and two-digit days and months.
const SAMPLE_DATES: Array[String] = [
	"2026-12-31", "2026-11-27", "2026-10-05", "2026-09-30", "2026-07-04",
	"2026-01-01", "2025-12-25", "2025-06-15", "2009-08-08", "2009-01-09",
]
## Leaderboard date styles: [shown as, Leaderboard.date_locale].
const DATE_STYLES: Array[Array] = [
	["System", ""], ["US 11/27/26", "en_US"], ["UK 27/11/2026", "en_GB"],
	["DE 27.11.26", "de_DE"], ["JP 2026/11/27", "ja_JP"], ["KR 26. 11. 27.", "ko_KR"],
]

var _game: Game = null
## One per control: {control, get: Callable, game: bool, value_label: Label, fmt: Callable}.
var _bindings: Array[Dictionary] = []
## Sliders being dragged, so the refresh leaves them alone.
var _dragging: Dictionary = {}
var _panel: PanelContainer
var _on_left := false
var _shortcuts: Array[Dictionary] = []
var _sample := 0  # the Leaderboard sample shown: 0 the saved list, then SAMPLE_NAMES in order


## Frees itself in release builds; otherwise registers the debug keys and builds the menu,
## hidden.
func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_shortcuts = _make_shortcuts()
	_register_shortcuts()
	_build()
	_panel.hide()


## Refreshes every control from the game each frame while the menu is open, greying out game
## rows while no game is running.
func _process(_delta: float) -> void:
	if not _panel.visible:
		return
	_game = get_tree().get_first_node_in_group(&"game")
	for b in _bindings:
		var c: Control = b.control
		var enabled: bool = _game != null or not b.game
		_set_enabled(c, enabled)
		if not enabled or _is_editing(c):
			continue
		var v: Variant = b.get.call()
		if b.get(&"max", Callable()).is_valid():
			(c as Range).max_value = b.max.call()
		if c is Range:
			(c as Range).set_value_no_signal(v)
		elif c is CheckBox:
			(c as CheckBox).set_pressed_no_signal(v)
		elif c is OptionButton:
			(c as OptionButton).select(v)
		elif c is Label:
			(c as Label).text = v
		if b.value_label:
			b.value_label.text = b.fmt.call(v)


## Toggles the menu on its key or a third finger touching down, before anything else sees it.
func _input(event: InputEvent) -> void:
	# The menu key comes first, so it works even while a menu field has focus.
	if event.is_action_pressed(&"debug_menu"):
		_toggle()
		get_viewport().set_input_as_handled()
		return
	var touch := event as InputEventScreenTouch
	# Third finger down.
	if touch and touch.pressed and touch.index == 2:
		_toggle()
		get_viewport().set_input_as_handled()


## Runs the debug key pressed, if nothing else used it. Keys that need a game do nothing
## without one.
func _unhandled_input(event: InputEvent) -> void:
	# The other keys only fire when nothing else used the key (so not while typing a name).
	for s in _shortcuts:
		if s.action == &"debug_menu" or not event.is_action_pressed(s.action):
			continue
		_game = get_tree().get_first_node_in_group(&"game")
		if s.game and _game == null:
			return
		s.run.call()
		get_viewport().set_input_as_handled()
		return


## One entry per key:
##   action  input action name (added in code, so it only exists in debug builds)
##   keys    physical keys, by position, so they work on any keyboard layout
##   label   shown in the menu's KEYS section
##   game    only works while a game is running
##   run     what it does
func _make_shortcuts() -> Array[Dictionary]:
	return [
		{
			action = &"debug_menu",
			keys = [KEY_F1, KEY_QUOTELEFT],
			label = "Debug menu",
			game = false,
			run = _toggle,
		},
		{
			action = &"debug_freeze_hoop",
			keys = [KEY_F],
			label = "Freeze / move hoop",
			game = true,
			run = func() -> void: _game.hoop.moving = not _game.hoop.moving,
		},
		{
			action = &"debug_end_round",
			keys = [KEY_N],
			label = "End round now",
			game = true,
			run = func() -> void: _game.debug_end_round(),
		},
		{
			action = &"debug_sound",
			keys = [KEY_M],
			label = "Sound on/off",
			game = false,
			run = func() -> void: Leaderboard.sound_on = not Leaderboard.sound_on,
		},
	]


## Adds each shortcut's input action and binds its physical keys to it.
func _register_shortcuts() -> void:
	for s in _shortcuts:
		if not InputMap.has_action(s.action):
			InputMap.add_action(s.action)
		for k: Key in s.keys:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(s.action, e)


## Shows or hides the menu.
func _toggle() -> void:
	_panel.visible = not _panel.visible


## Builds the panel and every section of controls (Game, Hoop, Shots, App, Keys).
func _build() -> void:
	var root := Control.new()
	root.theme = _make_theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Taps outside the panel reach the game.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.09, 0.12, 0.95)
	bg.set_content_margin_all(4)
	_panel.add_theme_stylebox_override(&"panel", bg)
	root.add_child(_panel)
	_place_panel()

	var outer := VBoxContainer.new()
	_panel.add_child(outer)
	var top := HBoxContainer.new()
	outer.add_child(top)
	var title := Label.new()
	title.text = "Debug  (F1 / 3 fingers)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(_button("Move", func() -> void:
		_on_left = not _on_left
		_place_panel()))
	top.add_child(_button("Close", _toggle))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	_section(list, "Game")
	_check(list, "Pause", false,
			func() -> bool: return get_tree().paused,
			func(on: bool) -> void: get_tree().paused = on)
	_slider(list, "Game speed", 0.1, 4.0, 0.1, false,
			func() -> float: return Engine.time_scale,
			func(v: float) -> void: Engine.time_scale = v,
			func(v: float) -> String: return "%.1fx" % v)
	_readout(list, "State", func() -> String: return Game.State.keys()[_game.state])
	_spin(list, "Level", 1, 1, 1,
			func() -> int: return _game.level,
			func(v: float) -> void: _game.debug_set_level(int(v)), "",
			func() -> int: return _game.level_count())
	_spin(list, "Round", 1, 1, 1,
			func() -> int: return _game.round_number,
			func(v: float) -> void: _game.debug_set_round(int(v)), "",
			func() -> int: return _game.round_count())
	_spin(list, "Score", 0, 99999, 1,
			func() -> int: return _game.score,
			func(v: float) -> void: _game.debug_set_score(int(v)))
	_slider(list, "Time left", 0.0, 30.0, 0.1, true,
			func() -> float: return _game.time_left(),
			func(v: float) -> void: _game.debug_set_time_left(v),
			func(v: float) -> String: return "%.1f s" % v,
			func() -> float: return _game.round_seconds)
	_check(list, "Freeze clock", true,
			func() -> bool: return _game.freeze_timer,
			func(on: bool) -> void: _game.freeze_timer = on)
	_spin(list, "Round length", 5, 120, 1,
			func() -> float: return _game.round_seconds,
			func(v: float) -> void: _game.round_seconds = v, "next round")
	_buttons(list, true, [
		["End round", func() -> void: _game.debug_end_round()],
		["End game", func() -> void: _game.debug_end_game()],
	])

	_section(list, "Hoop")
	_check(list, "Moving", true,
			func() -> bool: return _game.hoop.moving,
			func(on: bool) -> void: _game.hoop.moving = on)
	_slider(list, "Position", 0.0, 1.0, 0.001, true,
			func() -> float: return _game.hoop.travel,
			func(v: float) -> void: _game.hoop.travel = v,
			func(v: float) -> String: return "%.2f  x %d" % [v, roundi(_game.hoop.position.x)])
	_option(list, "Direction", ["Left", "Right"],
			func() -> int: return 1 if _game.hoop.direction > 0.0 else 0,
			func(i: int) -> void: _game.hoop.direction = 1.0 if i == 1 else -1.0)
	_spin(list, "Speed px/s", 0, 600, 0.5,
			func() -> float: return _game.hoop.speed,
			func(v: float) -> void: _game.hoop.speed = v, "resets each level")
	_check(list, "Bonus board", true,
			func() -> bool: return _game.hoop.bonus,
			func(on: bool) -> void: _game.hoop.bonus = on)
	_spin(list, "Streak", 0, 50, 1,
			func() -> int: return _game.streak,
			func(v: float) -> void: _game.debug_set_streak(int(v)))

	_section(list, "Shots")
	# Same order as ShotStaging.Mode. The Force rows stage one outcome every shot so each sound and
	# animation can be heard on demand. For a bonus basket, set Streak past "Bonus after" and any
	# forced make scores the bonus, thunder and all.
	_option(list, "Result",
			[
				"Normal", "Always make", "Always miss", "Force airball", "Force rim-out",
				"Force make 2", "Force make 3", "Force roll-in", "Cycle all",
			],
			func() -> int: return _game.staging.mode,
			func(i: int) -> void: _game.staging.mode = i as ShotStaging.Mode)
	_slider(list, "Zone width", 0.25, 4.0, 0.05, true,
			func() -> float: return _game.staging.zone_scale,
			func(v: float) -> void: _game.staging.zone_scale = v,
			func(v: float) -> String: return "%.2fx" % v)
	_readout(list, "Last shot", func() -> String: return _game.staging.last_shot)
	_spin(list, "Bonus after", 1, 20, 1,
			func() -> int: return _game.bonus_after,
			func(v: float) -> void: _game.bonus_after = int(v), "baskets in a row")
	_check(list, "Tap areas", true,
			func() -> bool: return _game.players[0].show_tap_area,
			func(on: bool) -> void:
				for p in _game.players:
					p.show_tap_area = on)

	_section(list, "App")
	_check(list, "Sound", false,
			func() -> bool: return Leaderboard.sound_on,
			func(on: bool) -> void: Leaderboard.sound_on = on)

	# Picking a sample shows it on My Top 10 at once (Move puts this panel on the left, clear of
	# the list); it isn't saved, though a game played meanwhile saves it with its score.
	_section(list, "Leaderboard")
	_option(list, "Sample", ["Saved list"] + SAMPLE_NAMES,
			func() -> int: return _sample,
			func(i: int) -> void:
				_sample = i
				if i == 0:
					Leaderboard.debug_reload()
				else:
					Leaderboard.debug_show(_sample_rows(i - 1)),
			false)
	_option(list, "Dates", DATE_STYLES.map(func(d: Array) -> String: return d[0]),
			func() -> int: return maxi(DATE_STYLES.map(
					func(d: Array) -> String: return d[1]).find(Leaderboard.date_locale), 0),
			func(i: int) -> void: Leaderboard.date_locale = DATE_STYLES[i][1],
			false)
	_buttons(list, false, [
		["Clear and save", func() -> void:
			_sample = 0
			Leaderboard.clear()],
	])

	_section(list, "Keys")
	for s in _shortcuts:
		var names := PackedStringArray()
		for k: Key in s.keys:
			names.append(OS.get_keycode_string(k))
		var what := Label.new()
		what.text = s.label
		_row(list, " / ".join(names), what)


## Sample `index` of SAMPLE_NAMES as leaderboard rows ({name, score, date}).
func _sample_rows(index: int) -> Array:
	var rows := []
	var sample: Array = SAMPLES[SAMPLE_NAMES[index]]
	for i in sample.size():
		rows.append({"name": sample[i][0], "score": sample[i][1], "date": SAMPLE_DATES[i]})
	return rows


## Small, tight controls: the whole menu has to fit the 480x320 game screen.
func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 9
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.18, 0.2, 0.25)
	box.set_content_margin_all(1.5)
	box.content_margin_left = 4
	box.content_margin_right = 4
	box.set_corner_radius_all(2)
	var hover := box.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.26, 0.29, 0.36)
	var pressed := box.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.35, 0.42, 0.55)
	for type in [&"Button", &"OptionButton"]:
		theme.set_stylebox(&"normal", type, box)
		theme.set_stylebox(&"hover", type, hover)
		theme.set_stylebox(&"pressed", type, pressed)
		theme.set_stylebox(&"disabled", type, box)
		theme.set_stylebox(&"focus", type, StyleBoxEmpty.new())
	theme.set_stylebox(&"normal", &"LineEdit", box)
	theme.set_stylebox(&"read_only", &"LineEdit", box)
	theme.set_stylebox(&"focus", &"LineEdit", StyleBoxEmpty.new())
	var flat := StyleBoxEmpty.new()
	for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]:
		theme.set_stylebox(st, &"CheckBox", flat)
	# Godot's default check box icons are too dark to see on this panel.
	theme.set_icon(&"unchecked", &"CheckBox", _box_icon(false))
	theme.set_icon(&"checked", &"CheckBox", _box_icon(true))
	theme.set_icon(&"unchecked_disabled", &"CheckBox", _box_icon(false))
	theme.set_icon(&"checked_disabled", &"CheckBox", _box_icon(true))
	theme.set_constant(&"separation", &"VBoxContainer", 1)
	theme.set_constant(&"separation", &"HBoxContainer", 3)
	return theme


## A 10x10 square: outline when off, filled when on.
func _box_icon(on: bool) -> ImageTexture:
	var img := Image.create(10, 10, false, Image.FORMAT_RGBA8)
	var edge := Color(0.75, 0.8, 0.9)
	for y in 10:
		for x in 10:
			var border := x == 0 or y == 0 or x == 9 or y == 9
			if border:
				img.set_pixel(x, y, edge)
			elif on and x >= 2 and y >= 2 and x <= 7 and y <= 7:
				img.set_pixel(x, y, Color(0.45, 0.8, 1.0))
	return ImageTexture.create_from_image(img)


## Docks the panel to the right edge of the screen, or the left one after Move.
func _place_panel() -> void:
	if _on_left:
		_panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	else:
		_panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_panel.custom_minimum_size.x = PANEL_WIDTH
	if _on_left:
		_panel.offset_right = PANEL_WIDTH
	else:
		_panel.offset_left = -PANEL_WIDTH


## Adds a section heading (upper case, gold) to `list`.
func _section(list: Container, text: String) -> void:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_color_override(&"font_color", Color(1.0, 0.8, 0.35))
	list.add_child(l)


## Adds a row to `list`: a label (with `hint` as its tooltip) and `control` filling the rest.
## Returns the row.
func _row(list: Container, text: String, control: Control, hint := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = LABEL_WIDTH
	l.tooltip_text = hint
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	list.add_child(row)
	return row


## Registers `control` for the refresh: `getter` gives its value and `fmt` its value label's
## text. `needs_game` greys it out while no game is running.
func _bind(
		control: Control,
		getter: Callable,
		needs_game: bool,
		value_label: Label = null,
		fmt := Callable()
) -> void:
	_bindings.append({
		control = control,
		get = getter,
		game = needs_game,
		value_label = value_label,
		fmt = fmt,
	})


## `max_getter`, if given, keeps the upper limit in step with the game (levels, rounds).
func _spin(
		list: Container,
		text: String,
		lo: float,
		hi: float,
		step: float,
		getter: Callable,
		setter: Callable,
		hint := "",
		max_getter := Callable()
) -> void:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.select_all_on_focus = true
	s.value_changed.connect(func(v: float) -> void:
		if _game:
			setter.call(v))
	# Enter applies a typed number; dropping the focus lets the refresh take over again.
	s.get_line_edit().text_submitted.connect(func(_t: String) -> void:
		s.get_line_edit().release_focus())
	_row(list, text, s, hint)
	_bind(s, getter, true)
	_bindings[-1].max = max_getter


## `max_getter`, if given, keeps the slider's range in step with a setting (round length).
func _slider(
		list: Container,
		text: String,
		lo: float,
		hi: float,
		step: float,
		needs_game: bool,
		getter: Callable,
		setter: Callable,
		fmt: Callable,
		max_getter := Callable()
) -> void:
	var box := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var value := Label.new()
	value.custom_minimum_size.x = VALUE_WIDTH
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(s)
	box.add_child(value)
	s.drag_started.connect(func() -> void: _dragging[s] = true)
	s.drag_ended.connect(func(_changed: bool) -> void: _dragging.erase(s))
	s.value_changed.connect(func(v: float) -> void:
		if _game or not needs_game:
			setter.call(v)
			value.text = fmt.call(v))
	_row(list, text, box)
	_bind(s, getter, needs_game, value, fmt)
	_bindings[-1].max = max_getter


## Adds a check box row. Its setter only runs while a game is running, unless `needs_game` is
## false.
func _check(
		list: Container, text: String, needs_game: bool, getter: Callable, setter: Callable
) -> void:
	var c := CheckBox.new()
	c.toggled.connect(func(on: bool) -> void:
		if _game or not needs_game:
			setter.call(on))
	_row(list, text, c)
	_bind(c, getter, needs_game)


## Adds a drop-down row; `getter` and `setter` use the item index. Needs a running game.
func _option(
		list: Container, text: String, items: Array, getter: Callable, setter: Callable,
		needs_game := true
) -> void:
	var o := OptionButton.new()
	for item in items:
		o.add_item(item)
	o.item_selected.connect(func(i: int) -> void:
		if _game or not needs_game:
			setter.call(i))
	_row(list, text, o)
	_bind(o, getter, needs_game)


## A live, read-only text value.
func _readout(list: Container, text: String, getter: Callable) -> void:
	var l := Label.new()
	l.clip_text = true
	_row(list, text, l)
	_bind(l, getter, true)


## Adds a row of buttons, one per [text, action] in `specs`. With `needs_game` they grey out
## while no game is running.
func _buttons(list: Container, needs_game: bool, specs: Array) -> void:
	var row := HBoxContainer.new()
	for spec in specs:
		var b := _button(spec[0], spec[1])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
		if needs_game:
			_bindings.append({
				control = b,
				get = func() -> int: return 0,
				game = true,
				value_label = null,
				fmt = Callable(),
			})
	list.add_child(row)


## A button showing `text` that calls `action` when pressed.
func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	return b


## Enables or disables a control, dimming it while it's off.
func _set_enabled(c: Control, on: bool) -> void:
	if c is BaseButton:
		(c as BaseButton).disabled = not on
	elif c is SpinBox:
		(c as SpinBox).editable = on
	elif c is Range:
		(c as Range).editable = on
	c.modulate.a = 1.0 if on else 0.4


## Whether the player is typing in this control or dragging it, so the refresh leaves it alone.
func _is_editing(c: Control) -> bool:
	if c is SpinBox:
		return (c as SpinBox).get_line_edit().has_focus()
	return _dragging.has(c)
