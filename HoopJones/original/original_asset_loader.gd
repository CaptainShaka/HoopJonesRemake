@tool
class_name OriginalAssetLoader
extends ResourceFormatLoader
## Lets scenes use the original game's art and sounds by their stub paths
## (res://assets/.../1BACK.hjtex), handing back the copies prepared from the player's own app.
## See OriginalAssets. Godot registers it by itself because it has a class_name.


## Called by Godot: the stub extensions this loader handles (.hjtex and .hjsnd).
func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray([OriginalAssets.TEXTURE_STUB, OriginalAssets.SOUND_STUB])


## Called by Godot: true for a texture or sound stub path, whatever type is asked for.
func _recognize_path(path: String, _type: StringName) -> bool:
	var ext := path.get_extension()
	return ext == OriginalAssets.TEXTURE_STUB or ext == OriginalAssets.SOUND_STUB


## Called by Godot: the resource types this loader can hand back (textures and WAV sounds).
func _handles_type(type: StringName) -> bool:
	return type in [&"Resource", &"Texture", &"Texture2D", &"ImageTexture", &"AudioStream", &"AudioStreamWAV"]


## Called by Godot: "ImageTexture" for a texture stub, "AudioStreamWAV" for a sound stub, else "".
func _get_resource_type(path: String) -> String:
	match path.get_extension():
		OriginalAssets.TEXTURE_STUB:
			return "ImageTexture"
		OriginalAssets.SOUND_STUB:
			return "AudioStreamWAV"
	return ""


## Called by Godot to load a stub: returns the shared resource from OriginalAssets.resource_for().
func _load(path: String, _original_path: String, _use_sub_threads: bool, _cache_mode: int) -> Variant:
	return OriginalAssets.resource_for(path)
