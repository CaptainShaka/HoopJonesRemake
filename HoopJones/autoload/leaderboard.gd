extends Node
## The local "My Top 10" leaderboard and the saved player settings. Autoload "Leaderboard".
##
## Saved to hoop_jones.cfg in the save folder (user:// unless --savedir or --portable moves it, see
## GameFolders). A fresh list is ten `default_name` rows scoring 0, the same as a fresh install of
## the original; a score gets in when it beats the 10th entry.

## The list or the way it is shown changed (a save, a debug sample, the date style): My Top 10
## redraws if it's on screen.
signal changed

## The save file's name, in the save folder.
@export var save_file := "hoop_jones.cfg"
## Where it's saved; set in _ready.
var save_path := ""
## How many scores the list keeps: a top 10, like the original.
@export var entry_count := 10
## Name on the empty rows of a fresh list (the original's).
@export var default_name := "MEGATOUCH"
## Name a score is saved under when nothing was typed (the original's).
@export var empty_name := "Player"

@export_group("Player names")
## Longest name kept, in characters as a player sees them (an emoji or an accented letter counts
## as one): once the box holds this many, only deleting works. The original kept 12; a longer
## name scrolls on My Top 10 (LeaderboardList).
@export var name_max_length := 24
## Most code points one character may be built from. Emoji like a family or a couple with skin
## tones need up to 10; "Zalgo" text stacks dozens of accents on one letter to smear it over the
## rows above and below, and gets cut back to this.
@export var max_codepoints_per_character := 10
@export_group("")

## {"name": String, "date": String, "score": int}, best first. The date is saved as YYYY-MM-DD and
## shown in the player's region's short date format (format_date), as the original saves the date
## itself and shows it the way the iPhone's region setting does.
var entries: Array[Dictionary] = []
## The region whose short date format the list uses, e.g. "en_GB". Empty: the system's
## (OS.get_locale()).
var date_locale := "":
	set(value):
		date_locale = value
		changed.emit()
## Pre-filled in the Enter Name box.
var last_name := ""
## Help & Options > Sound.
var sound_on := true:
	set(value):
		sound_on = value
		Sfx.enabled = value
## Leaderboard > Sync Scores. There are no online scores any more; the switch is only for looks.
var sync_on := false


## `text` split into the characters a player sees (grapheme clusters), so an emoji with a skin
## tone, a flag or a letter with its accents stays together.
static func characters(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var start := 0
	for end in TextServerManager.get_primary_interface().string_get_character_breaks(text):
		out.append(text.substr(start, end - start))
		start = end
	# In case the text server returned nothing (no ICU data).
	if start < text.length():
		for i in range(start, text.length()):
			out.append(text[i])
	return out


## `n` with its English suffix: 1st, 2nd, 3rd, 4th, 11th, 22nd.
func ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suffix]


## `n` with commas between the thousands, e.g. 2982 -> "2,982".
static func with_commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## Short date formats by region (language_COUNTRY) or by language, as Unicode CLDR has them, which
## is what the iPhone uses for its short dates. y is the full year, yy its last two digits, M / d the
## month / day, MM / dd with a leading zero. A region that isn't listed uses its language's entry,
## and a language that isn't listed uses the US format.
const SHORT_DATE_FORMATS := {
	"en": "M/d/yy", "en_GB": "dd/MM/y", "en_IE": "dd/MM/y", "en_NZ": "d/MM/yy", "en_AU": "d/M/yy",
	"en_CA": "y-MM-dd", "en_IN": "dd/MM/yy", "en_ZA": "y/MM/dd",
	"de": "dd.MM.yy", "fr": "dd/MM/y", "fr_CA": "y-MM-dd", "es": "d/M/yy", "it": "dd/MM/yy",
	"pt": "dd/MM/y", "nl": "dd-MM-y", "sv": "y-MM-dd", "da": "dd.MM.y", "nb": "dd.MM.y",
	"fi": "d.M.y", "pl": "d.MM.y", "ru": "dd.MM.y", "ja": "y/MM/dd", "zh": "y/M/d", "ko": "yy. M. d.",
}


## Today's date as the list saves it, YYYY-MM-DD.
static func today() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]


## A saved date shown in the short date format of `locale` (date_locale or the system's when
## empty), e.g. "2026-11-27" -> "11/27/26" in the US, "27/11/2026" in the UK. A date from an older
## save (M/D/YY) is read too; text that isn't a date comes back as it is.
func format_date(date: String, locale := "") -> String:
	var d := _parse_date(date)
	if d.is_empty():
		return date
	var code := locale if not locale.is_empty() else date_locale
	if code.is_empty():
		code = OS.get_locale()
	var pattern: String = SHORT_DATE_FORMATS.get(code, SHORT_DATE_FORMATS.get(
			code.get_slice("_", 0), SHORT_DATE_FORMATS["en"]))
	var out := ""
	var i := 0
	while i < pattern.length():
		var c := pattern[i]
		var run := 1
		while i + run < pattern.length() and pattern[i + run] == c:
			run += 1
		match c:
			"y":
				out += "%02d" % (d.year % 100) if run == 2 else str(d.year)
			"M":
				out += "%02d" % d.month if run >= 2 else str(d.month)
			"d":
				out += "%02d" % d.day if run >= 2 else str(d.day)
			_:
				out += c.repeat(run)
		i += run
	return out


## {year, month, day} from YYYY-MM-DD, or from M/D/YY (or M/D/YYYY), the format of older saves;
## {} if `date` is neither.
static func _parse_date(date: String) -> Dictionary:
	var parts: PackedStringArray
	var year := 0
	var month := 0
	var day := 0
	if date.count("-") == 2:
		parts = date.split("-")
		if not (parts[0].is_valid_int() and parts[1].is_valid_int() and parts[2].is_valid_int()):
			return {}
		year = parts[0].to_int()
		month = parts[1].to_int()
		day = parts[2].to_int()
	elif date.count("/") == 2:
		parts = date.split("/")
		if not (parts[0].is_valid_int() and parts[1].is_valid_int() and parts[2].is_valid_int()):
			return {}
		month = parts[0].to_int()
		day = parts[1].to_int()
		year = parts[2].to_int()
		if parts[2].length() <= 2:
			year += 2000
	else:
		return {}
	if month < 1 or month > 12 or day < 1 or day > 31 or year < 1:
		return {}
	return {"year": year, "month": month, "day": day}


## Treated as a space: control characters (tabs, line breaks), Unicode spaces, and the "blank"
## letters people use to fake an empty name (Hangul fillers, braille blank).
static func _is_space(c: int) -> bool:
	return (
			c < 32
			or (c >= 127 and c <= 160)
			or c == 0x1680
			or (c >= 0x2000 and c <= 0x200a)
			or c == 0x2028
			or c == 0x2029
			or c == 0x202f
			or c == 0x205f
			or c == 0x3000
			or c == 0x115f
			or c == 0x1160
			or c == 0x3164
			or c == 0xffa0
			or c == 0x2800
	)


## Invisible formatting that can hide or rearrange text: zero-width space, left/right marks,
## direction embeds/overrides/isolates, word joiner and friends, byte-order mark, interlinear
## annotations. The zero-width joiner/non-joiner and the variation selectors stay: emoji
## sequences and some scripts need them.
static func _is_invisible(c: int) -> bool:
	return (
			c == 0x200b
			or c == 0x200e
			or c == 0x200f
			or (c >= 0x202a and c <= 0x202e)
			or (c >= 0x2060 and c <= 0x206f)
			or c == 0xfeff
			or (c >= 0xfff9 and c <= 0xfffb)
	)


## Works out the save path and loads the list and settings.
func _ready() -> void:
	save_path = GameFolders.save_folder() + save_file
	_load()


## Whether `score` beats the current 10th place.
func qualifies(score: int) -> bool:
	return score > entries[entry_count - 1].score


## Inserts a score and saves. Returns its place, 1 = top. A tie goes below the older score.
## The name goes through clean_name() first; an empty one is saved as empty_name. Spaces are kept
## as typed, as in the original, so a name of only spaces is saved as those spaces. The Enter Name
## box is pre-filled next time with what was typed, so an empty name stays empty there, as in
## the original.
func add(player_name: String, score: int) -> int:
	player_name = clean_name(player_name)
	last_name = player_name
	if player_name.is_empty():
		player_name = empty_name
	var row := {"name": player_name, "date": today(), "score": score}
	var place := entry_count
	for i in entry_count:
		if score > entries[i].score:
			place = i
			break
	entries.insert(place, row)
	entries.resize(entry_count)
	save()
	return place + 1


## The place a score would get, without adding it (for "New Top 10 Score / 6th"). 0 = none.
func place_for(score: int) -> int:
	for i in entry_count:
		if score > entries[i].score:
			return i + 1
	return 0


## A name as typed so far, made safe to keep typing. Line breaks, tabs and odd spaces become a
## plain space, control and invisible characters go, each character is held to
## max_codepoints_per_character and the whole to name_max_length. Anything else is allowed (any
## script, symbols, emoji), like Steam names. Spaces stay as typed. The Enter Name box runs every
## change through this.
func fit_name(raw: String) -> String:
	var filtered := ""
	for i in raw.length():
		var c := raw.unicode_at(i)
		if _is_space(c):
			filtered += " "
		elif not _is_invisible(c):
			filtered += String.chr(c)
	var out := ""
	var count := 0
	for ch in characters(filtered):
		if count == name_max_length:
			break
		out += ch.left(max_codepoints_per_character)
		count += 1
	return out


## A name as it is saved: fit_name(), with its spaces left as typed (the original saves the text
## box as it is: no trimming, and a run of spaces stays a run). Returns "" only when nothing that
## can go in a name was typed; the caller picks the fallback.
func clean_name(raw: String) -> String:
	return fit_name(raw)


## The top entry: the best score on the list.
func best() -> Dictionary:
	return entries[0]


## One row, e.g. "1.   Shaka - 9/2/17 - 2,982" in the US. As in the original, places 1-9 are
## followed by three spaces and 10 by one (so the names line up), then name - date (format_date) -
## score with thousands commas. A row too wide for the list wraps onto a second line there, as on
## the iPhone ("1.   MILLIONAIRE - 1/15/26 -" / "1,234,567").
func format_row(i: int) -> String:
	var parts := row_parts(i)
	return "%s%s - %s - %s" % [parts[0], parts[1], parts[2], parts[3]]


## Row `i` (format_row) in its parts: [place with its spaces, name, date, score].
func row_parts(i: int) -> PackedStringArray:
	var e: Dictionary = entries[i]
	var place := "%d.%s" % [i + 1, "   " if i + 1 < 10 else " "]
	return PackedStringArray([place, e.name, format_date(e.date), with_commas(e.score)])


## Resets the list to entry_count default_name rows scoring 0, dated today, and saves.
func clear() -> void:
	entries.clear()
	for i in entry_count:
		entries.append({"name": default_name, "date": today(), "score": 0})
	save()


## Debug: shows `rows` ({name, score, date}, checked as a save file's rows are) in place of the
## list, best first, without saving it. debug_reload() brings the saved list back.
func debug_show(rows: Array) -> void:
	entries.clear()
	for row in rows:
		entries.append(_checked_row(row))
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	changed.emit()


## Debug: the saved list again, as it is in the save file.
func debug_reload() -> void:
	_load()
	changed.emit()


## Clear Leaderboard (Help & Options): a fresh list as on a new install (clear) with no last name,
## and the backup of the old list deleted so it can't come back. Sound and Sync stay as they are.
func wipe() -> void:
	last_name = ""
	clear()
	if FileAccess.file_exists(_backup_path()):
		DirAccess.remove_absolute(_backup_path())


## Writes the list, the last name typed and the Sound and Sync switches to save_path. Safely: the
## new file is written beside the old one first and only then takes its place, and the old one is
## kept as a backup (_backup_path), so a crash or a full disk while saving never loses the list.
func save() -> void:
	changed.emit()
	var cfg := ConfigFile.new()
	cfg.set_value("leaderboard", "entries", entries)
	cfg.set_value("player", "last_name", last_name)
	cfg.set_value("options", "sound", sound_on)
	cfg.set_value("options", "sync", sync_on)
	var temp := save_path + ".tmp"
	if cfg.save(temp) != OK:
		DirAccess.remove_absolute(temp)
		return  # the old file is untouched
	if FileAccess.file_exists(save_path):
		DirAccess.copy_absolute(save_path, _backup_path())
	if DirAccess.rename_absolute(temp, save_path) != OK:
		# Where a rename won't replace a file, make room first; the backup holds the old one.
		DirAccess.remove_absolute(save_path)
		DirAccess.rename_absolute(temp, save_path)


## The previous save, kept by save().
func _backup_path() -> String:
	return save_path + ".bak"


## Reads save_path. The file can be edited by hand, so every row is checked on the way in: names
## are cleaned, a score that isn't a whole number becomes 0, a date from an older save (M/D/YY) is
## turned into YYYY-MM-DD, one that isn't a date becomes today,
## and a row that isn't a row at all becomes a default one. The rows are then put back in score
## order. A file that is missing or can't be read gives way to the backup (see save()); with
## neither, or a list of the wrong length, the list starts fresh.
func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		cfg = ConfigFile.new()  # nothing half-read from the bad file
		if cfg.load(_backup_path()) != OK:
			clear()
			return
	entries.clear()
	var rows = cfg.get_value("leaderboard", "entries", [])
	if not rows is Array:
		rows = []
	for e in rows:
		entries.append(_checked_row(e))
	if entries.size() != entry_count:
		clear()
	else:
		entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	last_name = clean_name(str(cfg.get_value("player", "last_name", "")))
	sound_on = _bool_or(cfg.get_value("options", "sound", true), true)
	sync_on = _bool_or(cfg.get_value("options", "sync", false), false)


## A leaderboard row from the save file, with a clean name, an int score of 0 or more and a
## YYYY-MM-DD date, whatever the file held.
func _checked_row(e: Variant) -> Dictionary:
	var row: Dictionary = e if e is Dictionary else {}
	var n := clean_name(str(row.get("name", "")))
	var score: Variant = row.get("score", 0)
	if score is float and is_finite(score):
		score = int(score)
	var d := _parse_date(row.get("date", "")) if row.get("date", "") is String else {}
	return {
		"name": n if not n.is_empty() else default_name,
		"score": maxi(score, 0) if score is int else 0,
		"date": "%04d-%02d-%02d" % [d.year, d.month, d.day] if not d.is_empty() else today(),
	}


## value when it's a bool, otherwise fallback.
static func _bool_or(value: Variant, fallback: bool) -> bool:
	return value if value is bool else fallback
