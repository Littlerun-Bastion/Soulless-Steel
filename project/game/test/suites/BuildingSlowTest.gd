extends TestSuite

# BuildingSlowTest: what entering a building does to a mecha's speed
# (Mecha.building_slow). Two of the same mecha are driven side by side,
# one told it is at a building and one in the open, for each way of moving
# (light and heavy-footed legs, an NPC's tank, the player's tank, free),
# walking and sprinting: the one at the building does
# ENTERING_BUILDING_SPEED_MOD of the other's speed, whatever its chassis, and
# is back to full speed once it is out.

const MECHA := preload("res://game/mecha/Mecha.tscn")
const LEGS := "MSV-L3J-L"
const HEAVY_LEGS := "GTk-1Cr_Chassis"
const CRAWLER := "Crawler_C-type_Chassis"
## How long a mecha gets to reach its pace (s), and is then measured for.
const SETTLE := 1.5
const MEASURE := 2.0
const TOLERANCE := 0.03

var _arena: StubArena = null


func run_tests() -> void:
	await case("walking at a building, every mecha is slowed alike", _test_walk)
	await case("sprinting too", _test_sprint)
	await case("it slows down over a moment, not at once", _test_ease)
	await case("out of the building, it is back to full speed", _test_leaving)


func before_each() -> void:
	if is_instance_valid(_arena):
		_arena.queue_free()
		await wait_frames(2)
	_arena = StubArena.new()
	add_child(_arena)


func _mecha(pos: Vector2, chassis: String, as_player := false, movement := "") -> Mecha:
	var mecha: Mecha = MECHA.instantiate()
	mecha.mech_inventory = Inventory.new()
	mecha.position = pos
	_arena.add_child(mecha)
	var design: Dictionary = PlayerProgress.DEFAULT_MECHA.duplicate()
	design["chassis"] = chassis
	mecha.set_parts_from_design(design)
	mecha.set_illuminator(false)
	mecha.global_rotation = 0.0
	mecha.throttle = 1.0
	if movement != "":
		mecha.movement_type = movement
	if as_player:
		mecha.mecha_name = "Player"
	return mecha


# Pairs of [name, one in the open, one at a building], far apart.
func _pairs() -> Array:
	var pairs := []
	for kind in [["legs", LEGS], ["heavy legs", HEAVY_LEGS], ["an NPC's tank", CRAWLER],
			["the player's tank", CRAWLER, true], ["free movement", LEGS, false, "free"]]:
		var pair := [kind[0]]
		for at_building in [false, true]:
			var mecha: Mecha = _mecha.callv([Vector2(pairs.size() * 3000 + int(at_building) * 1500, 0)] + kind.slice(1))
			mecha.entering_building(at_building)
			pair.append(mecha)
		pairs.append(pair)
	return pairs


# Drives every mecha straight ahead for `seconds`, cool all the way, and
# returns how far each one got (px).
func _drive(mechas: Array, seconds: float, sprint := false) -> Array:
	var from := mechas.map(func(m): return m.global_position)
	for _i in int(seconds * 60.0):
		await get_tree().physics_frame
		for mecha in mechas:
			mecha.is_sprinting = sprint
			mecha.internal_temp = 0.0
			mecha.pending_heat_kj = 0.0
			var ahead := Vector2.UP
			if mecha.movement_type == "tank" and not mecha.is_player():
				ahead = mecha.tank_move_target.rotated(deg_to_rad(270.0))
			mecha.apply_movement(1.0 / 60.0, ahead)
	return range(mechas.size()).map(func(i): return mechas[i].global_position.distance_to(from[i]))


func _check_pairs(sprint: bool) -> void:
	var pairs := _pairs()
	var mechas := []
	for pair in pairs:
		mechas.append_array([pair[1], pair[2]])
	await _drive(mechas, SETTLE, sprint)
	var went := await _drive(mechas, MEASURE, sprint)
	for i in pairs.size():
		var open: float = went[i * 2] / MEASURE
		var slowed: float = went[i * 2 + 1] / MEASURE
		check(open > 50.0, "(%s gets along in the open: %.0f px/s)" % [pairs[i][0], open])
		check(absf(slowed / maxf(open, 1.0) - Mecha.ENTERING_BUILDING_SPEED_MOD) <= TOLERANCE,
				"%s: %.0f%% of its speed at a building (%.0f of %.0f px/s)" % [pairs[i][0], 100.0 * slowed / maxf(open, 1.0), slowed, open])


func _test_walk() -> void:
	check_eq(Mecha.ENTERING_BUILDING_SPEED_MOD, 0.5, "a building halves a mecha's speed")
	await _check_pairs(false)


func _test_sprint() -> void:
	await _check_pairs(true)


func _test_ease() -> void:
	var mecha := _mecha(Vector2.ZERO, LEGS)
	await _drive([mecha], 0.2)
	check_eq(mecha.building_slow, 1.0, "(in the open, nothing slows it)")
	mecha.entering_building(true)
	await _drive([mecha], 5.0 / 60.0)
	check(is_equal_approx(mecha.building_slow, pow(0.96, 5.0)), "4%% a tick: down to %.2f after five" % mecha.building_slow)
	await _drive([mecha], 0.5)
	check_eq(mecha.building_slow, 0.5, "and no further than half")


func _test_leaving() -> void:
	var stayed_out := _mecha(Vector2.ZERO, LEGS)
	var left := _mecha(Vector2(1500, 0), LEGS)
	left.entering_building(true)
	await _drive([stayed_out, left], SETTLE)
	left.entering_building(false)
	await _drive([stayed_out, left], SETTLE)
	var went := await _drive([stayed_out, left], MEASURE)
	check(absf(went[1] / maxf(went[0], 1.0) - 1.0) <= TOLERANCE, "%.0f px, and %.0f for one that was never in" % [went[1], went[0]])
