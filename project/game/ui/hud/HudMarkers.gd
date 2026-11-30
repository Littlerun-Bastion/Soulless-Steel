class_name HudMarkers
extends Control

## Places of the map on the HUD: every node in the "hud_marker" group that
## is shown (marker_shown) gets an S1 corner bracket round its area
## (marker_corners, global) while that is on screen, in its colour
## (marker_color, a MechTokens colour: G6 white for exits, G4 grey for hub
## facilities, the grey of salvage), with its name (marker_label) under it.
## One whose area is off screen, and that asks for it (marker_arrow), gets
## an arrow at the edge of the screen in its direction, with its name and
## its distance from the player, as ExitMarker gives the nearest exit; the arrows' labels step
## inwards where they would overlap. Nothing here follows the sight rules:
## these are places the pilot knows.
##
## The labels are a fixed pool.

const THEME := preload("res://game/ui/mech_os/MechTheme.tres")
const GROUP := "hud_marker"
const PAD := 8.0
const LABEL_GAP := 4.0
const MAX_LABELS := 24
const ARROW_SIZE := 20.0
const ARROW_LABEL_GAP := 46.0
const LABEL_STEP := 22.0

var player = null

# What is drawn this frame: {"node", "rect" (screen px, when on screen),
# "arrow" (true for an edge arrow), "at", "dir", "text", "color"}.
var _marks: Array[Dictionary] = []
var _labels: Array[Label] = []
var _drawn := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in MAX_LABELS:
		var label := MechUI.label(&"LabelMeta")
		label.visible = false
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)
		_labels.append(label)


func setup(player_ref) -> void:
	player = player_ref


func player_died() -> void:
	player = null
	_marks.clear()
	_show_labels()
	queue_redraw()


## The marks on show (see _marks).
func get_marks() -> Array[Dictionary]:
	return _marks


## The mark of one node, or {} when it has none now.
func mark_of(node: Node) -> Dictionary:
	for mark in _marks:
		if mark.node == node:
			return mark
	return {}


func _process(_delta: float) -> void:
	_marks.clear()
	if is_instance_valid(player) and player.get("is_dead") != true:
		_collect()
	_show_labels()
	if not _marks.is_empty() or _drawn > 0:
		queue_redraw()


func _collect() -> void:
	var to_screen: Transform2D = player.get_viewport().get_canvas_transform()
	var screen := Rect2(Vector2.ZERO, get_viewport_rect().size)
	for node in get_tree().get_nodes_in_group(GROUP):
		if not is_instance_valid(node) or not node.has_method("marker_corners"):
			continue
		if node.has_method("marker_shown") and not node.marker_shown():
			continue
		var corners: PackedVector2Array = node.marker_corners()
		if corners.is_empty():
			continue
		var rect := Rect2(to_screen * corners[0], Vector2.ZERO)
		var centre := Vector2.ZERO
		for k in corners.size():
			rect = rect.expand(to_screen * corners[k])
			centre += corners[k]
		centre /= corners.size()
		rect = rect.grow(PAD)
		var color: StringName = node.marker_color() if node.has_method("marker_color") else &"g4"
		var text: String = node.marker_label() if node.has_method("marker_label") else ""
		if rect.intersects(screen) and rect.size.x <= screen.size.x and rect.size.y <= screen.size.y:
			_marks.append({"node": node, "rect": rect, "arrow": false, "text": text, "color": color})
		elif node.has_method("marker_arrow") and node.marker_arrow():
			# From the middle of the screen, which the camera's pan moves off
			# the player; the distance is the player's.
			var to_place: Vector2 = to_screen * centre - screen.size * 0.5
			if to_place.is_zero_approx():
				continue
			var dir := to_place.normalized()
			_marks.append({"node": node, "arrow": true, "at": ExitMarker.edge_point(screen.size, dir), "dir": dir,
					"text": "%s %d" % [text, roundi(player.global_position.distance_to(centre))], "color": color})


func _show_labels() -> void:
	var used := 0
	var taken: Array[Rect2] = []
	for mark in _marks:
		if mark.text == "" or used >= _labels.size():
			continue
		var label := _labels[used]
		used += 1
		if label.text != mark.text:
			label.text = mark.text
			label.reset_size()
		label.add_theme_color_override(&"font_color", THEME.get_color(mark.color, &"MechTokens"))
		if mark.arrow:
			var at: Vector2 = mark.at - mark.dir * ARROW_LABEL_GAP - label.size / 2.0
			var box := Rect2(at, label.size)
			var tries := 0
			while tries < 8 and taken.any(func(r): return r.intersects(box)):
				at -= mark.dir * LABEL_STEP
				box = Rect2(at, label.size)
				tries += 1
			taken.append(box)
			label.position = at.floor()
		else:
			var rect: Rect2 = mark.rect
			label.position = Vector2(rect.get_center().x - label.size.x * 0.5, rect.end.y + LABEL_GAP).floor()
		label.visible = true
	for i in range(used, _labels.size()):
		_labels[i].visible = false


func _draw() -> void:
	_drawn = _marks.size()
	if _marks.is_empty():
		return
	var s1 := float(THEME.get_constant(&"s1", &"MechTokens"))
	var by_color := {}
	for mark in _marks:
		var color: Color = THEME.get_color(mark.color, &"MechTokens")
		if mark.arrow:
			var dir: Vector2 = mark.dir
			var at: Vector2 = mark.at
			var side := dir.orthogonal() * ARROW_SIZE * 0.75
			var back := at - dir * ARROW_SIZE * 0.5
			draw_colored_polygon(PackedVector2Array([at + dir * ARROW_SIZE, back + side,
					at - dir * ARROW_SIZE * 0.05, back - side]), color)
		else:
			if not by_color.has(mark.color):
				by_color[mark.color] = PackedVector2Array()
			by_color[mark.color].append_array(Reticle.bracket_rect_lines(mark.rect))
	for token in by_color:
		draw_multiline(by_color[token], THEME.get_color(token, &"MechTokens"), s1)
