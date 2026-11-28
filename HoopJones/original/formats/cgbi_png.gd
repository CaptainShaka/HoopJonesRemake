class_name CgbiPng
extends RefCounted
## Reads the PNGs inside an iPhone app bundle.
##
## Xcode rewrites an app's PNGs into Apple's "CgBI" variant: the pixels are stored BGRA instead of
## RGBA, with the colour already multiplied by alpha, and the image data is a raw deflate stream
## with no zlib header or checksum. Godot's PNG loader (libpng) rejects these, so this undoes all
## three. Ordinary PNGs are handed straight to Godot.
##
## decode() always returns ordinary straight-alpha pixels. For a CgBI PNG it runs unpremultiply(),
## which turns the stored premultiplied pixels back into what the original game's art looked like
## before Xcode crushed it; an ordinary PNG is already straight, so it's left as it is.

const SIGNATURE := [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
## The only pixel layout Hoop Jones uses: 8 bits per channel, colour type 6 (RGBA), no interlace.
const BIT_DEPTH := 8
const COLOR_TYPE_RGBA := 6
const BYTES_PER_PIXEL := 4
## Bytes fed to the inflater per call.
const INFLATE_CHUNK := 32768


## Straight-alpha RGBA pixels, from a CgBI or an ordinary PNG. Returns null and pushes an error on
## bad data.
static func decode(bytes: PackedByteArray) -> Image:
	if bytes.size() < 8 or bytes.slice(0, 8) != PackedByteArray(SIGNATURE):
		push_error("CgbiPng: not a PNG")
		return null
	var pos := 8
	var is_cgbi := false
	var width := 0
	var height := 0
	var idat := PackedByteArray()
	while pos + 8 <= bytes.size():
		var length := _be32(bytes, pos)
		var type := bytes.slice(pos + 4, pos + 8).get_string_from_ascii()
		var data_start := pos + 8
		match type:
			"CgBI":
				is_cgbi = true
			"IHDR":
				width = _be32(bytes, data_start)
				height = _be32(bytes, data_start + 4)
				var depth := bytes[data_start + 8]
				var color := bytes[data_start + 9]
				var interlace := bytes[data_start + 12]
				if depth != BIT_DEPTH or color != COLOR_TYPE_RGBA or interlace != 0:
					if is_cgbi:
						push_error("CgbiPng: unsupported layout (depth %d, colour %d, interlace %d)"
								% [depth, color, interlace])
						return null
			"IDAT":
				idat.append_array(bytes.slice(data_start, data_start + length))
			"IEND":
				break
		pos = data_start + length + 4  # data + CRC
	if not is_cgbi:
		var plain := Image.new()
		if plain.load_png_from_buffer(bytes) != OK:
			return null
		plain.convert(Image.FORMAT_RGBA8)
		return plain
	var stride := width * BYTES_PER_PIXEL
	var filtered := inflate_raw(idat, height * (stride + 1))
	if filtered.size() != height * (stride + 1):
		push_error("CgbiPng: image data is %d bytes, expected %d" % [filtered.size(), height * (stride + 1)])
		return null
	var img := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, _unfilter_bgra(filtered, width, height))
	unpremultiply(img)
	return img


## Inflates a raw deflate stream (no zlib header or checksum), as found in CgBI image data and in
## zip entries. Godot's own decompress() insists on a checksum it can verify, but its streaming
## inflater happily hands out the data as it goes: prefixing a zlib header and never sending the
## checksum gets everything out.
static func inflate_raw(raw: PackedByteArray, expected_size := -1) -> PackedByteArray:
	var gz := StreamPeerGZIP.new()
	# true = zlib framing (Godot calls it "deflate"), which is why the header goes in front.
	gz.start_decompression(true, INFLATE_CHUNK * 2)
	var input := PackedByteArray([0x78, 0x9C]) + raw
	var out := PackedByteArray()
	var pos := 0
	var stalls := 0
	while pos < input.size() or gz.get_available_bytes() > 0:
		var took := 0
		if pos < input.size():
			var res: Array = gz.put_partial_data(input.slice(pos, mini(pos + INFLATE_CHUNK, input.size())))
			if res[0] != OK:
				break
			took = res[1]
			pos += took
		var available := gz.get_available_bytes()
		if available > 0:
			out.append_array(gz.get_data(available)[1])
		elif took == 0:
			# Nothing in, nothing out: the stream has ended (or is broken).
			stalls += 1
			if stalls > 4:
				break
		if expected_size > 0 and out.size() >= expected_size:
			break
	if expected_size > 0 and out.size() > expected_size:
		out.resize(expected_size)
	return out


## Straight alpha from premultiplied: colour * 255 / alpha, rounded to nearest. Fully transparent
## pixels become transparent black.
static func unpremultiply(image: Image) -> void:
	var data := image.get_data()
	var n := data.size()
	var i := 0
	while i < n:
		var a := data[i + 3]
		if a == 0:
			data[i] = 0
			data[i + 1] = 0
			data[i + 2] = 0
		elif a != 255:
			var half := a >> 1
			@warning_ignore_start("integer_division")
			data[i] = mini((data[i] * 255 + half) / a, 255)
			data[i + 1] = mini((data[i + 1] * 255 + half) / a, 255)
			data[i + 2] = mini((data[i + 2] * 255 + half) / a, 255)
			@warning_ignore_restore("integer_division")
		i += 4
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, data)


# --- internals ---------------------------------------------------------------------------------

## PNG filters undone row by row, with BGRA swapped to RGBA on the way out. The filters refer to
## the same channel one pixel left/above, so they work on the stored (BGRA) bytes.
static func _unfilter_bgra(src: PackedByteArray, width: int, height: int) -> PackedByteArray:
	var bpp := BYTES_PER_PIXEL
	var stride := width * bpp
	var prev := PackedByteArray()
	prev.resize(stride)
	var cur := PackedByteArray()
	cur.resize(stride)
	var out := PackedByteArray()
	out.resize(stride * height)
	var s := 0
	for row in height:
		var filter := src[s]
		s += 1
		match filter:
			0:
				for x in stride:
					cur[x] = src[s + x]
			1:
				for x in bpp:
					cur[x] = src[s + x]
				for x in range(bpp, stride):
					cur[x] = (src[s + x] + cur[x - bpp]) & 255
			2:
				for x in stride:
					cur[x] = (src[s + x] + prev[x]) & 255
			3:
				for x in bpp:
					cur[x] = (src[s + x] + (prev[x] >> 1)) & 255
				for x in range(bpp, stride):
					cur[x] = (src[s + x] + ((cur[x - bpp] + prev[x]) >> 1)) & 255
			4:
				for x in bpp:
					cur[x] = (src[s + x] + prev[x]) & 255
				for x in range(bpp, stride):
					var a := cur[x - bpp]
					var b := prev[x]
					var c := prev[x - bpp]
					var p := a + b - c
					var pa := absi(p - a)
					var pb := absi(p - b)
					var pc := absi(p - c)
					var pred := a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
					cur[x] = (src[s + x] + pred) & 255
			_:
				push_error("CgbiPng: bad filter type %d on row %d" % [filter, row])
				return PackedByteArray()
		s += stride
		var o := row * stride
		var x := 0
		while x < stride:
			out[o + x] = cur[x + 2]
			out[o + x + 1] = cur[x + 1]
			out[o + x + 2] = cur[x]
			out[o + x + 3] = cur[x + 3]
			x += 4
		var swap := prev
		prev = cur
		cur = swap
	return out


## The big-endian 32-bit unsigned number at this offset.
static func _be32(b: PackedByteArray, at: int) -> int:
	return (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3]

