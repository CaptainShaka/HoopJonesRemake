class_name WavFile
extends RefCounted
## Reads the WAV sound effects in the app bundle.
##
## They are plain 16-bit PCM, but Apple's tools left extra chunks after the samples (_PMX, Cr8r,
## DISP, LIST). Only "fmt " and "data" matter; everything else is skipped, so the samples come
## out bit for bit as stored.

const FORMAT_PCM := 1


## An AudioStreamWAV holding the file's samples, or null (with an error) if it can't be read.
static func parse(bytes: PackedByteArray) -> AudioStreamWAV:
	if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" \
			or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		push_error("WavFile: not a WAV file")
		return null
	var channels := 0
	var rate := 0
	var bits := 0
	var samples := PackedByteArray()
	var found_data := false
	var pos := 12
	while pos + 8 <= bytes.size():
		var id := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := bytes.decode_u32(pos + 4)
		var body := pos + 8
		if id == "fmt ":
			if bytes.decode_u16(body) != FORMAT_PCM:
				push_error("WavFile: only PCM is supported")
				return null
			channels = bytes.decode_u16(body + 2)
			rate = bytes.decode_u32(body + 4)
			bits = bytes.decode_u16(body + 14)
		elif id == "data":
			samples = bytes.slice(body, mini(body + size, bytes.size()))
			found_data = true
		# Chunks are padded to an even length.
		pos = body + size + (size & 1)
	if not found_data or channels == 0:
		push_error("WavFile: no fmt or data chunk")
		return null
	var stream := AudioStreamWAV.new()
	stream.mix_rate = rate
	stream.stereo = channels == 2
	match bits:
		8:
			# WAV stores 8-bit as unsigned; Godot wants signed.
			for i in samples.size():
				samples[i] = (samples[i] - 128) & 255
			stream.format = AudioStreamWAV.FORMAT_8_BITS
		16:
			stream.format = AudioStreamWAV.FORMAT_16_BITS
		_:
			push_error("WavFile: %d-bit samples aren't supported" % bits)
			return null
	stream.data = samples
	return stream


## 16-bit PCM from float samples (-1..1), one array per channel, as an AudioStreamWAV.
static func from_float(channels: Array[PackedFloat32Array], rate: int) -> AudioStreamWAV:
	var frames := channels[0].size()
	var count := channels.size()
	var data := PackedByteArray()
	data.resize(frames * count * 2)
	var o := 0
	for i in frames:
		for c in count:
			data.encode_s16(o, clampi(roundi(channels[c][i] * 32768.0), -32768, 32767))
			o += 2
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = count == 2
	stream.data = data
	return stream
