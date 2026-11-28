@tool
extends Control
## The black strip behind "Enter Name" and the name box (an iPhone black navigation bar), drawn
## row by row as the iPhone screenshots show it (2026-10-23): a black top line, a grey highlight,
## a grey-to-near-black gradient behind the title, then solid black under it. 49 px tall, from
## y 85 to 133; the name box overlaps its bottom edge.

@export var top_line := Color.BLACK
@export var highlight := Color("434343")
@export var gradient_top := Color("2e2e2e")
@export var gradient_bottom := Color("151515")
## Rows of the gradient (after the line and the highlight); the rest of the strip is lower_color.
@export var gradient_rows := 23
@export var lower_color := Color.BLACK


## Draws the strip: the top line, the highlight, the gradient rows, then lower_color to the
## bottom.
func _draw() -> void:
	draw_rect(Rect2(0, 0, size.x, 1), top_line)
	draw_rect(Rect2(0, 1, size.x, 1), highlight)
	for i in gradient_rows:
		var t := float(i) / maxf(gradient_rows - 1, 1)
		draw_rect(Rect2(0, 2 + i, size.x, 1), gradient_top.lerp(gradient_bottom, t))
	var below := 2.0 + gradient_rows
	draw_rect(Rect2(0, below, size.x, size.y - below), lower_color)
