class_name Mp4Audio
extends RefCounted
## Pulls the AAC track out of an .mp4/.m4a file: the decoder setup (AudioSpecificConfig) and every
## frame's bytes.
##
## Hoop Jones' music (hphp1.mp4) holds 1398 frames, 29.8 seconds. Its edit list says to play only
## the first 15.9 seconds (the track's length written in the wrong units), but the original game
## plays every frame, the encoder's lead-in and end padding included, and so does this: the music
## loops every 29.8 s with the same short gap, as in the original.

var audio_specific_config := PackedByteArray()
var frames: Array[PackedByteArray] = []
var sample_rate := 0
## Frames to decode: all of them (the edit list is ignored, as in the original).
var play_frames := 0

var _data: PackedByteArray


## Returns "" on success, or what went wrong.
func open(bytes: PackedByteArray) -> String:
	_data = bytes
	var moov := _find(0, _data.size(), ["moov"])
	if moov.is_empty():
		return "no moov box"
	for trak in _children(moov[0], moov[1]):
		if trak[0] != "trak":
			continue
		var stbl := _find(trak[1], trak[2], ["mdia", "minf", "stbl"])
		if stbl.is_empty():
			continue
		var stsd := _find(stbl[0], stbl[1], ["stsd"])
		var entry: int = stsd[0] + 8
		if _data.slice(entry + 4, entry + 8).get_string_from_ascii() != "mp4a":
			continue
		var entry_end: int = entry + _u32(entry)
		# AudioSampleEntry: 8-byte box header, 28 bytes of fields, then child boxes.
		sample_rate = _u32(entry + 8 + 24) >> 16
		var esds := _find(entry + 8 + 28, entry_end, ["esds"])
		if esds.is_empty():
			return "no esds box"
		audio_specific_config = _parse_esds(esds[0], esds[1])
		_read_frames(stbl)
		play_frames = frames.size()
		return ""
	return "no AAC track"


# --- internals ---------------------------------------------------------------------------------

## Fills frames with each AAC frame's bytes, using the sample table's sizes (stsz), chunk offsets
## (stco or co64) and samples per chunk (stsc). stbl is [body start, end] of the stbl box.
func _read_frames(stbl: Array) -> void:
	var stsz := _find(stbl[0], stbl[1], ["stsz"])
	var fixed: int = _u32(stsz[0] + 4)
	var count := _u32(stsz[0] + 8)
	var sizes := PackedInt32Array()
	sizes.resize(count)
	for i in count:
		sizes[i] = fixed if fixed else _u32(stsz[0] + 12 + 4 * i)
	var offsets := PackedInt64Array()
	var stco := _find(stbl[0], stbl[1], ["stco"])
	if not stco.is_empty():
		for i in _u32(stco[0] + 4):
			offsets.append(_u32(stco[0] + 8 + 4 * i))
	else:
		var co64 := _find(stbl[0], stbl[1], ["co64"])
		for i in _u32(co64[0] + 4):
			offsets.append(_u64(co64[0] + 8 + 8 * i))
	var stsc := _find(stbl[0], stbl[1], ["stsc"])
	var runs := _u32(stsc[0] + 4)
	var sample := 0
	for chunk in offsets.size():
		# samples_per_chunk from the last run starting at or before this chunk (runs are 1-based)
		var per := 0
		for r in runs:
			if _u32(stsc[0] + 8 + 12 * r) <= chunk + 1:
				per = _u32(stsc[0] + 12 + 12 * r)
		var at := offsets[chunk]
		for i in per:
			if sample >= count:
				break
			frames.append(_data.slice(at, at + sizes[sample]))
			at += sizes[sample]
			sample += 1


## The DecoderSpecificInfo inside an ES_Descriptor.
func _parse_esds(start: int, end: int) -> PackedByteArray:
	var p := start + 4  # version and flags
	var d := _descriptor(p)  # ES_Descriptor (tag 3)
	p = d[1] + 2  # ES_ID
	var flags := _data[p]
	p += 1
	if flags & 0x80:
		p += 2
	if flags & 0x40:
		p += 1 + _data[p]
	if flags & 0x20:
		p += 2
	d = _descriptor(p)  # DecoderConfigDescriptor (tag 4)
	p = d[1] + 13
	d = _descriptor(p)  # DecoderSpecificInfo (tag 5)
	return _data.slice(d[1], mini(d[1] + d[2], end))


## [tag, body start, body size]
func _descriptor(p: int) -> Array:
	var tag := _data[p]
	p += 1
	var size := 0
	for i in 4:
		var c := _data[p]
		p += 1
		size = (size << 7) | (c & 0x7F)
		if not c & 0x80:
			break
	return [tag, p, size]


## [type, body start, end] for each box between start and end.
func _children(start: int, end: int) -> Array:
	var out := []
	var p := start
	while p + 8 <= end:
		var size := _u32(p)
		var type := _data.slice(p + 4, p + 8).get_string_from_ascii()
		var header := 8
		if size == 1:
			size = _u64(p + 8)
			header = 16
		elif size == 0:
			size = end - p
		if size < header:
			break
		out.append([type, p + header, p + size])
		p += size
	return out


## [body start, end] of the box at the end of path, or [] if missing.
func _find(start: int, end: int, path: Array) -> Array:
	for box in _children(start, end):
		if box[0] == path[0]:
			if path.size() == 1:
				return [box[1], box[2]]
			var found := _find(box[1], box[2], path.slice(1))
			if not found.is_empty():
				return found
	return []


## The big-endian 32-bit unsigned number at this offset.
func _u32(at: int) -> int:
	return (_data[at] << 24) | (_data[at + 1] << 16) | (_data[at + 2] << 8) | _data[at + 3]


## The big-endian 64-bit number at this offset.
func _u64(at: int) -> int:
	return (_u32(at) << 32) | _u32(at + 4)
