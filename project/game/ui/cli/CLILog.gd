class_name CLILog
extends Control

## A few lines of the MechOS command line on the HUD, in small type: commands
## that type out, what they are doing, and results whose dots run to a value. Same grammar as the
## full screen (MechCLI).

const THEME := preload("res://game/ui/mech_os/MechTheme.tres")
const FONT_SIZE := 16
const ROW := 18.0
const VALUE_X := 200.0
const DOT := 2.0
const DOT_STEP := 6.0
const CHARS_PER_SECOND := 45.0
const DOTS_TIME := 0.25
const CLICK_EVERY := 4
const WORK_TIME := 0.14
const WORK_X := 10.0
const WORK_LIGHT := 0.7

const PANEL_WIDTH := 264.0
const PANEL_PAD := 12.0

## Rows on show; older ones go.
var max_rows := 16
## On a HUD panel, so it reads over the world.
var on_panel := false

var _rows: Array[Dictionary] = []
var _font: Font


func _ready() -> void:
	theme = THEME
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = THEME.get_font(&"font", &"LabelMeta")


func add_title(text: String) -> void:
	_add({"kind": "title", "text": text, "takes": 0.0})


func add_command(text: String, prompt := ">") -> void:
	_add({"kind": "cmd", "text": text, "prompt": prompt, "takes": text.length() / CHARS_PER_SECOND})


## What the command is doing, a dim line each (MechCLI's work lines).
func add_work(lines: Array) -> void:
	for line: String in lines:
		_add({"kind": "work", "text": line, "takes": WORK_TIME * (MechCLI.COUNT_LINES if "#/" in line else 1.0)})


func add_result(label: String, value: String) -> void:
	_add({"kind": "row", "text": label, "value": value, "takes": DOTS_TIME})


func clear() -> void:
	_rows.clear()
	queue_redraw()


## Whether a line is still coming out.
func is_typing() -> bool:
	return _rows.any(func(row): return row.age < row.takes)


func get_text() -> String:
	var lines: Array[String] = []
	for row in _rows:
		match row.kind:
			"cmd": lines.append("%s %s" % [row.prompt, row.text])
			"row": lines.append("%s: %s" % [row.text, row.value])
			"work": lines.append(MechCLI.count_up(row.text, row.age / row.takes))
			_: lines.append(row.text)
	return "\n".join(lines)


func _add(row: Dictionary) -> void:
	row.age = 0.0
	_rows.append(row)
	if _rows.size() > max_rows:
		_rows.pop_front()
	queue_redraw()


# Lines come out one at a time, in order.
func _process(dt: float) -> void:
	for row in _rows:
		if row.age >= row.takes:
			continue
		var before: float = row.age
		row.age += dt
		if row.kind == "cmd" and floori(row.age * CHARS_PER_SECOND / CLICK_EVERY) > floori(before * CHARS_PER_SECOND / CLICK_EVERY):
			AudioManager.play_sfx("keystroke_light")
		elif row.kind == "row" and row.age >= row.takes:
			AudioManager.play_sfx("rapid_beep")
		queue_redraw()
		return


func _draw() -> void:
	if on_panel and not _rows.is_empty():
		var shown := _rows.filter(func(row): return row.age > 0.0 or row.takes == 0.0).size()
		var panel := Rect2(-PANEL_PAD, -PANEL_PAD, PANEL_WIDTH, shown * ROW + PANEL_PAD * 2.0)
		draw_style_box(get_theme_stylebox("panel", "HudPanel"), panel)
	var y := ROW - 4.0
	var dots := PackedVector2Array()
	for row in _rows:
		var started: bool = row.age > 0.0 or row.takes == 0.0
		if not started:
			break
		match row.kind:
			"title":
				_text(row.text, Vector2(0, y), "g4")
			"cmd":
				_text("%s %s" % [row.prompt, row.text.left(floori(row.age * CHARS_PER_SECOND))], Vector2(0, y), "g6")
			"work":
				_text(MechCLI.count_up(row.text, row.age / row.takes), Vector2(WORK_X, y), "g4", WORK_LIGHT)
			"row":
				_text(row.text, Vector2(0, y), "g4")
				var from := ceilf((_width(row.text) + 6.0) / DOT_STEP) * DOT_STEP
				var room := floori((VALUE_X - 8.0 - from) / DOT_STEP)
				for i in floori(room * minf(row.age / row.takes, 1.0)):
					dots.append_array([Vector2(from + i * DOT_STEP, y - 1), Vector2(from + i * DOT_STEP + DOT, y - 1)])
				if row.age >= row.takes:
					_text(row.value, Vector2(VALUE_X, y), "g6")
		y += ROW
	if not dots.is_empty():
		draw_multiline(dots, get_theme_color("g3", "MechTokens"), DOT)


func _text(text: String, at: Vector2, token: String, light := 1.0) -> void:
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(get_theme_color(token, "MechTokens"), light))


func _width(text: String) -> float:
	return _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
