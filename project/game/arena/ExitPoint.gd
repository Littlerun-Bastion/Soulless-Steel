class_name ExitPoint
extends Node2D

## A way off the map: an area with nothing to see in the world. The HUD
## shows it as a white bracket box round its area (HudMarkers) and points to
## the nearest one from far away (ExitMarker). A mecha that stays inside
## extracts (CombatScene wires mecha_extracting and extracting_cancelled to
## Mecha.extracting and cancel_extract).
##
## On an expedition map an exit lies across a main road, against the edge of
## the play area (MapBounds): `size` covers the road's width, and the node's
## position is the middle of the area.

signal mecha_extracting
signal extracting_cancelled

const MARKER_GROUP := "hud_marker"

## The area (px), centred on the node.
@export var size := Vector2(400, 400):
	set(value):
		size = value
		_apply_size()
## The name under the bracket box.
@export var label := "EXTRACT"
## Off, the exit takes nobody and the HUD does not show it.
@export var enabled := true:
	set(value):
		if enabled == value:
			return
		enabled = value
		_apply_enabled()

@onready var _area: Area2D = $Area2D
@onready var _shape: CollisionShape2D = $Area2D/CollisionShape2D


func _ready() -> void:
	_apply_size()
	add_to_group(MARKER_GROUP)
	_apply_enabled()


func _apply_size() -> void:
	if _shape == null:
		return
	var rect := RectangleShape2D.new()
	rect.size = size
	_shape.shape = rect
	_shape.position = Vector2.ZERO


func _apply_enabled() -> void:
	if _area == null:
		return
	_area.set_deferred("monitoring", enabled)
	if not enabled:
		for body in mechas_inside():
			extracting_cancelled.emit(body)


## The mechas standing in the area now.
func mechas_inside() -> Array:
	var out := []
	if _area == null or not _area.monitoring:
		return out
	for body in _area.get_overlapping_bodies():
		if body is Mecha:
			out.append(body)
	return out


## The area's corners, global (HudMarkers).
func marker_corners() -> PackedVector2Array:
	var half := size * 0.5
	var xform := global_transform
	return PackedVector2Array([xform * Vector2(-half.x, -half.y), xform * Vector2(half.x, -half.y),
			xform * half, xform * Vector2(-half.x, half.y)])


func marker_label() -> String:
	return label


func marker_shown() -> bool:
	return enabled


## White (G6): the brightest bracket in the world, so an exit never reads as
## salvage or a facility (G4).
func marker_color() -> StringName:
	return &"g6"


## ExitMarker already points to the nearest exit.
func marker_arrow() -> bool:
	return false


func _on_Area2D_body_entered(body):
	if enabled and body is Mecha:
		emit_signal("mecha_extracting", body)


func _on_Area2D_body_exited(body):
	if enabled and body is Mecha:
		emit_signal("extracting_cancelled", body)
