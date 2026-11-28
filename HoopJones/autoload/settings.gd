extends Node
## Window handling. Autoload "Settings".
##
## The window resizes freely and the game keeps its shape inside it with black bars (Stretch
## Aspect "keep"). Alt+Enter toggles full screen. Nothing is saved: the game always opens at
## Project Settings' Window Width/Height Override.

## Keys that toggle full screen while Alt is held.
@export var fullscreen_keys: Array[Key] = [KEY_ENTER, KEY_KP_ENTER]


## Keeps this node running while the game is paused, so Alt+Enter always works.
func _ready() -> void:
	# Alt+Enter has to work while the game is paused too.
	process_mode = Node.PROCESS_MODE_ALWAYS


## Toggles full screen on Alt plus one of fullscreen_keys, where that's possible.
func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if (
			key
			and key.pressed
			and not key.echo
			and key.alt_pressed
			and key.keycode in fullscreen_keys
			and can_fullscreen()
	):
		toggle_fullscreen()
		get_viewport().set_input_as_handled()


## Works on desktop and in most browsers (a key press counts as the user asking), but not in
## Safari on iPhone or in an iPhone app.
func can_fullscreen() -> bool:
	return not OS.has_feature("web_ios") and not OS.has_feature("ios")


## Whether the window is full screen (either kind).
func is_fullscreen() -> bool:
	var mode := get_window().mode
	return mode == Window.MODE_FULLSCREEN or mode == Window.MODE_EXCLUSIVE_FULLSCREEN


## Switches the window between full screen and windowed.
func toggle_fullscreen() -> void:
	get_window().mode = Window.MODE_WINDOWED if is_fullscreen() else Window.MODE_FULLSCREEN
