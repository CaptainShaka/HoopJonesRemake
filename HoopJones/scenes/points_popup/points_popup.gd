class_name PointsPopup
extends Label
## The floating "2" / "3" / "5" at the top-left of the backboard when a basket goes in. A child
## of the hoop, so it moves with it. The hoop shows it for exactly as long as the net animation
## runs, as the original does (visible while a basket is in progress): full size, no zoom, no
## fade: up about half a second.
##
## The original's colours: orange "2", aqua "3", red "5", each with a dark shadow down and to the
## right. The original draws it upright in Helvetica-Bold 26 in a 20x27 box with a (2, 2) shadow
## and no outline, as the author's iPhone screenshots (2026-10-24) show. Drawn in TeX Gyre Heros
## Bold, the Helvetica clone the game ships.

## Fill colours, the original's.
@export var two_color := Color8(255, 180, 87)
@export var three_color := Color8(0, 216, 165)
@export var bonus_color := Color8(255, 0, 0)
## Shadow colours, the original's, full alpha.
@export var two_shadow := Color8(88, 47, 26)
@export var three_shadow := Color8(0, 59, 25)
@export var bonus_shadow := Color8(90, 0, 0)
## The original's text box.
@export var box_size := Vector2(20, 27)
## How tall the digits' ink is: 18 px at Helvetica-Bold 26 in the iPhone screenshots. The original
## centres the ink in its box; a Label centres the whole line (ascent + descent), which would put
## the digit about 8 px lower, so place() works from this instead.
@export var glyph_height := 18.0


## Puts the digit where the original draws it for a box whose top-left corner is `box_top_left`
## (in the parent's space): centred across the box, its ink centred top to bottom.
func place(box_top_left: Vector2) -> void:
	size = box_size
	# The text starts at the label's top (vertical_alignment top), and the ink starts
	# ascent - glyph_height below that.
	var ascent := label_settings.font.get_ascent(label_settings.font_size)
	var ink_top := (box_size.y - glyph_height) / 2.0
	position = box_top_left + Vector2(0, ink_top - (ascent - glyph_height))


## The hoop decides when it shows. A basket during another one just changes the digit, as the
## original has only one pop-up.
func set_basket(points: int, basket: ShotRules.Basket) -> void:
	text = str(points)
	# Its own copy, or the colour would change on the shared resource.
	label_settings = label_settings.duplicate()
	label_settings.font_color = _color_for(basket)
	label_settings.shadow_color = _shadow_for(basket)


## The digit's fill colour for this kind of basket.
func _color_for(basket: ShotRules.Basket) -> Color:
	match basket:
		ShotRules.Basket.BONUS:
			return bonus_color
		ShotRules.Basket.THREE:
			return three_color
	return two_color


## The digit's shadow colour for this kind of basket.
func _shadow_for(basket: ShotRules.Basket) -> Color:
	match basket:
		ShotRules.Basket.BONUS:
			return bonus_shadow
		ShotRules.Basket.THREE:
			return three_shadow
	return two_shadow
