extends Node2D

@onready var collision = $StaticBody2D/CollisionPolygon2D


func get_collision():
	return collision.get_polygon()
