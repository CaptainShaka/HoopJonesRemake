class_name IosFace
extends ColorRect
## Draws one glossy alert face with ios_face.gdshader, keeping the shader's `size` equal to this
## rectangle's (the shader works in game pixels).


## Passes the size to the shader now and whenever the rectangle resizes.
func _ready() -> void:
	resized.connect(_update_size)
	_update_size()


## Sets the shader's `size` to this rectangle's.
func _update_size() -> void:
	var m := material as ShaderMaterial
	if m:
		m.set_shader_parameter(&"size", size)
