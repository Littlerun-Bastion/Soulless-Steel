extends TestSuite

# HeatTest: what heat a mecha takes in from moving. Sprinting costs the
# thruster's sprinting_heat a second while the mecha is driven, once, and
# nothing once it stops being driven, even with its sprint and moving flags
# left set (an NPC standing still between moves). Each case drives one mecha
# and feeds an identical one the heat it should be charged straight through
# increase_heat; the two must end up equally hot.

const MECHA := preload("res://game/mecha/Mecha.tscn")


class FakeArena extends Node2D:
	var mechas: Array = []
	var player = null
	func get_mechas() -> Array:
		return mechas
	func get_lock_areas() -> Array:
		return []
	func get_entities() -> Array:
		return []
	func get_spawn_zones() -> Array:
		return []
	func get_random_position() -> Vector2:
		return Vector2.ZERO


var _arena: FakeArena = null


func run_tests() -> void:
	await case("a sprint is charged once, and not once the mecha stops", _test_sprint_heat)


func before_each() -> void:
	if is_instance_valid(_arena):
		_arena.queue_free()
		await wait_frames(2)
	_arena = FakeArena.new()
	add_child(_arena)


func _mecha(pos: Vector2) -> Mecha:
	var mecha: Mecha = MECHA.instantiate()
	mecha.mech_inventory = Inventory.new()
	mecha.position = pos
	_arena.add_child(mecha)
	mecha.set_parts_from_design(PlayerProgress.DEFAULT_MECHA)
	mecha.set_illuminator(false)
	_arena.mechas.append(mecha)
	return mecha


# All the heat a mecha holds (kJ above ambient): still waiting to enter, and
# in the coolant and the external layer.
func _held(mecha: Mecha) -> float:
	return mecha.pending_heat_kj + mecha.internal_temp * mecha.internal_capacity \
			+ mecha.external_temp * mecha.external_capacity


func _test_sprint_heat() -> void:
	var driven := _mecha(Vector2.ZERO)
	var fed := _mecha(Vector2(3000, 0))
	var rate: float = driven.build.thruster.sprinting_heat
	check(rate > 0.0, "(the thruster heats while sprinting: %.0f kJ/s)" % rate)
	# Throttle 0: no walking heat, so the sprint is all there is.
	driven.throttle = 0.0
	driven.is_sprinting = true
	var drive := func():
		var dt := get_physics_process_delta_time()
		driven.apply_movement(dt, Vector2.UP)
		fed.increase_heat(rate * dt)
	get_tree().physics_frame.connect(drive)
	await wait_seconds(1.0)
	get_tree().physics_frame.disconnect(drive)
	var sprinted := _held(driven)
	check(sprinted > rate * 0.5, "a second's sprint heats the mecha (%.0f kJ)" % sprinted)
	check(absf(sprinted - _held(fed)) <= _held(fed) * 0.02,
			"by the thruster's rate, once (%.0f kJ; %.0f fed straight in)" % [sprinted, _held(fed)])
	# No longer driven, its flags still set as the last drive left them.
	check(driven.is_sprinting and driven.moving, "(still flagged as sprinting and moving)")
	await wait_seconds(2.0)
	check(absf(_held(driven) - _held(fed)) <= _held(fed) * 0.02,
			"stopped, it takes no more and cools as the other does (%.0f kJ; the other %.0f)" % [_held(driven), _held(fed)])
	check(_held(driven) < sprinted, "it cools (%.0f kJ, from %.0f)" % [_held(driven), sprinted])
