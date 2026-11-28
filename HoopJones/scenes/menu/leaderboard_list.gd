class_name LeaderboardList
extends Control
## My Top 10 as a table, one line per row: place, name, date, score, in columns every row shares.
## The names start together; the dates and the scores are right-justified, the scores at the
## list's right edge; column_gap separates the columns in place of the original's " - ". The date
## and score columns are as wide as the widest in the list, and the names get the room left.
##
## A name too long for its column is cut off at the column's edge and scrolls: all such names
## wait pause_time, slide left together at scroll_speed until each one's end shows, wait
## pause_time again once the longest is done, and jump back to the start. The dates and scores
## never move, so they are always readable.
##
## Menu adds one over the list's place (Menu.scroll_long_names) and fills it with show_rows().

## The rows' text style: the list's own (font, size, colour, line spacing).
@export var label_settings: LabelSettings
## Seconds every long name waits at its start, and at its end before jumping back.
@export var pause_time := 1.5
## How fast the long names slide, in px a second.
@export var scroll_speed := 30.0
## The least room the name column keeps, even beside very wide dates and scores.
@export var min_name_width := 40.0
## Space between the name, date and score columns, in px.
@export var column_gap := 14.0

var _rows: Array[Dictionary] = []  # per row: name (Label), overflow (px it must slide), text
var _time := 0.0  # seconds into the current scroll cycle


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE


## Shows `rows`, each [place, name, date, score] (Leaderboard.row_parts), and starts the scroll
## cycle from the beginning.
func show_rows(rows: Array) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_rows.clear()
	_time = 0.0
	var height := label_settings.font.get_height(label_settings.font_size)
	var pitch := height + label_settings.line_spacing
	# The columns, from the widest entry of each.
	var place_w := 0.0
	var date_w := 0.0
	var score_w := 0.0
	for row in rows:
		place_w = maxf(place_w, _width(row[0]))
		date_w = maxf(date_w, _width(row[2]))
		score_w = maxf(score_w, _width(row[3]))
	var score_x := size.x - score_w
	var date_x := score_x - column_gap - date_w
	var name_w := maxf(date_x - column_gap - place_w, min_name_width)
	for i in rows.size():
		var y := i * pitch
		var player: String = rows[i][1]
		_label(rows[i][0], Vector2(0.0, y), self)
		# The name column clips sideways only: a little taller than the text, for accents and
		# emoji.
		var clip := Control.new()
		clip.clip_contents = true
		clip.mouse_filter = MOUSE_FILTER_IGNORE
		clip.position = Vector2(place_w, y - height * 0.5)
		clip.size = Vector2(name_w, height * 2.0)
		add_child(clip)
		var name_label := _label(player, Vector2(0.0, height * 0.5), clip)
		_right_justified(rows[i][2], Vector2(date_x, y), date_w)
		_right_justified(rows[i][3], Vector2(score_x, y), score_w)
		_rows.append({
			"name": name_label,
			"overflow": maxf(_width(player) - name_w, 0.0),
			"text": "%s%s - %s - %s" % Array(rows[i]),
		})
	_place_names()


## Row `row` as the original writes it, e.g. "1.   Shaka - 9/2/17 - 2,982".
func row_text(row: int) -> String:
	return _rows[row].text


## How far row `row`'s name has slid at the moment (its own overflow at most).
func scroll_offset(row: int) -> float:
	return -_rows[row].name.position.x


## True when row `row`'s name is too long for its column (so it scrolls).
func scrolls(row: int) -> bool:
	return _rows[row].overflow > 0.0


func _process(delta: float) -> void:
	if not is_visible_in_tree() or _rows.is_empty():
		return
	_time += delta
	if _time >= _cycle_time():
		_time = 0.0
	_place_names()


## Moves every long name to where the cycle has it now.
func _place_names() -> void:
	var slid := clampf(_time - pause_time, 0.0, INF) * scroll_speed
	for row in _rows:
		row.name.position.x = -minf(slid, row.overflow)


## The pause, the slide of the longest name, and the pause at the end.
func _cycle_time() -> float:
	var longest := 0.0
	for row in _rows:
		longest = maxf(longest, row.overflow)
	if longest <= 0.0:
		return INF  # nothing scrolls
	return pause_time + longest / scroll_speed + pause_time


func _label(text: String, at: Vector2, parent: Control) -> Label:
	var label := Label.new()
	label.label_settings = label_settings
	label.text = text
	label.position = at
	label.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


## A label right-justified in a column `width` px wide starting at `at`.
func _right_justified(text: String, at: Vector2, width: float) -> void:
	var label := _label(text, at, self)
	label.size.x = width
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _width(text: String) -> float:
	return label_settings.font.get_string_size(
			text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_settings.font_size).x
