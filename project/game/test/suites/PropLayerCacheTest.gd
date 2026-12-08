extends TestSuite

const HATCHBACK := preload("res://assets/images/map/props/vehicle_hatchback.png")
const TREE_A := preload("res://assets/images/map/props/vehicle_fire_engine.png")
const CAR_SIZE := Vector2(80, 40)
const CARS := [Vector2(100, 100), Vector2(400, 120), Vector2(2600, 900), Vector2(5200, 3100)]

var _hosts: Array[Node] = []


func run_tests() -> void:
	await case("a layer over the same spawns is built from the cache, the same as the first", _test_same_build)
	await case("what a run changes in a layer never reaches the next one", _test_changes_stay)
	await case("a layer over different spawns builds its own", _test_different_spawns)
	await case("a layer with other settings builds its own", _test_different_settings)


func before_each() -> void:
	for host in _hosts:
		host.queue_free()
	_hosts.clear()


func _layer(cars: Array, tone_jitter := 0.0) -> PropSpriteLayer:
	var host := Node2D.new()
	add_child(host)
	_hosts.append(host)
	var spawn_set := PropSpawnSet.new()
	spawn_set.kinds = PackedStringArray(["vehicle"])
	for i in cars.size():
		spawn_set.kind.append(0)
		spawn_set.position.append(cars[i])
		spawn_set.rotation.append(0.3 * i)
		spawn_set.size.append(CAR_SIZE)
		spawn_set.variant.append(-1)
	var spawner := PropSpawner.new()
	spawner.name = "PropSpawner"
	spawner.spawn_set = spawn_set
	host.add_child(spawner)
	var layer := PropSpriteLayer.new()
	layer.name = "Vehicles"
	layer.kinds = PackedStringArray(["vehicle"])
	layer.textures = {"vehicle": [HATCHBACK, TREE_A]}
	layer.spans = {"vehicle": PackedFloat32Array([1.0, 1.0])}
	layer.tone_jitter = tone_jitter
	layer.spawner_path = NodePath("../PropSpawner")
	host.add_child(layer)
	return layer


func _buffers(layer: PropSpriteLayer) -> Array:
	var out := []
	for node in layer.get_children(true):
		if node is MultiMeshInstance2D:
			out.append([node.texture, node.multimesh.instance_count, node.multimesh.buffer])
	return out


func _test_same_build() -> void:
	var first := _layer(CARS)
	var hits := PropSpriteLayer.cache_hits
	var second := _layer(CARS)
	check_eq(PropSpriteLayer.cache_hits, hits + 1, "the second layer came from the cache")
	check_eq(_buffers(second), _buffers(first), "with the same sprites drawn")
	check_eq(second.sprite_count(), first.sprite_count(), "and the same records")
	for i in CARS.size():
		check_eq(second.sprite_position(i), first.sprite_position(i), "spawn %d where the first layer has it" % i)
		check_eq(second.sprite_info(i), first.sprite_info(i), "spawn %d drawn the same" % i)


func _test_changes_stay() -> void:
	var first := _layer(CARS)
	var untouched := _buffers(first)
	first.hide_sprite(0)
	first.place_sprite(1, Vector2(3000, 3000), 1.0, 0.5)
	var second := _layer(CARS)
	check(not second.is_sprite_hidden(0), "a sprite hidden in the last run is shown")
	check_eq(second.sprite_position(1), CARS[1], "a sprite moved in the last run is back where it spawned")
	check_eq(second.sprite_tone(1), second.sprite_base_tone(1), "with its own tone")
	check_eq(_buffers(second), untouched, "every sprite drawn as it was first built")
	check(first.is_sprite_hidden(0) and first.sprite_position(1) == Vector2(3000, 3000), "(the first layer keeps its changes)")
	second.place_sprite(2, Vector2(100, 3000), 0.0)
	var third := _layer(CARS)
	check_eq(third.sprite_position(2), CARS[2], "nor do the next run's")


func _test_different_spawns() -> void:
	var first := _layer(CARS)
	var hits := PropSpriteLayer.cache_hits
	var moved := CARS.duplicate()
	moved[2] = Vector2(2700, 950)
	var second := _layer(moved)
	check_eq(PropSpriteLayer.cache_hits, hits, "not from the cache")
	check_eq(second.sprite_position(2), Vector2(2700, 950), "its own spawns drawn")
	check_eq(first.sprite_position(2), CARS[2], "(the first unchanged)")


func _test_different_settings() -> void:
	_layer(CARS)
	var hits := PropSpriteLayer.cache_hits
	var second := _layer(CARS, 0.3)
	check_eq(PropSpriteLayer.cache_hits, hits, "not from the cache")
	var toned := false
	for i in CARS.size():
		toned = toned or not is_equal_approx(second.sprite_tone(i), 1.0)
	check(toned, "its own settings used")
