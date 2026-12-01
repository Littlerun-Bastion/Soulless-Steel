class_name HudGauge
extends Control

## A 12px HUD gauge drawn on whole pixels: S1 frame, solid fill, and an
## optional threshold marker (a 2px tick that overhangs the frame by 4px).
##   normal    frame G5, fill G5
##   critical  frame G6, fill G6 (the row's text goes bright too)
##   empty     frame G3 (nothing to show, e.g. no battery)
## Colours come from MechTokens in MechTheme.
##
## With `vertical` on (set before it enters the tree, as its marker is) the
## gauge stands upright, `thickness` px wide, and fills from the bottom. Its
## marker is a tick across it that overhangs by 3px on its right side only,
## so another upright gauge can stand against its left.

const HEIGHT := 12
const MARKER_OVERHANG := 4

var vertical := false
## How wide (px) an upright gauge is.
var thickness := HEIGHT
const UPRIGHT_OVERHANG := 3
var ratio := 0.0:
	set(value):
		value = clampf(value, 0.0, 1.0)
		if not is_equal_approx(value, ratio):
			ratio = value
			queue_redraw()
## -1 = no marker.
var marker := -1.0:
	set(value):
		marker = value
		queue_redraw()
var critical := false:
	set(value):
		if value != critical:
			critical = value
			queue_redraw()
var empty := false:
	set(value):
		if value != empty:
			empty = value
			queue_redraw()


func _ready() -> void:
	if vertical:
		custom_minimum_size.x = thickness + (UPRIGHT_OVERHANG if marker >= 0.0 else 0)
	else:
		custom_minimum_size.y = HEIGHT + MARKER_OVERHANG * 2
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if vertical:
		_draw_upright()
		return
	var w := floorf(size.x)
	var top := float(MARKER_OVERHANG)
	var h := float(HEIGHT)
	if w < 4.0:
		return
	var line := _token(&"g3") if empty else (_token(&"g6") if critical else _token(&"g5"))
	draw_rect(Rect2(0, top, w, 1), line)
	draw_rect(Rect2(0, top + h - 1, w, 1), line)
	draw_rect(Rect2(0, top, 1, h), line)
	draw_rect(Rect2(w - 1, top, 1, h), line)
	if not empty:
		draw_rect(Rect2(1, top + 1, floorf((w - 2) * ratio), h - 2), line)
	if marker >= 0.0:
		var x := 1.0 + floorf((w - 2) * clampf(marker, 0.0, 1.0)) - 1.0
		# A dark core with a bright edge, so it shows over the fill too.
		draw_rect(Rect2(x - 1, 0, 4, h + MARKER_OVERHANG * 2), _token(&"g0"))
		draw_rect(Rect2(x, 0, 2, h + MARKER_OVERHANG * 2), _token(&"g6"))


func _draw_upright() -> void:
	var w := float(thickness)
	var h := floorf(size.y)
	var left := 0.0
	if h < 4.0:
		return
	var line := _token(&"g3") if empty else (_token(&"g6") if critical else _token(&"g5"))
	draw_rect(Rect2(left, 0, w, 1), line)
	draw_rect(Rect2(left, h - 1, w, 1), line)
	draw_rect(Rect2(left, 0, 1, h), line)
	draw_rect(Rect2(left + w - 1, 0, 1, h), line)
	if not empty:
		var fill := floorf((h - 2) * ratio)
		draw_rect(Rect2(left + 1, h - 1 - fill, w - 2, fill), line)
	if marker >= 0.0:
		var y := h - 1.0 - floorf((h - 2) * clampf(marker, 0.0, 1.0))
		draw_rect(Rect2(left, y - 2, w + UPRIGHT_OVERHANG, 4), _token(&"g0"))
		draw_rect(Rect2(left, y - 1, w + UPRIGHT_OVERHANG, 2), _token(&"g6"))


func _token(token: StringName) -> Color:
	return get_theme_color(token, &"MechTokens")
