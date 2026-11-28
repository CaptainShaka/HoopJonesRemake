extends Control
## The menus: one child Control per screen, with a 3D card flip between them.
##
## Main ─ Start ─► start_requested
##      ├ Help & Options ─ How To Play / Credits / About / Sound switch
##      ├ Leaderboard ──── My Top 10 / My Global / Global Top 10 / Refresh / Sync switch
##      └ Megatouch Store  opens store_url in the browser
## Entering a screen flips the menu over (top edge towards you); Return flips it back one level,
## following BACK.

signal start_requested
## Return was pressed on How To Play opened from the game's green ? button.
signal help_closed

## Where each screen's Return button goes.
const BACK := {
	&"HelpOptions": &"Main",
	&"HowToPlay": &"HelpOptions",
	&"Credits": &"HelpOptions",
	&"About": &"HelpOptions",
	&"Leaderboard": &"Main",
	&"MyLeaderboard": &"Leaderboard",
	&"MyGlobal": &"Leaderboard",
	&"GlobalLeaderboard": &"Leaderboard",
}

## Seconds from one screen to the next (0 = cut), eased in and out: the original's flip back out
## of the menus, timed on the phone.
@export var flip_time := 0.5
## How much the far edge narrows while the card turns (bigger = flatter).
@export var flip_depth := 3.0
## Strips the turning picture is drawn in (more = smoother).
@export var flip_strips := 32
## The page the original opens, as it shipped. The site is long gone; the browser shows its own
## error page, as it would for the original today.
@export var store_url := "http://www.megatouch.com/products/iphone/"
## My Top 10 with every row on one line, a name too long for it scrolling (LeaderboardList). Off:
## rows too wide for the list wrap onto a second line, as on the iPhone.
@export var scroll_long_names := true
## Where the one-line list begins, in 480x320 px; it ends where the original's list ends. The
## original's list begins at 228; 196 gives the rows 32 px more and still clears the Start label
## beside rows 5-7.
@export var one_line_list_left := 196.0
## Help & Options shows Clear Leaderboard, which wipes My Top 10 and the last name after asking.
## The button is in the original's layout but hidden in the game it shipped; off hides it again.
@export var show_clear_leaderboard := true
@export_group("Text from the original app")
## Stubs of the original's How To Play, Game Credits and About Megatouch text, which the game
## reads from the player's copy like the art (see OriginalAssets).
@export_file("*.hjtxt") var how_to_play_text := "res://assets/text/how_to_play.hjtxt"
@export_file("*.hjtxt") var credits_text := "res://assets/text/credits.hjtxt"
@export_file("*.hjtxt") var about_text := "res://assets/text/about_megatouch.hjtxt"
@export_group("")

var current: StringName = &""

var _flipping := false
## While How To Play is up over a paused game; its Return then goes back to the game.
var _help_from_game := false

## The one-line list, over the wrapped list's place; made in _ready.
var _one_line_list: LeaderboardList

@onready var _alert: Control = $AlertDialog
@onready var _list_scroll: ScrollContainer = $MyLeaderboard/ListScroll


## Loads the help texts, connects every button and switch, and shows the Main Menu.
func _ready() -> void:
	$HowToPlay/TextScroll/Text.text = OriginalAssets.text(how_to_play_text)
	$Credits/TextScroll/Text.text = OriginalAssets.text(credits_text)
	$About/TextScroll/Text.text = OriginalAssets.text(about_text)
	# Main flips the menu away.
	_link($Main/Start, func() -> void: start_requested.emit())
	_link($Main/Help, func() -> void: flip_to(&"HelpOptions"))
	_link($Main/Leaderboard, func() -> void: flip_to(&"Leaderboard"))
	# OS.shell_open works on web (new tab), desktop and mobile.
	_link($Main/Store, func() -> void: OS.shell_open(store_url), false)
	_link($HelpOptions/HowToPlay, func() -> void: flip_to(&"HowToPlay"))
	_link($HelpOptions/Credits, func() -> void: flip_to(&"Credits"))
	_link($HelpOptions/About, func() -> void: flip_to(&"About"))
	_link($Leaderboard/MyLeaderboard, func() -> void: flip_to(&"MyLeaderboard"))
	_link($Leaderboard/MyGlobal, func() -> void: flip_to(&"MyGlobal"))
	_link($Leaderboard/GlobalLeaderboard, func() -> void: flip_to(&"GlobalLeaderboard"))
	_link($Leaderboard/Refresh, _refresh, false)
	for s in [&"MyLeaderboard", &"MyGlobal", &"GlobalLeaderboard"]:
		_link(get_node(NodePath(s + "/Start")), func() -> void: start_requested.emit())
	for s in BACK:
		_link(get_node(NodePath(s + "/Return")), func() -> void: _go_back(s))
	$HelpOptions/ClearLeaderboard.visible = show_clear_leaderboard
	$HelpOptions/ClearLeaderboardLabel.visible = show_clear_leaderboard
	_link($HelpOptions/ClearLeaderboard, _clear_leaderboard, false)
	$HelpOptions/Sound.on = Leaderboard.sound_on
	$HelpOptions/Sound.toggled.connect(func(on: bool) -> void:
		Leaderboard.sound_on = on
		Leaderboard.save())
	$Leaderboard/Sync.on = Leaderboard.sync_on
	$Leaderboard/Sync.toggled.connect(func(on: bool) -> void:
		Leaderboard.sync_on = on
		Leaderboard.save())
	_one_line_list = LeaderboardList.new()
	_one_line_list.name = "OneLineList"
	_one_line_list.label_settings = ($MyLeaderboard/ListScroll/List as Label).label_settings
	_one_line_list.position = Vector2(one_line_list_left, _list_scroll.position.y)
	_one_line_list.size = Vector2(
			_list_scroll.position.x + _list_scroll.size.x - one_line_list_left,
			_list_scroll.size.y)
	$MyLeaderboard.add_child(_one_line_list)
	Leaderboard.changed.connect(_on_leaderboard_changed)
	show_screen(&"Main")


## Shows `screen` at once (no flip) and hides the other screens.
func show_screen(screen: StringName) -> void:
	for child in get_children():
		if child != _alert and child is CanvasItem:
			child.visible = child.name == screen
	current = screen
	_prepare(screen)


## How To Play over the paused game (the HUD's green ?).
func show_help_from_game() -> void:
	_help_from_game = true
	show_screen(&"HowToPlay")
	show()


## Changes screen with the flip; `back` turns the card the other way. Both faces are snapshots of
## real screens, and the live screen takes over when the flip ends.
func flip_to(screen: StringName, back := false) -> void:
	if not _can_flip():
		show_screen(screen)
		return
	await _flip(await _snapshot(current), await _snapshot(screen), back)
	show_screen(screen)


## Start: the menu flips over to a black back. Main awaits this before showing the game.
func flip_away() -> void:
	if not _can_flip():
		return
	var blank := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	blank.get_image().fill(Color.BLACK)
	blank.update(blank.get_image())
	await _flip(await _snapshot(current), blank, false)


## Fills in what a screen shows before it's seen.
func _prepare(screen: StringName) -> void:
	if screen == &"MyLeaderboard":
		_fill_my_leaderboard()
	var scroll := get_node_or_null(NodePath(screen + "/TextScroll"))
	if scroll:
		# Long texts start at the top every time.
		scroll.scroll_vertical = 0


## Writes the current top 10 into the My Top 10 list: the one-line list, or the wrapped one when
## scroll_long_names is off.
func _fill_my_leaderboard() -> void:
	_list_scroll.visible = not scroll_long_names
	_one_line_list.visible = scroll_long_names
	if scroll_long_names:
		var parts := []
		for i in Leaderboard.entry_count:
			parts.append(Leaderboard.row_parts(i))
		_one_line_list.show_rows(parts)
		return
	var rows := PackedStringArray()
	for i in Leaderboard.entry_count:
		rows.append(Leaderboard.format_row(i))
	$MyLeaderboard/ListScroll/List.text = "\n".join(rows)


## A changed list (a debug sample, the date style) shows at once on My Top 10.
func _on_leaderboard_changed() -> void:
	if current == &"MyLeaderboard":
		_fill_my_leaderboard()


## Return on screen `from`: flips back one level, or, on How To Play opened from the game, hides
## the menu and emits help_closed.
func _go_back(from: StringName) -> void:
	if from == &"HowToPlay" and _help_from_game:
		_help_from_game = false
		hide()
		help_closed.emit()
	else:
		flip_to(BACK[from], true)


## Makes `button` call `action` when pressed, unless a flip is under way. `changes_screen`: the
## action turns the menu to another screen (or away, for Start), and the button stays lit until
## it does, so the flip carries the lit button, as in the original.
func _link(button: BaseButton, action: Callable, changes_screen := true) -> void:
	button.pressed.connect(func() -> void:
		# Taps during a flip are ignored.
		if _flipping:
			return
		if changes_screen and button.has_method(&"hold_glow"):
			button.hold_glow()
		action.call())


## No flip when it's turned off, the menu isn't on screen, or nothing is drawn (headless runs).
func _can_flip() -> bool:
	return flip_time > 0.0 and is_visible_in_tree() and DisplayServer.get_name() != "headless"


## Hides the screens and turns a card from `from_face` to `to_face` over flip_time. Taps are
## ignored until it ends.
func _flip(from_face: Texture2D, to_face: Texture2D, back: bool) -> void:
	_flipping = true
	for child in get_children():
		if child != _alert and child is CanvasItem:
			child.visible = false
	var card := Polygon2D.new()
	# Mipmapped: where the turning card squashes the picture, the text stays smooth instead of
	# breaking up.
	card.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(card)
	var direction := -1.0 if back else 1.0
	var tween := create_tween()
	tween.tween_method(_turn_card.bind(card, from_face, to_face, direction), 0.0, 1.0, flip_time) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	card.queue_free()
	_flipping = false


## The card `t` (0..1) of the way through its half turn, about its middle line with a little
## perspective. Drawn in thin strips: a texture over a single trapezoid kinks along the diagonal.
func _turn_card(
		t: float, card: Polygon2D, from_face: Texture2D, to_face: Texture2D, direction: float
) -> void:
	var angle := t * PI * direction
	var showing_front := t < 0.5
	card.texture = from_face if showing_front else to_face
	var tex_size := Vector2(card.texture.get_size())
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for row in flip_strips + 1:
		var v := float(row) / flip_strips
		var y := (v - 0.5) * size.y
		var depth := -y * sin(angle)
		var k := 1.0 / (1.0 + depth / (size.y * flip_depth))
		var yr := size.y / 2.0 + y * cos(angle) * k
		var half := size.x / 2.0 * k
		pts.append(Vector2(size.x / 2.0 - half, yr))
		pts.append(Vector2(size.x / 2.0 + half, yr))
		# Past edge-on we see the back face, so flip it to read the right way up.
		var tv := v if showing_front else 1.0 - v
		uvs.append(Vector2(0.0, tv) * tex_size)
		uvs.append(Vector2(1.0, tv) * tex_size)
	var strips: Array[PackedInt32Array] = []
	for row in flip_strips:
		var i := row * 2
		strips.append(PackedInt32Array([i, i + 1, i + 3, i + 2]))
	card.polygon = pts
	card.uv = uvs
	card.polygons = strips


## The size in pixels the menu takes on screen: its 480x320 times the window's stretch (the
## viewport's final transform) and the menu's own scale. Snapshots are rendered this big, so the
## flipping card's text is as sharp as the screen's.
func snapshot_size() -> Vector2i:
	var scale_factor := (get_viewport().get_final_transform()
			* get_global_transform_with_canvas()).get_scale()
	return Vector2i((size * scale_factor).ceil())


## A picture of one screen, rendered in a viewport of its own. Uses a copy, so the live screen
## is untouched and there's no blank frame.
func _snapshot(screen: StringName) -> ImageTexture:
	var node: Control = get_node(NodePath(screen))
	_prepare(screen)
	var viewport := SubViewport.new()
	viewport.transparent_bg = true
	viewport.size = snapshot_size()
	viewport.size_2d_override = Vector2i(size)
	viewport.size_2d_override_stretch = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var copy: Control = node.duplicate()
	copy.visible = true
	viewport.add_child(copy)
	add_child(viewport)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	# Smaller copies for the card to draw from while it's foreshortened (see _flip).
	image.generate_mipmaps()
	var picture := ImageTexture.create_from_image(image)
	remove_child(viewport)
	viewport.queue_free()
	return picture


## Clear Leaderboard: asks first (Yes wipes My Top 10 and the last name typed; No leaves them).
func _clear_leaderboard() -> void:
	if await _alert.ask(tr("Clear Leaderboard"), tr("Are you sure?"), tr("No"), tr("Yes")):
		Leaderboard.wipe()


## Online scores are gone, so Refresh always fails. The two messages are the original's own
## alerts for the two Sync states.
func _refresh() -> void:
	if Leaderboard.sync_on:
		await _alert.ask("Sync Required:", "Connect to a network, and then press Refresh", "OK")
	else:
		await _alert.ask("Refreshed Failed", "Set Sync to ON, and then press Refresh", "OK")
