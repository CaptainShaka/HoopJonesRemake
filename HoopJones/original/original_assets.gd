@tool
class_name OriginalAssets
extends RefCounted
## Where the original game's art and sounds live once imported, and how the game gets at them.
##
## The repo holds none of Merit's files. Instead every picture, sound and text the game uses has a
## small stub file in res://assets (.hjtex for a texture, .hjsnd for a sound, .hjtxt for a piece
## of text) saying which file of the original app it comes from and how to prepare it. Scenes
## refer to the stubs like any other resource; OriginalAssetLoader hands back the prepared copy
## from the game's save folder (user://original, or another folder chosen with
## --savedir/--portable, see GameFolders), which OriginalImporter fills from the player's copy of
## the app. A mod folder (--moddir) can replace
## any of the app's files; its files are prepared the same way when loaded (see _prepared_image).
##
## Stub fields (JSON):
##   source        file name inside HoopJones.app
##   premultiply   (textures) keep colours multiplied by alpha, the way the original's engine
##                 drew its art; false for what iOS itself drew (the menus, the loading screen)
##   rotate        (textures) "counterclockwise": Default.png is stored portrait
##   erase         (textures) {x, y, w, h}: area refilled by blending across from the columns
##                 either side of it (the loading screen without its LOADING... text)
##   loop          (sounds) loop the whole sound
##   skip_start    (sounds) samples dropped from the start
##   path          (text) where the text is inside the source, a binary plist (a .strings or
##                 .nib file): a list of dictionary keys and array indexes
##   tidy          (text) end a line at a Unicode line separator or at a run of 3+ spaces after
##                 a word (the original's text box wrapped those), trim spaces and tabs from
##                 each line, and keep at most one blank line in a row
##   replace       (text) [[from, to], ...] applied last, in order
##   note          free text, ignored

## Bump when the way stubs are processed changes: the cache is rebuilt from the saved sources.
const CACHE_VERSION := 3
const STUB_ROOT := "res://assets"
const TEXTURE_STUB := "hjtex"
const SOUND_STUB := "hjsnd"
const TEXT_STUB := "hjtxt"
## Folder for everything prepared from the app, inside the save folder.
const CACHE_FOLDER := "original/"
## Inside that: the original files the stubs name, copied out of the app on import.
const SOURCE_FOLDER := "source/"
## Inside that: what the last import wrote about itself.
const STAMP_NAME := "cache.json"

## Stub path -> weak reference to the resource handed to the game, so a later import can update
## it in place (weak, so these don't keep anything alive on their own).
static var _live := {}
static var _stub_list := PackedStringArray()


## Where the prepared files are, ending in "/".
static func cache_dir() -> String:
	return GameFolders.save_folder() + CACHE_FOLDER


## Where the original files copied out of the app are, ending in "/".
static func source_dir() -> String:
	return cache_dir() + SOURCE_FOLDER


## Path of the file the last import wrote about itself (see stamp()).
static func stamp_file() -> String:
	return cache_dir() + STAMP_NAME


## Every stub under res://assets.
static func stubs() -> PackedStringArray:
	if _stub_list.is_empty():
		_stub_list = _scan(STUB_ROOT)
		_stub_list.sort()
	return _stub_list


## A stub's JSON fields, or {} (with an error logged) when it isn't valid or has no "source".
static func read_stub(stub_path: String) -> Dictionary:
	var json := FileAccess.get_file_as_string(stub_path)
	var data = JSON.parse_string(json)
	if typeof(data) != TYPE_DICTIONARY or not data.has("source"):
		push_error("OriginalAssets: bad stub %s" % stub_path)
		return {}
	return data


## Where the prepared copy of a stub's asset is kept.
static func cache_path(stub_path: String) -> String:
	var relative := stub_path.trim_prefix("res://")
	var ext: String = {TEXTURE_STUB: "png", SOUND_STUB: "wav", TEXT_STUB: "txt"}[stub_path.get_extension()]
	return cache_dir() + relative.get_basename() + "." + ext


## The original file names the stubs need.
static func sources() -> PackedStringArray:
	var out := PackedStringArray()
	for stub in stubs():
		var source: String = read_stub(stub).get("source", "")
		if source != "" and not out.has(source):
			out.append(source)
	return out


## What the last import wrote about itself (version, when, which file), or {}.
static func stamp() -> Dictionary:
	if not FileAccess.file_exists(stamp_file()):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(stamp_file()))
	return data if typeof(data) == TYPE_DICTIONARY else {}


## True when every stub has its prepared copy, made by this version of the importer.
static func is_ready() -> bool:
	return not_ready_reason() == ""


## Why is_ready() is false ("" when it's true), for the log.
static func not_ready_reason() -> String:
	if not FileAccess.file_exists(stamp_file()):
		return "nothing imported yet"
	if int(stamp().get("version", 0)) != CACHE_VERSION:
		return "prepared by another version"
	for stub in stubs():
		if not FileAccess.file_exists(cache_path(stub)):
			return "missing " + cache_path(stub)
	return ""


## True when the original files from an earlier import are still saved, so the cache can be
## rebuilt without asking for the app again.
static func has_sources() -> bool:
	for source in sources():
		if not FileAccess.file_exists(source_dir() + source):
			return false
	return true


## The resource for a stub: the prepared asset if it's there, an empty one otherwise (filled in
## by refresh() after an import).
static func resource_for(stub_path: String) -> Resource:
	if _live.has(stub_path):
		var existing = _live[stub_path].get_ref()
		if existing:
			return existing
	var res: Resource
	if stub_path.get_extension() == TEXTURE_STUB:
		res = ImageTexture.new()
	else:
		res = AudioStreamWAV.new()
	_fill(stub_path, res)
	_live[stub_path] = weakref(res)
	return res


## Reloads every resource handed out so far from the cache (after an import).
static func refresh() -> void:
	for stub in _live:
		var res = _live[stub].get_ref()
		if res:
			_fill(stub, res)


## The text for a .hjtxt stub: from the mod folder's replacement source if there is one, else
## the prepared copy; "" before anything has been imported.
static func text(stub_path: String) -> String:
	var stub := read_stub(stub_path)
	var mod: String = GameFolders.mod_file(str(stub.get("source", "")))
	if mod != "":
		var modded: Variant = OriginalImporter.prepare_text(stub, FileAccess.get_file_as_bytes(mod))
		if modded != null:
			return modded
		push_warning("OriginalAssets: couldn't read the text in the mod file " + mod)
	var path := cache_path(stub_path)
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


## A cached image by stub path, for code that wants an Image rather than a texture.
static func image(stub_path: String) -> Image:
	return _prepared_image(stub_path)


## The picture for a stub: the mod's replacement prepared the way the importer prepares the
## original, else the cached copy, else null.
static func _prepared_image(stub_path: String) -> Image:
	var stub := read_stub(stub_path)
	var mod: String = GameFolders.mod_file(str(stub.get("source", "")))
	if mod != "":
		var img := Image.load_from_file(mod)
		if img:
			img.convert(Image.FORMAT_RGBA8)
			return OriginalImporter.finish_image(stub, img)
		push_warning("OriginalAssets: couldn't read the mod file " + mod)
	var path := cache_path(stub_path)
	return Image.load_from_file(path) if FileAccess.file_exists(path) else null


## The sound for a stub: the mod's replacement (a WAV), else the cached copy, else null.
static func _prepared_sound(stub_path: String) -> AudioStreamWAV:
	var stub := read_stub(stub_path)
	var mod: String = GameFolders.mod_file(str(stub.get("source", "")))
	if mod != "":
		var wav := WavFile.parse(FileAccess.get_file_as_bytes(mod))
		if wav:
			return wav
		push_warning("OriginalAssets: couldn't read the mod file %s (it must be a WAV)" % mod)
	var path := cache_path(stub_path)
	return AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null


## Loads a stub's prepared picture or sound into an existing resource, in place. A texture with
## nothing to load yet gets one transparent pixel; a sound is left as it is.
static func _fill(stub_path: String, res: Resource) -> void:
	if res is ImageTexture:
		var img := _prepared_image(stub_path)
		if img:
			res.set_image(img)
		elif (res as ImageTexture).get_width() == 0:
			# A transparent pixel until the real picture arrives.
			res.set_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))
	elif res is AudioStreamWAV:
		var loaded := _prepared_sound(stub_path)
		if loaded == null:
			return
		var wav := res as AudioStreamWAV
		wav.format = loaded.format
		wav.mix_rate = loaded.mix_rate
		wav.stereo = loaded.stereo
		wav.data = loaded.data
		if read_stub(stub_path).get("loop", false):
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			var bytes_per_frame := (2 if loaded.stereo else 1) * (2 if loaded.format == AudioStreamWAV.FORMAT_16_BITS else 1)
			@warning_ignore("integer_division")
			wav.loop_end = loaded.data.size() / bytes_per_frame
		else:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED


## Every stub file in dir and its subfolders.
static func _scan(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		# Exported builds may list a file with a .remap suffix.
		var name := f.trim_suffix(".remap")
		var ext := name.get_extension()
		if ext in [TEXTURE_STUB, SOUND_STUB, TEXT_STUB]:
			out.append(dir.path_join(name))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scan(dir.path_join(d)))
	return out
