class_name BinaryPlist
extends RefCounted
## Reads Apple's binary property lists ("bplist00"): the format of the app's compiled .nib files
## and .strings files. Returns the top object as Godot values: Dictionary, Array, String, int,
## float, bool, PackedByteArray (data), null; a date as its seconds since 2001-01-01 (float); a
## keyed-archiver reference (UID) as {"CF$UID": n}, as Python's plistlib does.
##
## Format: Apple's CFBinaryPList.c. The last 32 bytes say how wide offsets and references are,
## how many objects there are, which is the top one, and where the table of object offsets
## starts. Each object begins with a marker byte: its type in the high 4 bits, a size or count in
## the low 4 (15 = the count follows as an int object). Numbers are big-endian.

const MAGIC := "bplist00"
const TRAILER_SIZE := 32

var _data: PackedByteArray
var _offsets: PackedInt64Array
var _ref_size := 0


## The top object of a binary plist, or null if the bytes aren't one.
static func parse(bytes: PackedByteArray) -> Variant:
	if bytes.size() < MAGIC.length() + TRAILER_SIZE or bytes.slice(0, MAGIC.length()).get_string_from_ascii() != MAGIC:
		return null
	var reader := BinaryPlist.new()
	return reader._read_all(bytes)


## Reads the trailer and offset table, then returns the top object (null if the trailer is bad).
func _read_all(bytes: PackedByteArray) -> Variant:
	_data = bytes
	var t := bytes.size() - TRAILER_SIZE
	var offset_size := bytes[t + 6]
	_ref_size = bytes[t + 7]
	var count := _uint(t + 8, 8)
	var top := _uint(t + 16, 8)
	var table := _uint(t + 24, 8)
	if offset_size == 0 or _ref_size == 0 or count > t or table + count * offset_size > t or top >= count:
		return null
	_offsets.resize(count)
	for i in count:
		_offsets[i] = _uint(table + i * offset_size, offset_size)
	return _object(top, 0)


## Objects nest at most this deep; deeper means a broken (or looping) file.
const MAX_DEPTH := 512


## The object at this index in the offset table, its contents read recursively; null for an
## unknown type, a bad index, or nesting deeper than MAX_DEPTH.
func _object(index: int, depth: int) -> Variant:
	if index < 0 or index >= _offsets.size() or depth > MAX_DEPTH:
		return null
	var pos := _offsets[index]
	var marker := _data[pos]
	var kind := marker >> 4
	var info := marker & 0x0F
	match kind:
		0x0:
			if info == 0x8:
				return false
			if info == 0x9:
				return true
			return null
		0x1:
			# 8-byte ints are signed, which a 64-bit Godot int already is once shifted in.
			return _uint(pos + 1, 1 << info)
		0x2:
			return _real(pos + 1, 1 << info)
		0x3:
			return _real(pos + 1, 8)
		0x4:
			var n := _count(pos, info)
			return _data.slice(n.start, n.start + n.count)
		0x5:
			var n := _count(pos, info)
			return _data.slice(n.start, n.start + n.count).get_string_from_utf8()
		0x6:
			# UTF-16, big-endian: swap each pair for Godot's little-endian reader.
			var n := _count(pos, info)
			var chars := _data.slice(n.start, n.start + n.count * 2)
			for i in range(0, chars.size(), 2):
				var hi := chars[i]
				chars[i] = chars[i + 1]
				chars[i + 1] = hi
			return chars.get_string_from_utf16()
		0x8:
			return {"CF$UID": _uint(pos + 1, info + 1)}
		0xA, 0xC:
			var n := _count(pos, info)
			var out := []
			for i in n.count:
				out.append(_object(_uint(n.start + i * _ref_size, _ref_size), depth + 1))
			return out
		0xD:
			var n := _count(pos, info)
			var out := {}
			var values: int = n.start + n.count * _ref_size
			for i in n.count:
				var key = _object(_uint(n.start + i * _ref_size, _ref_size), depth + 1)
				out[key] = _object(_uint(values + i * _ref_size, _ref_size), depth + 1)
			return out
	return null


## Where an object's contents start and how many items it has.
func _count(pos: int, info: int) -> Dictionary:
	if info != 0x0F:
		return {"start": pos + 1, "count": info}
	# The count is an int object right after the marker.
	var width := 1 << (_data[pos + 1] & 0x0F)
	return {"start": pos + 2 + width, "count": _uint(pos + 2, width)}


## The big-endian unsigned number of width bytes at pos.
func _uint(pos: int, width: int) -> int:
	var v := 0
	for i in width:
		v = (v << 8) | _data[pos + i]
	return v


## The big-endian float at pos: 4 bytes for single precision, otherwise 8 (double).
func _real(pos: int, width: int) -> float:
	var be := _data.slice(pos, pos + width)
	be.reverse()
	return be.decode_float(0) if width == 4 else be.decode_double(0)
