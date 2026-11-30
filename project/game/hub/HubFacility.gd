class_name HubFacility
extends Node2D

## A place in the hub where one of the pilot's home functions is used (the
## Hangar, the Warehouse, the Workshop...): a spot at a building's door.
## The HUD puts a grey bracket box round the spot and, from far away, an
## arrow at the edge of the screen pointing to it (HudMarkers). Within reach
## the pilot's Interact uses it: the Hub opens what `function` names
## (Hub.use_facility), which is what the same tile on the Mech OS sidebar
## opens.
##
## The node's position is the middle of the spot.

signal used(facility)

const MARKER_GROUP := "hud_marker"

## What it opens: one of Hub.FUNCTIONS.
@export var function := ""
## The name on the HUD and in the interact prompt.
@export var display_name := "FACILITY"
@export var interact_verb := "USE"
## The spot (px), centred on the node.
@export var size := Vector2(320, 320)
## How far (px) past the spot it can be used from.
@export var reach := 160.0

## On while what it opens has the pilot's whole attention (the Hangar's
## refit): its bracket and its interact prompt are off the HUD.
var is_open := false

var _area: Area2D


func _ready() -> void:
	add_to_group(MARKER_GROUP)
	add_to_group("interactable")
	add_to_group("hub_facility")
	_area = Area2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size + Vector2(reach, reach) * 2.0
	shape.shape = rect
	_area.add_child(shape)
	add_child(_area)
	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)


func interact(_by) -> void:
	used.emit(self)


func marker_corners() -> PackedVector2Array:
	var half := size * 0.5
	var xform := global_transform
	return PackedVector2Array([xform * Vector2(-half.x, -half.y), xform * Vector2(half.x, -half.y),
			xform * half, xform * Vector2(-half.x, half.y)])


func marker_label() -> String:
	return display_name.to_upper()


func marker_shown() -> bool:
	return not is_open


func marker_color() -> StringName:
	return &"g4"


func marker_arrow() -> bool:
	return true


func _on_body_entered(body) -> void:
	if body.has_method("is_player") and body.is_player() and body.has_method("add_interactable"):
		body.add_interactable(self)


func _on_body_exited(body) -> void:
	if body.has_method("remove_interactable"):
		body.remove_interactable(self)
