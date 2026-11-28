class_name OriginalImporter
extends RefCounted
## Prepares the original game's art and sounds from the player's copy of the app, once.
##
## import_bundle() copies the files the stubs name out of the .ipa/.app into original/source in the
## save folder (user:// unless GameFolders says otherwise), then build() turns each into the asset
## the game uses (original/assets/...): PNGs
## decoded from Apple's CgBI format, WAVs stripped to their samples, the AAC .mp4s decoded to WAV.
## Both are coroutines: they pause every few files so a progress bar can keep moving.
## See OriginalAssets for the stub format.

signal progress(fraction: float, text: String)

## AAC frames decoded between pauses.
const FRAMES_PER_PAUSE := 48
## Images prepared between pauses.
const FILES_PER_PAUSE := 4

var _tree: SceneTree
var _done := 0
var _total := 1
## Identifies the file imported (path, size, date), saved with the result so the game can tell
## when a different copy has been put in the data folder. Kept as it was on a rebuild.
var source_id := ""


## Takes the scene tree, whose frames the import waits on between steps.
func _init(tree: SceneTree) -> void:
	_tree = tree


## Copies what the game needs out of an opened app, then builds. Returns "" or an error message.
func import_bundle(bundle: AppBundle) -> String:
	var sources := OriginalAssets.sources()
	var missing := PackedStringArray()
	for s in sources:
		if not bundle.has(s):
			missing.append(s)
	if not missing.is_empty():
		return "That copy of Hoop Jones is missing %s." % ", ".join(missing)
	_make_dir(OriginalAssets.source_dir())
	_done = 0
	_total = sources.size() + OriginalAssets.stubs().size()
	for s in sources:
		# Some sources are in a subfolder of the app (en.lproj/...).
		_make_dir((OriginalAssets.source_dir() + s).get_base_dir())
		var f := FileAccess.open(OriginalAssets.source_dir() + s, FileAccess.WRITE)
		if f == null:
			return "Couldn't save %s (%s)." % [s, error_string(FileAccess.get_open_error())]
		f.store_buffer(bundle.read(s))
		f.close()
		_step("Copying " + s)
		if _done % FILES_PER_PAUSE == 0:
			await _tree.process_frame
	return await _build_all()


## Rebuilds every asset from the saved originals (after an update changed how they're prepared).
func build() -> String:
	_done = 0
	_total = OriginalAssets.stubs().size()
	return await _build_all()


## Prepares every stub's asset from the saved originals, then writes the stamp and refreshes the
## resources already handed out. Returns "" or the first error message.
func _build_all() -> String:
	if source_id == "":
		source_id = str(OriginalAssets.stamp().get("source", ""))
	# Drop the stamp first, so an interrupted build is redone next time.
	DirAccess.remove_absolute(OriginalAssets.stamp_file())
	for stub in OriginalAssets.stubs():
		var error: String = await _build_one(stub)
		if error != "":
			return error
		_step("Preparing " + stub.get_file().get_basename())
		if _done % FILES_PER_PAUSE == 0:
			await _tree.process_frame
	var f := FileAccess.open(OriginalAssets.stamp_file(), FileAccess.WRITE)
	f.store_string(JSON.stringify({
		version = OriginalAssets.CACHE_VERSION,
		built = Time.get_datetime_string_from_system(true),
		source = source_id,
	}))
	f.close()
	OriginalAssets.refresh()
	progress.emit(1.0, "Done")
	return ""


## Prepares one stub's text, picture or sound and saves it to its cache path. Returns "" or an
## error message.
func _build_one(stub_path: String) -> String:
	var stub := OriginalAssets.read_stub(stub_path)
	if stub.is_empty():
		return "Bad stub file %s." % stub_path
	var source: String = stub.source
	var bytes := FileAccess.get_file_as_bytes(OriginalAssets.source_dir() + source)
	if bytes.is_empty():
		return "%s is missing; choose your copy of Hoop Jones again." % source
	var out := OriginalAssets.cache_path(stub_path)
	_make_dir(out.get_base_dir())
	if stub_path.get_extension() == OriginalAssets.TEXT_STUB:
		var text = prepare_text(stub, bytes)
		if text == null:
			return "Couldn't find the text %s names in %s." % [stub_path.get_file(), source]
		var f := FileAccess.open(out, FileAccess.WRITE)
		if f == null:
			return "Couldn't save %s." % out
		f.store_string(text)
		f.close()
	elif stub_path.get_extension() == OriginalAssets.TEXTURE_STUB:
		var img := prepare_image(stub, bytes)
		if img == null:
			return "Couldn't read %s." % source
		if img.save_png(out) != OK:
			return "Couldn't save %s." % out
	else:
		var wav: AudioStreamWAV = await _prepare_sound(stub, bytes)
		if wav == null:
			return "Couldn't read %s." % source
		if wav.save_to_wav(out) != OK:
			return "Couldn't save %s." % out
	return ""


## The texture data for a stub, from the original PNG's bytes.
static func prepare_image(stub: Dictionary, bytes: PackedByteArray) -> Image:
	var img := CgbiPng.decode(bytes)
	if img == null:
		return null
	return finish_image(stub, img)


## The steps after decoding, for a picture with straight (not premultiplied) alpha: the original
## once decoded, or a mod's replacement for it. Changes img and returns it.
static func finish_image(stub: Dictionary, img: Image) -> Image:
	match stub.get("rotate", ""):
		"counterclockwise":
			img.rotate_90(COUNTERCLOCKWISE)
		"clockwise":
			img.rotate_90(CLOCKWISE)
	if stub.has("erase"):
		var r: Dictionary = stub.erase
		_erase_between_columns(img, Rect2i(int(r.x), int(r.y), int(r.w), int(r.h)))
	# The same two steps Godot's texture importer applied when these were imported files
	# (fix_alpha_border on, premult_alpha per stub).
	img.fix_alpha_edges()
	if stub.get("premultiply", false):
		img.premultiply_alpha()
	return img


## The text a .hjtxt stub names, from its source's bytes (a binary plist), or null if it isn't
## there. Static so OriginalAssets can prepare a mod's replacement the same way.
static func prepare_text(stub: Dictionary, bytes: PackedByteArray) -> Variant:
	var value = BinaryPlist.parse(bytes)
	for step in stub.get("path", []):
		if value is Dictionary and value.has(step):
			value = value[step]
		elif value is Array and (step is float or step is int) and int(step) >= 0 and int(step) < value.size():
			value = value[int(step)]
		else:
			return null
	if not value is String:
		return null
	var text: String = value
	if stub.get("tidy", false):
		text = _tidy(text)
	for pair in stub.get("replace", []):
		text = text.replace(str(pair[0]), str(pair[1]))
	return text


## See the "tidy" stub field in OriginalAssets.
static func _tidy(text: String) -> String:
	text = text.replace(char(0x2028), "\n")
	# The original's text box wrapped a long run of spaces onto the next line; the nib uses that
	# to put a name under its title.
	var spaces := RegEx.create_from_string("(?<=\\S) {3,}")
	text = spaces.sub(text, "\n", true)
	var lines := text.split("\n")
	var out := PackedStringArray()
	for line in lines:
		var trimmed := line.strip_edges()
		if trimmed == "" and (out.is_empty() or out[-1] == ""):
			continue
		out.append(trimmed)
	while not out.is_empty() and out[-1] == "":
		out.remove_at(out.size() - 1)
	return "\n".join(out)


## The sound for a stub from its source's bytes (a WAV, or AAC in an .mp4/.m4a), with skip_start
## samples dropped; null if it can't be read.
func _prepare_sound(stub: Dictionary, bytes: PackedByteArray) -> AudioStreamWAV:
	var source: String = stub.source
	var wav: AudioStreamWAV
	match source.get_extension().to_lower():
		"wav":
			wav = WavFile.parse(bytes)
		"mp4", "m4a":
			wav = await _decode_aac(bytes, source)
		_:
			push_error("OriginalImporter: don't know how to read %s" % source)
	if wav == null:
		return null
	var skip := int(stub.get("skip_start", 0))
	if skip > 0:
		var frame_bytes := (2 if wav.stereo else 1) * (2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1)
		wav.data = wav.data.slice(skip * frame_bytes)
	return wav


## Decodes an AAC .mp4 to a 16-bit WAV, pausing every FRAMES_PER_PAUSE frames to report progress.
## name is only for messages. Returns null (with an error logged) if it fails.
func _decode_aac(bytes: PackedByteArray, name: String) -> AudioStreamWAV:
	var mp4 := Mp4Audio.new()
	var error := mp4.open(bytes)
	if error != "":
		push_error("OriginalImporter: %s: %s" % [name, error])
		return null
	var decoder := AacDecoder.new()
	error = decoder.configure(mp4.audio_specific_config)
	if error != "":
		push_error("OriginalImporter: %s: %s" % [name, error])
		return null
	var channels: Array[PackedFloat32Array] = []
	for c in decoder.channels:
		channels.append(PackedFloat32Array())
	for i in mp4.play_frames:
		var out := decoder.decode_frame(mp4.frames[i])
		if out.size() != decoder.channels:
			push_error("OriginalImporter: %s: frame %d didn't decode" % [name, i])
			return null
		for c in out.size():
			channels[c].append_array(out[c])
		if i % FRAMES_PER_PAUSE == 0:
			progress.emit((_done + float(i) / mp4.play_frames) / _total, "Decoding " + name)
			await _tree.process_frame
	return WavFile.from_float(channels, decoder.sample_rate)


## Refills rect by blending each row from the pixel left of it to the pixel right of it, in the
## same floating-point steps as the NumPy script that first made loading_blank.png (rounding
## halves to even), so the result matches it exactly.
static func _erase_between_columns(img: Image, rect: Rect2i) -> void:
	var w := img.get_width()
	var data := img.get_data()
	var span := rect.size.x + 1
	for y in range(rect.position.y, rect.end.y):
		var left := (y * w + rect.position.x - 1) * 4
		var right := (y * w + rect.end.x) * 4
		for i in rect.size.x:
			var t := float(i + 1) / span
			var o := (y * w + rect.position.x + i) * 4
			for ch in 4:
				data[o + ch] = int(_round_half_even(data[left + ch] * (1.0 - t) + data[right + ch] * t))
	img.set_data(w, img.get_height(), false, Image.FORMAT_RGBA8, data)


## v rounded to the nearest whole number, halves going to the even one (banker's rounding).
static func _round_half_even(v: float) -> float:
	var f := floorf(v)
	if v - f == 0.5:
		return f if int(f) % 2 == 0 else f + 1.0
	return roundf(v)


## Counts one more file done and emits progress with text.
func _step(text: String) -> void:
	_done += 1
	progress.emit(float(_done) / _total, text)


## Creates a folder (and its parents) if it doesn't exist yet.
static func _make_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		DirAccess.make_dir_recursive_absolute(path)
