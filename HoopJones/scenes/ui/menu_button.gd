extends TextureButton
## A round menu button, behaving as the original's iOS buttons do: while a finger is on it, the
## iPhone's touch glow (a soft white spot, white in the middle and fading out like a bell curve)
## shows over it, centred on the button and the same size whatever the button's size. The button's
## own picture doesn't change. The action and sound fire on release. A press that turns the menu
## over to another screen keeps the glow lit until that screen change (the original's flip carries
## the lit button away; hold_glow()); otherwise the glow goes when the finger lifts.

## The glow's square, in px, and its spread: the distance in px over which it fades the way a bell
## curve does (about 60 % at one spread from the centre, 14 % at two). As the iPhone's own glow.
@export var glow_size := 100
@export var glow_spread := 16.37
## How long the glow takes to fade after the finger lifts; 0 takes it away at once.
@export var release_fade := 0.0
## Which Sfx sound plays on press (a name from autoload/sfx.tscn's Sounds list).
@export var sound: StringName = &"button"

const _GLOW_NAME := &"TouchGlow"

# One glow texture per size and spread, shared by every button.
static var _glow_textures := {}

var _glow: TextureRect
var _fade: Tween
var _hold := false  # keep the glow after this release (hold_glow())


## Adds the glow (hidden) and connects press, release and the button's sound.
func _ready() -> void:
	# A copy of a button (the menu's flip picture) already has one.
	_glow = get_node_or_null(NodePath(_GLOW_NAME)) as TextureRect
	if _glow == null:
		_glow = TextureRect.new()
		_glow.name = _GLOW_NAME
		_glow.visible = false
		add_child(_glow)
	_glow.texture = glow_texture(glow_size, glow_spread)
	_glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow.size = Vector2(glow_size, glow_size)
	_centre_glow()
	resized.connect(_centre_glow)
	button_down.connect(_on_down)
	button_up.connect(_on_up)
	pressed.connect(func() -> void: Sfx.play(sound))


## The glow: a white square whose opacity falls off from the centre as a bell curve,
## exp(-d² / (2 · spread²)), fully opaque in the middle.
static func glow_texture(px: int, spread: float) -> ImageTexture:
	var key := Vector2(px, spread)
	if _glow_textures.has(key):
		return _glow_textures[key]
	var image := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var centre := Vector2(px, px) / 2.0
	for y in px:
		for x in px:
			var d2 := (Vector2(x, y) + Vector2(0.5, 0.5)).distance_squared_to(centre)
			image.set_pixel(x, y, Color(1, 1, 1, exp(-d2 / (2.0 * spread * spread))))
	var texture := ImageTexture.create_from_image(image)
	_glow_textures[key] = texture
	return texture


## Keeps the glow lit after this press's release, until the button is next hidden (its screen
## turns away). Called by the menu from the press's action, before the release reaches _on_up.
func hold_glow() -> void:
	_hold = true


## A hidden button (its screen turned away) comes back unlit.
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _glow and not is_visible_in_tree():
		_hold = false
		if _fade:
			_fade.kill()
		_glow.visible = false


## Finger down: shows the glow.
func _on_down() -> void:
	if _fade:
		_fade.kill()
	_glow.modulate.a = 1.0
	_glow.visible = true


## Finger up: takes the glow away, at once or over release_fade, unless hold_glow() keeps it.
func _on_up() -> void:
	if _hold:
		return
	if _fade:
		_fade.kill()
	if release_fade <= 0.0:
		_glow.visible = false
		return
	_fade = create_tween()
	_fade.tween_property(_glow, "modulate:a", 0.0, release_fade)
	_fade.tween_callback(_glow.hide)


## Keeps the glow centred on the button.
func _centre_glow() -> void:
	_glow.position = (size - _glow.size) / 2.0
