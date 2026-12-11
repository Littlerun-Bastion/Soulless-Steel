extends Node2D
class_name StubArena

# A stand-in for the arena (the Expedition, the combat scene) for suites that
# need one without loading a map: the mechas and Entities a suite puts in it,
# the player, and nothing else. A suite whose arena needs more extends it
# (class FakeArena extends StubArena) with only what it adds.
#
# The game asks the arena what it has (has_method, "player" in arena), so this
# keeps to what an empty arena answers anyway: no player, no Entities, no lock
# areas, no LocalPilots unless a suite sets local_pilots. It has no safe
# position, since with one a stuck NPC off screen is moved there
# (Enemy's hard relocate): StubArenaSafe adds it.

var mechas: Array = []
var entities: Array = []
var player = null
var local_pilots = null
# How far from the origin get_random_position() reaches (on each axis);
# 0 always gives the origin.
var random_extent := 0.0


func get_mechas() -> Array:
	return mechas


func get_entities() -> Array:
	return entities


func get_lock_areas() -> Array:
	return []


func get_random_position() -> Vector2:
	if random_extent <= 0.0:
		return Vector2.ZERO
	return Vector2(randf_range(-random_extent, random_extent), randf_range(-random_extent, random_extent))
