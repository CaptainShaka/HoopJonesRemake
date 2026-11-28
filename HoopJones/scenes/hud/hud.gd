class_name Hud
extends Node2D
## The in-game HUD over the court's baked-in frame: level, score, clock, high score. Display only;
## Game sets the values.
##
## Score and clock use the original's digit sprites (MISC1.png: yellow 0-9 for the score, red 0-9
## for the clock), one sprite per digit at the original's places. The DSEG7 Classic labels that
## drew them before are still in the scene: set Digit Style to Font to use them.

enum DigitStyle { SPRITES, FONT }

## Digits shown, padded with zeros ("0080", "08"). Past 9999 the score box shows the last four
## digits (12,345 as 2345), as the original does; the HI SCORE line shows the whole number.
@export var score_digits := 4
@export var clock_digits := 2
## The original's sprite digits, or the DSEG7 font look-alike.
@export var digit_style := DigitStyle.SPRITES:
	set(value):
		digit_style = value
		if is_node_ready():
			_apply_style()

@export_group("Sprite digits")
## The original's digit strip, from HoopJones.app/MISC1.png (270x21).
@export var digit_strip: Texture2D
## Score digits: where 0 sits in the strip and one digit's cell (yellow, 15x21, 0-9 side by side
## from x 0).
@export var score_strip_origin := Vector2i(0, 0)
@export var score_cell := Vector2i(15, 21)
## Clock digits: red, 11x15 cells from x 150 (the strip is 21 tall; the clock uses the top 15).
@export var clock_strip_origin := Vector2i(150, 0)
@export var clock_cell := Vector2i(11, 15)
## Top-left of the first digit on screen, the rest one cell apart. Initialize puts the score
## digits at x 137, 152, 167, 182 and the clock at 230, 241, with their tops at y 4 and 5.
@export var score_position := Vector2(137, 4)
@export var clock_position := Vector2(230, 5)

var _score_sprites: Array[Sprite2D] = []
var _clock_sprites: Array[Sprite2D] = []
var _score_value := 0
var _clock_value := 0

@onready var _level_label: Label = $LevelLabel
@onready var _score: Label = $Score
@onready var _score_unlit: Label = $ScoreUnlit
@onready var _clock: Label = $Clock
@onready var _hi_name: Label = $HiScoreName
@onready var _hi_score: Label = $HiScoreValue


## The largest number `count` digits can show (4 -> 9999).
static func _largest(count: int) -> int:
	return int(pow(10, count)) - 1


## Builds the digit sprites, applies the digit style and shows the current score and clock.
func _ready() -> void:
	_score_sprites = _make_digits(score_digits, score_position, score_cell)
	_clock_sprites = _make_digits(clock_digits, clock_position, clock_cell)
	_apply_style()
	set_score(_score_value)
	set_time_left(_clock_value)


## Shows "Level N" in the level label.
func set_level(level: int) -> void:
	_level_label.text = tr("Level %d") % level


## The original says "Final Level" instead of "Level N" on the last level.
func set_final_level() -> void:
	_level_label.text = tr("Final Level")


## Shows the score, zero-padded. Past what score_digits can show it keeps counting and shows the
## last digits, as the original: 12,345 shows 2345.
func set_score(score: int) -> void:
	_score_value = score
	var text := str(posmod(score, _largest(score_digits) + 1)).pad_zeros(score_digits)
	_score.text = text
	_show_digits(_score_sprites, text, score_strip_origin, score_cell)


## Shows the round clock in whole seconds, zero-padded and capped at what clock_digits can show.
func set_time_left(seconds: int) -> void:
	_clock_value = seconds
	var text := _digits(seconds, clock_digits)
	_clock.text = text
	_show_digits(_clock_sprites, text, clock_strip_origin, clock_cell)


## The top leaderboard entry, as two lines under the baked-in "HI SCORE". Shown whatever the
## score, 0 included, as in the original: a fresh list shows MEGATOUCH and 0. The whole number,
## however long: the iPhone shows 1234567 there.
func set_hi_score(player_name: String, score: int) -> void:
	_hi_name.text = player_name
	_hi_score.text = str(score)


## Creates `count` digit sprites from the digit strip, one cell apart from `at`, left to right.
func _make_digits(count: int, at: Vector2, cell: Vector2i) -> Array[Sprite2D]:
	var out: Array[Sprite2D] = []
	for i in count:
		var s := Sprite2D.new()
		s.texture = digit_strip
		s.centered = false
		s.region_enabled = true
		s.position = at + Vector2(cell.x * i, 0)
		add_child(s)
		out.append(s)
	return out


## Points each digit sprite at the strip cell for its character in `text` (all digits).
func _show_digits(
		sprites: Array[Sprite2D], text: String, origin: Vector2i, cell: Vector2i
) -> void:
	for i in mini(sprites.size(), text.length()):
		var d := text.unicode_at(i) - "0".unicode_at(0)
		sprites[i].region_rect = Rect2(origin + Vector2i(cell.x * d, 0), cell)


## Shows the sprite digits or the font labels, whichever digit_style picks.
func _apply_style() -> void:
	var sprites := digit_style == DigitStyle.SPRITES
	for s in _score_sprites + _clock_sprites:
		s.visible = sprites
	_score.visible = not sprites
	_score_unlit.visible = not sprites
	_clock.visible = not sprites


## Zero-padded and capped at what fits.
func _digits(value: int, count: int) -> String:
	return str(clampi(value, 0, _largest(count))).pad_zeros(count)
