class_name AacDecoder
extends RefCounted
## An MPEG-4 AAC-LC decoder, for the two .mp4 sounds in the app bundle (the music and the New
## Top 10 jingle), since Godot can't play AAC.
##
## Covers what AAC-LC allows: single and paired channels, long/start/short/stop windows, sine and
## KBD window shapes, mid/side and intensity stereo, noise substitution, pulse data and TNS. Not
## AAC Main/SSR/LTP or HE-AAC (SBR/PS); those fail with an error. Checked sample-for-sample
## against FFmpeg on both of the app's files.
##
## Usage: var d := AacDecoder.new(); d.configure(asc); then decode_frame(bytes) per frame, which
## returns one PackedFloat32Array of FRAME_LENGTH samples (-1..1) per channel.

const FRAME_LENGTH := 1024
const SHORT_LENGTH := 128
const SHORT_WINDOWS := 8
## AAC-LC's audio object type.
const OBJECT_TYPE_LC := 2

const ONLY_LONG := 0
const LONG_START := 1
const EIGHT_SHORT := 2
const LONG_STOP := 3

const ZERO_HCB := 0
const ESC_HCB := 11
const NOISE_HCB := 13
const INTENSITY_HCB2 := 14
const INTENSITY_HCB := 15

const ELEMENT_SCE := 0
const ELEMENT_CPE := 1
const ELEMENT_CCE := 2
const ELEMENT_LFE := 3
const ELEMENT_DSE := 4
const ELEMENT_PCE := 5
const ELEMENT_FIL := 6
const ELEMENT_END := 7

## Scalefactors are coded relative to the global gain, offset by this much (spec 4.6.2.3).
const SF_OFFSET := 100
## The noise energy starts this far below the global gain (spec 4.6.13.3).
const NOISE_OFFSET := 90
## Scalefactor and noise deltas are sent as Huffman index - 60 (the table stores them already
## shifted), the first noise energy as a 9-bit number - 256.
const NOISE_PCM_BITS := 9
const NOISE_PCM_OFFSET := 256
## KBD window alpha for long and short windows (spec 4.6.11.3.2).
const KBD_ALPHA_LONG := 4.0
const KBD_ALPHA_SHORT := 6.0
## Decoded samples are in 16-bit units; this scales them to -1..1.
const PCM_SCALE := 1.0 / 32768.0
## Largest quantised value (escape codes), for the x^(4/3) table.
const MAX_QUANT := 8191

var channels := 0
var sample_rate := 0

var _sf_index := 0
var _swb_long: PackedInt32Array
var _swb_short: PackedInt32Array
var _overlap: Array[PackedFloat32Array] = []
var _prev_shape := PackedInt32Array()
var _noise_seed := 0x1F2E3D4C

# Bit reader
var _buf := PackedByteArray()
var _pos := 0

# Shared tables, built once.
static var _tables_ready := false
static var _spec_table: Array[PackedInt32Array] = []  # per book: (index << 5) | length
static var _spec_maxlen := PackedInt32Array()
static var _spec_values: Array[PackedInt32Array] = []
static var _sf_values := PackedInt32Array()
static var _sf_table := PackedInt32Array()
static var _sf_maxlen := 0
static var _pow43 := PackedFloat32Array()
static var _windows := {}  # "sine1024", "kbd1024", "sine128", "kbd128" -> rising half
static var _imdct := {}  # coefficient count -> [twiddle cos, twiddle sin, fft cos, fft sin, bitrev]


## Reads an AudioSpecificConfig. Returns "" or what's unsupported.
func configure(asc: PackedByteArray) -> String:
	_build_tables()
	_buf = asc + PackedByteArray([0, 0, 0, 0])
	_pos = 0
	var object_type := _read(5)
	_sf_index = _read(4)
	if _sf_index == 15:
		return "explicit sample rates aren't supported"
	channels = _read(4)
	if object_type != OBJECT_TYPE_LC:
		return "audio object type %d isn't AAC-LC" % object_type
	if _read(1):
		return "960-sample frames aren't supported"
	if channels < 1 or channels > 2:
		return "%d channels aren't supported" % channels
	sample_rate = AacTables.SAMPLE_RATES[_sf_index]
	_swb_long = PackedInt32Array(AacTables.SWB_LONG[_sf_index])
	_swb_short = PackedInt32Array(AacTables.SWB_SHORT[_sf_index])
	_overlap.clear()
	for c in channels:
		var o := PackedFloat32Array()
		o.resize(FRAME_LENGTH)
		_overlap.append(o)
	_prev_shape.resize(channels)
	_prev_shape.fill(0)
	return ""


## One raw AAC frame in, one array of samples per channel out (empty on error).
func decode_frame(frame: PackedByteArray) -> Array[PackedFloat32Array]:
	_buf = frame + PackedByteArray([0, 0, 0, 0])
	_pos = 0
	var out: Array[PackedFloat32Array] = []
	while true:
		var element := _read(3)
		match element:
			ELEMENT_END:
				break
			ELEMENT_SCE, ELEMENT_LFE:
				_read(4)
				var ics := _read_ics(null)
				if ics.is_empty():
					return []
				var spec := _dequantise(ics)
				_apply_tns(ics, spec)
				out.append(_filterbank(out.size(), ics, spec))
			ELEMENT_CPE:
				var pair := _decode_cpe(out.size())
				if pair.is_empty():
					return []
				out.append_array(pair)
			ELEMENT_DSE:
				_read(4)
				var align := _read(1)
				var count := _read(8)
				if count == 255:
					count += _read(8)
				if align:
					_pos = (_pos + 7) & ~7
				_pos += 8 * count
			ELEMENT_FIL:
				var count := _read(4)
				if count == 15:
					count += _read(8) - 1
				_pos += 8 * count
			_:
				push_error("AacDecoder: element type %d isn't supported" % element)
				return []
		if _pos > (_buf.size() - 4) * 8:
			push_error("AacDecoder: frame ran past its end")
			return []
	return out


# --- syntax ------------------------------------------------------------------------------------

## Decodes a channel pair element (CPE): both channels' ICS, then mid/side and intensity
## stereo when they share an ics_info, TNS and the filterbank. Returns [left, right] ([] on error).
func _decode_cpe(first_channel: int) -> Array[PackedFloat32Array]:
	_read(4)
	var common := _read(1)
	var info := {}
	var ms_mask := 0
	var ms_used := []
	if common:
		_read_ics_info(info)
		ms_mask = _read(2)
		if ms_mask == 1:
			for g in info.group_len.size():
				var row := PackedByteArray()
				for sfb in info.max_sfb:
					row.append(_read(1))
				ms_used.append(row)
	var shared: Variant = null  # the shared ics_info, or null when each channel has its own
	if common:
		shared = info
	var left := _read_ics(shared)
	var right := _read_ics(shared)
	if left.is_empty() or right.is_empty():
		return []
	var ls := _dequantise(left)
	var rs := _dequantise(right)
	var swb: PackedInt32Array = left.swb
	if common and ms_mask:
		var win := 0
		for g in left.group_len.size():
			var glen: int = left.group_len[g]
			for sfb in left.max_sfb:
				if ms_mask == 1 and not ms_used[g][sfb]:
					continue
				if left.cb[g][sfb] >= NOISE_HCB or right.cb[g][sfb] >= NOISE_HCB:
					continue
				for w in glen:
					var base := (win + w) * SHORT_LENGTH
					for k in range(swb[sfb], swb[sfb + 1]):
						var m := ls[base + k]
						var s := rs[base + k]
						ls[base + k] = m + s
						rs[base + k] = m - s
			win += glen
	if common:
		var win := 0
		for g in right.group_len.size():
			var glen: int = right.group_len[g]
			for sfb in right.max_sfb:
				var cb: int = right.cb[g][sfb]
				if cb != INTENSITY_HCB and cb != INTENSITY_HCB2:
					continue
				var scale := pow(0.5, 0.25 * right.sf[g][sfb])
				if cb == INTENSITY_HCB2:
					scale = -scale
				if ms_mask == 1 and ms_used[g][sfb]:
					scale = -scale
				for w in glen:
					var base := (win + w) * SHORT_LENGTH
					for k in range(swb[sfb], swb[sfb + 1]):
						rs[base + k] = ls[base + k] * scale
			win += glen
	_apply_tns(left, ls)
	_apply_tns(right, rs)
	return [_filterbank(first_channel, left, ls), _filterbank(first_channel + 1, right, rs)]


## Reads ics_info into ics: window sequence and shape, max_sfb, the short-window grouping
## (group_len), and the matching band edges and TNS band limit.
func _read_ics_info(ics: Dictionary) -> void:
	_read(1)  # reserved
	ics.window_sequence = _read(2)
	ics.window_shape = _read(1)
	var group_len := PackedInt32Array([1])
	if ics.window_sequence == EIGHT_SHORT:
		ics.max_sfb = _read(4)
		var grouping := _read(7)
		for i in range(6, -1, -1):
			if (grouping >> i) & 1:
				group_len[group_len.size() - 1] += 1
			else:
				group_len.append(1)
		ics.num_windows = SHORT_WINDOWS
		ics.swb = _swb_short
		ics.tns_max = AacTables.TNS_MAX_BANDS_SHORT[_sf_index]
	else:
		ics.max_sfb = _read(6)
		ics.predictor = _read(1)
		ics.num_windows = 1
		ics.swb = _swb_long
		ics.tns_max = AacTables.TNS_MAX_BANDS_LONG[_sf_index]
	ics.group_len = group_len


## individual_channel_stream. common is the CPE's shared ics_info, or null.
func _read_ics(common) -> Dictionary:
	var ics := {}
	var gain := _read(8)
	if common == null:
		_read_ics_info(ics)
	else:
		ics.merge(common)
	if ics.get("predictor", 0):
		push_error("AacDecoder: prediction (AAC Main) isn't supported")
		return {}
	if ics.max_sfb > ics.swb.size() - 1:
		push_error("AacDecoder: too many bands")
		return {}
	_read_sections(ics)
	_read_scalefactors(ics, gain)
	ics.pulse = []
	if _read(1):
		if ics.window_sequence == EIGHT_SHORT:
			push_error("AacDecoder: pulse data in a short window")
			return {}
		var count := _read(2) + 1
		var pulse := [_read(6)]
		for i in count:
			pulse.append(Vector2i(_read(5), _read(4)))
		ics.pulse = pulse
	ics.tns = []
	if _read(1):
		_read_tns(ics)
	if _read(1):
		push_error("AacDecoder: gain control (AAC SSR) isn't supported")
		return {}
	ics.q = _read_spectral(ics)
	return ics


## Reads section_data: the Huffman codebook of every scalefactor band, as ics.cb[group][band].
func _read_sections(ics: Dictionary) -> void:
	var bits := 3 if ics.window_sequence == EIGHT_SHORT else 5
	var escape := (1 << bits) - 1
	var cb := []
	for g in ics.group_len.size():
		var row := PackedInt32Array()
		while row.size() < ics.max_sfb:
			var book := _read(4)
			var length := 0
			while true:
				var inc := _read(bits)
				length += inc
				if inc != escape:
					break
			for i in length:
				row.append(book)
		cb.append(row)
	ics.cb = cb


## Reads every band's scalefactor into ics.sf[group][band]: the gain for ordinary bands, the
## position for intensity bands, the noise energy for noise bands (0 for unused bands).
func _read_scalefactors(ics: Dictionary, global_gain: int) -> void:
	var gain := global_gain
	var noise := global_gain - NOISE_OFFSET
	var position := 0
	var first_noise := true
	var sf := []
	for g in ics.group_len.size():
		var row := PackedInt32Array()
		row.resize(ics.max_sfb)
		var books: PackedInt32Array = ics.cb[g]
		for sfb in ics.max_sfb:
			var cb := books[sfb]
			if cb == ZERO_HCB:
				row[sfb] = 0
			elif cb == INTENSITY_HCB or cb == INTENSITY_HCB2:
				position += _read_sf_delta()
				row[sfb] = position
			elif cb == NOISE_HCB:
				if first_noise:
					noise += _read(NOISE_PCM_BITS) - NOISE_PCM_OFFSET
					first_noise = false
				else:
					noise += _read_sf_delta()
				row[sfb] = noise
			else:
				gain += _read_sf_delta()
				row[sfb] = gain
		sf.append(row)
	ics.sf = sf


## Reads the TNS filters of each window into ics.tns (length, order, direction and LPC
## coefficients per filter).
func _read_tns(ics: Dictionary) -> void:
	var short: bool = ics.window_sequence == EIGHT_SHORT
	var tns := []
	for w in ics.num_windows:
		var filters := []
		var n_filt := _read(1 if short else 2)
		if n_filt:
			var coef_res := _read(1)
			for f in n_filt:
				var length := _read(4 if short else 6)
				var order := _read(3 if short else 5)
				var filter := {length = length, order = order, up = 0, lpc = PackedFloat32Array()}
				if order:
					filter.up = _read(1)
					var compress := _read(1)
					var res_bits := coef_res + 3
					var bits := res_bits - compress
					var iq := ((1 << (res_bits - 1)) - 0.5) / (PI / 2.0)
					var iq_neg := ((1 << (res_bits - 1)) + 0.5) / (PI / 2.0)
					var coefs := PackedFloat32Array()
					for i in order:
						var c := _read(bits)
						if c & (1 << (bits - 1)):
							c -= 1 << bits
						coefs.append(sin(c / (iq if c >= 0 else iq_neg)))
					filter.lpc = _parcor_to_lpc(coefs)
				filters.append(filter)
		tns.append(filters)
	ics.tns = tns


## Spectral data, in window order (window w's coefficients at w * 128 for short windows).
func _read_spectral(ics: Dictionary) -> PackedInt32Array:
	var q := PackedInt32Array()
	q.resize(FRAME_LENGTH)
	var swb: PackedInt32Array = ics.swb
	var win := 0
	for g in ics.group_len.size():
		var glen: int = ics.group_len[g]
		var books: PackedInt32Array = ics.cb[g]
		for sfb in ics.max_sfb:
			var cb := books[sfb]
			if cb == ZERO_HCB or cb >= NOISE_HCB:
				continue
			var table: PackedInt32Array = _spec_table[cb - 1]
			var maxlen: int = _spec_maxlen[cb - 1]
			var values: PackedInt32Array = _spec_values[cb - 1]
			var quad := cb < 5
			var step := 4 if quad else 2
			var unsigned := cb == 3 or cb == 4 or cb >= 7
			for w in glen:
				var base := (win + w) * SHORT_LENGTH
				var k := swb[sfb]
				var end := swb[sfb + 1]
				while k < end:
					var entry := table[_peek(maxlen)]
					_pos += entry & 31
					var at := (entry >> 5) * step
					for i in step:
						var v := values[at + i]
						if unsigned and v != 0 and _read(1):
							v = -v
						q[base + k + i] = v
					if cb == ESC_HCB:
						for i in 2:
							var v := q[base + k + i]
							if absi(v) == 16:
								var n := 4
								while _read(1):
									n += 1
								var m := _read(n) | (1 << n)
								q[base + k + i] = -m if v < 0 else m
					k += step
		win += glen
	return q


# --- reconstruction ----------------------------------------------------------------------------

## The spectrum for one ICS: pulse data added, quantised values raised to the 4/3 power and
## scaled by their scalefactors, and noise bands filled with scaled noise. Intensity bands stay 0.
func _dequantise(ics: Dictionary) -> PackedFloat32Array:
	var q: PackedInt32Array = ics.q
	if not ics.pulse.is_empty():
		var k: int = ics.swb[ics.pulse[0]]
		for i in range(1, ics.pulse.size()):
			var p: Vector2i = ics.pulse[i]
			k += p.x
			q[k] += p.y if q[k] > 0 else -p.y
	var out := PackedFloat32Array()
	out.resize(FRAME_LENGTH)
	var swb: PackedInt32Array = ics.swb
	var win := 0
	for g in ics.group_len.size():
		var glen: int = ics.group_len[g]
		var books: PackedInt32Array = ics.cb[g]
		var sfs: PackedInt32Array = ics.sf[g]
		for sfb in ics.max_sfb:
			var cb := books[sfb]
			if cb == ZERO_HCB or cb == INTENSITY_HCB or cb == INTENSITY_HCB2:
				continue
			var start := swb[sfb]
			var end := swb[sfb + 1]
			if cb == NOISE_HCB:
				for w in glen:
					var base := (win + w) * SHORT_LENGTH
					var energy := 0.0
					for k in range(start, end):
						_noise_seed = (_noise_seed * 1664525 + 1013904223) & 0xFFFFFFFF
						var v := ((_noise_seed >> 16) - 32768) / 32768.0
						out[base + k] = v
						energy += v * v
					var gain := pow(2.0, 0.25 * sfs[sfb]) / sqrt(maxf(energy, 1e-30))
					for k in range(start, end):
						out[base + k] *= gain
				continue
			var scale := pow(2.0, 0.25 * (sfs[sfb] - SF_OFFSET))
			for w in glen:
				var base := (win + w) * SHORT_LENGTH
				for k in range(start, end):
					var v := q[base + k]
					if v > 0:
						out[base + k] = _pow43[mini(v, MAX_QUANT)] * scale
					elif v < 0:
						out[base + k] = -_pow43[mini(-v, MAX_QUANT)] * scale
		win += glen
	return out


## Runs the ICS's TNS filters over its spectrum x, in place. Does nothing without TNS data.
func _apply_tns(ics: Dictionary, x: PackedFloat32Array) -> void:
	if ics.tns.is_empty():
		return
	var swb: PackedInt32Array = ics.swb
	var top_band := mini(ics.tns_max, ics.max_sfb)
	for w in ics.num_windows:
		var bottom := swb.size() - 1
		for filter in ics.tns[w]:
			var top := bottom
			bottom = maxi(0, top - filter.length)
			var order: int = filter.order
			if order == 0:
				continue
			var lpc: PackedFloat32Array = filter.lpc
			var start := swb[mini(bottom, top_band)]
			var end := swb[mini(top, top_band)]
			var size := end - start
			if size <= 0:
				continue
			var inc := 1
			if filter.up:
				inc = -1
				start = end - 1
			start += w * SHORT_LENGTH
			for m in size:
				var acc := x[start]
				for i in range(1, mini(m, order) + 1):
					acc -= x[start - i * inc] * lpc[i]
				x[start] = acc
				start += inc


## TNS reflection coefficients to the all-pole filter's coefficients (spec 4.6.9.3; lpc[0] = 1).
static func _parcor_to_lpc(parcor: PackedFloat32Array) -> PackedFloat32Array:
	var order := parcor.size()
	var a := PackedFloat32Array()
	a.resize(order + 1)
	a[0] = 1.0
	var b := a.duplicate()
	for m in range(1, order + 1):
		for i in range(1, m):
			b[i] = a[i] + parcor[m - 1] * a[m - i]
		for i in range(1, m):
			a[i] = b[i]
		a[m] = parcor[m - 1]
	return a


## Turns channel ch's spectrum into FRAME_LENGTH samples: IMDCT, windowing for the window
## sequence and shapes, and overlap-add with the previous frame's second half (kept for the next).
func _filterbank(ch: int, ics: Dictionary, x: PackedFloat32Array) -> PackedFloat32Array:
	var seq: int = ics.window_sequence
	var shape := "kbd" if ics.window_shape else "sine"
	var prev := "kbd" if _prev_shape[ch] else "sine"
	var long_prev: PackedFloat32Array = _windows[prev + "1024"]
	var long_cur: PackedFloat32Array = _windows[shape + "1024"]
	var short_prev: PackedFloat32Array = _windows[prev + "128"]
	var short_cur: PackedFloat32Array = _windows[shape + "128"]
	var buf := PackedFloat32Array()
	buf.resize(2 * FRAME_LENGTH)
	if seq == EIGHT_SHORT:
		var scale := PCM_SCALE * 2.0 / (2 * SHORT_LENGTH)
		for w in SHORT_WINDOWS:
			var y := _imdct_full(x.slice(w * SHORT_LENGTH, (w + 1) * SHORT_LENGTH))
			var left := short_prev if w == 0 else short_cur
			# Short windows sit in the middle of the frame, from 448 = (1024 - 128) / 2.
			var o := ((FRAME_LENGTH - SHORT_LENGTH) >> 1) + w * SHORT_LENGTH
			for n in SHORT_LENGTH:
				buf[o + n] += y[n] * left[n] * scale
				buf[o + SHORT_LENGTH + n] += y[SHORT_LENGTH + n] * short_cur[SHORT_LENGTH - 1 - n] * scale
	else:
		var y := _imdct_full(x)
		var scale := PCM_SCALE * 2.0 / (2 * FRAME_LENGTH)
		var flat_start := (FRAME_LENGTH - SHORT_LENGTH) >> 1  # 448
		if seq == LONG_STOP:
			for n in SHORT_LENGTH:
				buf[flat_start + n] = y[flat_start + n] * short_prev[n] * scale
			for n in range(flat_start + SHORT_LENGTH, FRAME_LENGTH):
				buf[n] = y[n] * scale
		else:
			for n in FRAME_LENGTH:
				buf[n] = y[n] * long_prev[n] * scale
		if seq == LONG_START:
			var fall := FRAME_LENGTH + flat_start  # 1472
			for n in range(FRAME_LENGTH, fall):
				buf[n] = y[n] * scale
			for n in SHORT_LENGTH:
				buf[fall + n] = y[fall + n] * short_cur[SHORT_LENGTH - 1 - n] * scale
		else:
			for n in FRAME_LENGTH:
				buf[FRAME_LENGTH + n] = y[FRAME_LENGTH + n] * long_cur[FRAME_LENGTH - 1 - n] * scale
	var overlap: PackedFloat32Array = _overlap[ch]
	var out := PackedFloat32Array()
	out.resize(FRAME_LENGTH)
	for n in FRAME_LENGTH:
		out[n] = buf[n] + overlap[n]
	_overlap[ch] = buf.slice(FRAME_LENGTH)
	_prev_shape[ch] = ics.window_shape
	return out


## y[n] = sum_k X[k] cos(2 pi / N (n + n0)(k + 1/2)) for N = 2 * X.size(), via an N/4-point FFT.
func _imdct_full(X: PackedFloat32Array) -> PackedFloat32Array:
	var n2 := X.size()
	var n := 2 * n2
	var n4 := n >> 2
	var n8 := n >> 3
	var t: Array = _imdct[n2]
	var tc: PackedFloat32Array = t[0]
	var ts: PackedFloat32Array = t[1]
	var re := PackedFloat32Array()
	var im := PackedFloat32Array()
	re.resize(n4)
	im.resize(n4)
	for k in n4:
		var a := X[2 * k]
		var b := X[n2 - 1 - 2 * k]
		re[k] = a * tc[k] - b * ts[k]
		im[k] = a * ts[k] + b * tc[k]
	_fft(re, im, t)
	for k in n4:
		var r := re[k]
		var i := im[k]
		re[k] = r * tc[k] - i * ts[k]
		im[k] = r * ts[k] + i * tc[k]
	var y := PackedFloat32Array()
	y.resize(n)
	for j in n8:
		y[2 * j] = re[n8 + j]
		y[2 * j + 1] = -im[n8 - 1 - j]
		y[n4 + 2 * j] = im[j]
		y[n4 + 2 * j + 1] = -re[n4 - 1 - j]
		y[n2 + 2 * j] = im[n8 + j]
		y[n2 + 2 * j + 1] = -re[n8 - 1 - j]
		y[3 * n4 + 2 * j] = -re[j]
		y[3 * n4 + 2 * j + 1] = im[n4 - 1 - j]
	return y


## In-place radix-2 FFT (forward, e^-i).
static func _fft(re: PackedFloat32Array, im: PackedFloat32Array, t: Array) -> void:
	var n := re.size()
	var bitrev: PackedInt32Array = t[4]
	for i in n:
		var j := bitrev[i]
		if i < j:
			var swap_re := re[i]
			re[i] = re[j]
			re[j] = swap_re
			var swap_im := im[i]
			im[i] = im[j]
			im[j] = swap_im
	var fc: PackedFloat32Array = t[2]
	var fs: PackedFloat32Array = t[3]
	var size := 2
	while size <= n:
		var half := size >> 1
		@warning_ignore("integer_division")
		var stride := n / size  # both powers of two
		var start := 0
		while start < n:
			for k in half:
				var c := fc[k * stride]
				var s := fs[k * stride]
				var a := start + k
				var b := a + half
				var t_re := re[b] * c - im[b] * s
				var t_im := re[b] * s + im[b] * c
				re[b] = re[a] - t_re
				im[b] = im[a] - t_im
				re[a] += t_re
				im[a] += t_im
			start += size
		size <<= 1


# --- bits and tables ---------------------------------------------------------------------------

## Reads the next n bits as an unsigned number, most significant first.
func _read(n: int) -> int:
	var v := 0
	for i in n:
		v = (v << 1) | ((_buf[_pos >> 3] >> (7 - (_pos & 7))) & 1)
		_pos += 1
	return v


## The next n bits (n <= 24) without moving.
func _peek(n: int) -> int:
	var b := _pos >> 3
	var word := (_buf[b] << 24) | (_buf[b + 1] << 16) | (_buf[b + 2] << 8) | _buf[b + 3]
	return ((word << (_pos & 7)) & 0xFFFFFFFF) >> (32 - n)


## Reads one scalefactor Huffman code and returns its delta.
func _read_sf_delta() -> int:
	var entry := _sf_table[_peek(_sf_maxlen)]
	_pos += entry & 31
	return _sf_values[entry >> 5]


## Builds the shared Huffman lookup tables, x^(4/3) table, windows and IMDCT tables, once.
static func _build_tables() -> void:
	if _tables_ready:
		return
	for book in AacTables.SPECTRAL_LENGTHS.size():
		var built := _canonical_table(PackedByteArray(AacTables.SPECTRAL_LENGTHS[book]))
		_spec_table.append(built[0])
		_spec_maxlen.append(built[1])
		_spec_values.append(PackedInt32Array(AacTables.SPECTRAL_VALUES[book]))
	_sf_values = PackedInt32Array(AacTables.HCB_SF_VALUES)
	var sf := _canonical_table(PackedByteArray(AacTables.HCB_SF_LENGTHS))
	_sf_table = sf[0]
	_sf_maxlen = sf[1]
	_pow43.resize(MAX_QUANT + 1)
	for i in MAX_QUANT + 1:
		_pow43[i] = pow(i, 4.0 / 3.0)
	_windows["sine1024"] = _sine_window(FRAME_LENGTH)
	_windows["sine128"] = _sine_window(SHORT_LENGTH)
	_windows["kbd1024"] = _kbd_window(FRAME_LENGTH, KBD_ALPHA_LONG)
	_windows["kbd128"] = _kbd_window(SHORT_LENGTH, KBD_ALPHA_SHORT)
	for n2 in [FRAME_LENGTH, SHORT_LENGTH]:
		_imdct[n2] = _imdct_tables(n2)
	_tables_ready = true


## Lookup table indexed by the next maxlen bits: (code index << 5) | code length.
static func _canonical_table(lengths: PackedByteArray) -> Array:
	var maxlen := 0
	for l in lengths:
		maxlen = maxi(maxlen, l)
	var table := PackedInt32Array()
	table.resize(1 << maxlen)
	var code := 0
	var prev_len: int = lengths[0]
	for i in lengths.size():
		var l: int = lengths[i]
		if i > 0:
			code = (code + 1) << (l - prev_len)
		prev_len = l
		var first := code << (maxlen - l)
		var entry := (i << 5) | l
		for j in 1 << (maxlen - l):
			table[first + j] = entry
	return [table, maxlen]


## Sine window, rising half of length n.
static func _sine_window(n: int) -> PackedFloat32Array:
	var w := PackedFloat32Array()
	w.resize(n)
	for i in n:
		w[i] = sin(PI / (2 * n) * (i + 0.5))
	return w


## Kaiser-Bessel-derived window, rising half of length n (spec 4.6.11.3.2).
static func _kbd_window(n: int, alpha: float) -> PackedFloat32Array:
	var kaiser := PackedFloat64Array()
	kaiser.resize(n + 1)
	var total := 0.0
	for i in n + 1:
		var r := 2.0 * i / n - 1.0
		kaiser[i] = _bessel_i0(PI * alpha * sqrt(maxf(0.0, 1.0 - r * r)))
		total += kaiser[i]
	var w := PackedFloat32Array()
	w.resize(n)
	var acc := 0.0
	for i in n:
		acc += kaiser[i]
		w[i] = sqrt(acc / total)
	return w


## The zeroth-order modified Bessel function of the first kind, I0(x), from its series.
static func _bessel_i0(x: float) -> float:
	var sum := 1.0
	var term := 1.0
	var k := 1
	while true:
		term *= (x / 2.0 / k) * (x / 2.0 / k)
		sum += term
		k += 1
		if term < 1e-12 * sum:
			return sum
	return sum


## [twiddle cos, twiddle sin, FFT cos, FFT sin, bit reversal] for n2 coefficients.
static func _imdct_tables(n2: int) -> Array:
	var n := 2 * n2
	var n4 := n >> 2
	var tc := PackedFloat32Array()
	var ts := PackedFloat32Array()
	for k in n4:
		var angle := 2.0 * PI * (k + 0.125) / n
		tc.append(cos(angle))
		ts.append(-sin(angle))
	var fc := PackedFloat32Array()
	var fs := PackedFloat32Array()
	for k in n4 >> 1:
		fc.append(cos(-2.0 * PI * k / n4))
		fs.append(sin(-2.0 * PI * k / n4))
	var bits := 0
	while (1 << bits) < n4:
		bits += 1
	var bitrev := PackedInt32Array()
	for i in n4:
		var r := 0
		for b in bits:
			if i & (1 << b):
				r |= 1 << (bits - 1 - b)
		bitrev.append(r)
	return [tc, ts, fc, fs, bitrev]
