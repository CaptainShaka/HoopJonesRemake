class_name Screen
## The game's 480x320 design resolution, read from Project Settings (Display > Window > Size >
## Viewport Width/Height) so the numbers live in one place.


## The design resolution in pixels (480x320 unless Project Settings change it).
static func size() -> Vector2:
	return Vector2(
			ProjectSettings.get_setting("display/window/size/viewport_width"),
			ProjectSettings.get_setting("display/window/size/viewport_height"))
