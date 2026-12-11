extends StubArena
class_name StubArenaSafe

# A StubArena with a safe position: where a stuck NPC off screen is moved
# (Enemy's hard relocate), as on a real map.

var safe_position := Vector2(-5000, -5000)


func get_safe_position() -> Vector2:
	return safe_position
