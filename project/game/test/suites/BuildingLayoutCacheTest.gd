extends TestSuite

const SQUARE_A := [Vector2(0, 0), Vector2(400, 0), Vector2(400, 400), Vector2(0, 400)]
const SQUARE_B := [Vector2(6000, 0), Vector2(6600, 0), Vector2(6600, 500), Vector2(6000, 500)]
const RUBBLE := [Vector2(0, 3000), Vector2(300, 3000), Vector2(300, 3300), Vector2(0, 3300)]

var _fields: Array[Node] = []


func run_tests() -> void:
	await case("a field over the same footprints reuses the layout", _test_same_layout)
	await case("each field stands its own walls", _test_own_walls)
	await case("different footprints lay out their own", _test_different_footprints)


func before_each() -> void:
	for field in _fields:
		if is_instance_valid(field):
			field.queue_free()
	_fields.clear()
	await wait_frames(2)


func _footprints(buildings: Array) -> BuildingFootprints:
	var footprints := BuildingFootprints.new()
	var starts := PackedInt32Array([0])
	var states := PackedByteArray()
	for b in buildings:
		footprints.points.append_array(PackedVector2Array(b))
		starts.append(footprints.points.size())
		states.append(BuildingFootprints.COLLAPSED if b == RUBBLE else BuildingFootprints.INTACT)
	footprints.starts = starts
	footprints.state = states
	return footprints


func _field(footprints: BuildingFootprints) -> BuildingField:
	var field := BuildingField.new()
	field.footprints = footprints
	add_child(field)
	_fields.append(field)
	return field


func _wall_between(a: Vector2, b: Vector2) -> bool:
	var query := PhysicsRayQueryParameters2D.create(a, b, MapSenses.WALL_MASK)
	return not get_viewport().world_2d.direct_space_state.intersect_ray(query).is_empty()


func _test_same_layout() -> void:
	var footprints := _footprints([SQUARE_A, SQUARE_B, RUBBLE])
	var first := _field(footprints)
	var hits := BuildingField.layout_hits
	var second := _field(footprints)
	check_eq(BuildingField.layout_hits, hits + 1, "the second field came from the cache")
	check_eq(second.building_count(), first.building_count(), "with every building")
	for p in [Vector2(200, 200), Vector2(6300, 250), Vector2(150, 3150), Vector2(3000, 3000)]:
		check_eq(second.building_at(p), first.building_at(p), "the same building at %s" % p)
	check_eq(second.buildings_near(Vector2(500, 200), 300.0), first.buildings_near(Vector2(500, 200), 300.0), "the same buildings near a point")
	check_eq(second.state_of(2), BuildingFootprints.COLLAPSED, "a collapsed one still collapsed")


func _test_own_walls() -> void:
	var footprints := _footprints([SQUARE_A, SQUARE_B])
	var first := _field(footprints)
	var second := _field(footprints)
	await get_tree().physics_frame
	check(_wall_between(Vector2(-200, 200), Vector2(200, 200)), "(a wall stands)")
	first.queue_free()
	await wait_frames(2)
	await get_tree().physics_frame
	check(is_instance_valid(second) and _wall_between(Vector2(-200, 200), Vector2(200, 200)), "freeing one field leaves the other's walls")
	check(_wall_between(Vector2(5800, 250), Vector2(6300, 250)), "every wall")
	second.queue_free()
	await wait_frames(2)
	await get_tree().physics_frame
	check(not _wall_between(Vector2(-200, 200), Vector2(200, 200)), "and freeing that one takes them down")


func _test_different_footprints() -> void:
	_field(_footprints([SQUARE_A, SQUARE_B]))
	var hits := BuildingField.layout_hits
	var other := _field(_footprints([SQUARE_B]))
	check_eq(BuildingField.layout_hits, hits, "not from the cache")
	check_eq(other.building_count(), 1, "its own buildings")
	check_eq(other.building_at(Vector2(200, 200)), -1, "none where the other field has one")
