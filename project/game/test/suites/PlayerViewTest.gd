extends TestSuite

# PlayerViewTest: what the player can see (Player.can_see_body,
# _update_view) and the lighting it matches. Only what is in the light cone
# or within 20 m all round is seen; a mecha behind a building wall is faded
# out and comes back once it is clear; from inside a building the player sees
# in it but not out of it; a hand-made building (Building.tscn's
# BuildingArea, no walls) hides its inside from outside and shows it from
# inside; an Entity behind a wall is hidden too; nothing is hidden while
# controls are locked (cutscenes); a map joins the sight light layer; and
# BuildingField gives the buildings near the player shadows and drops them
# when the player moves away. The head's IR sensor (IRSensing): a body as hot
# as its IR sensitivity that can't be seen is an UNKNOWN contact whose HUD
# marker follows it live and fades as a ghost once lost; one as hot as its IR
# identification is seen through the wall, as a lit one is; not from inside
# another building, and not with the head gone. An Entity's body_temp counts
# the same way, and the stats panel lists both stats. The hold: on a map
# whose buildings stand, a mecha the player saw stays shown for the field's
# hold_time after it steps into a building, behind one or out of the light,
# even if it was in view for a single check; one that smoke hides, or any
# while the player stands in smoke, is let go at once; and with flat
# buildings nothing is held.
#
# The player is held still (no physics) and faces a set way, and its view is
# stepped by hand, so what is in the cone is the same every run.

const MECHA := preload("res://game/mecha/Mecha.tscn")
const PLAYER := preload("res://game/mecha/player/Player.tscn")
const STALKER := preload("res://game/entities/Stalker.tscn")
const CLOUD := preload("res://game/weapons/SmokeCloud.tscn")

# A generated building spanning x 0..400, y 0..400; a hand-made one spanning
# x 2000..2400, y 0..400.
const BUILDING := [Vector2(0, 0), Vector2(400, 0), Vector2(400, 400), Vector2(0, 400)]
const HAND_MADE := [Vector2(2000, 0), Vector2(2400, 0), Vector2(2400, 400), Vector2(2000, 400)]


class FakeArena extends Node2D:
	var mechas: Array = []
	func get_mechas() -> Array:
		return mechas
	func get_lock_areas() -> Array:
		return []


var _arena: FakeArena = null
var _field: BuildingField = null
var _player = null


func run_tests() -> void:
	await case("only the light cone and 20 m all round are seen", _test_cone)
	await case("a mecha behind a building is hidden until it comes out", _test_wall)
	await case("from inside a building: in it seen, out of it hidden", _test_inside)
	await case("a hand-made building hides its inside from outside", _test_hand_made)
	await case("an Entity behind a wall is hidden", _test_entity)
	await case("nothing is hidden while controls are locked", _test_locked)
	await case("a map joins the sight light layer", _test_light_layer)
	await case("buildings near the player cast shadows, far ones don't", _test_occluders)
	await case("IR: hot enough to sense is a live UNKNOWN track; hot enough to identify is seen", _test_ir_mecha)
	await case("IR: not into another building, not without a head", _test_ir_limits)
	await case("IR: an Entity's body temperature counts the same", _test_ir_entity)
	await case("a Fisher with its harpoon in the player is always shown", _test_tethered_fisher)
	await case("a mecha a building hides stays shown for the hold", _test_hold)
	await case("smoke ends the hold at once", _test_hold_smoke)
	await case("a glimpse is enough for the hold; flat buildings hold nothing", _test_hold_glimpse)


func before_each() -> void:
	if is_instance_valid(_arena):
		_arena.queue_free()
		await wait_frames(2)
	_arena = FakeArena.new()
	add_child(_arena)
	var footprints := BuildingFootprints.new()
	footprints.points = PackedVector2Array(BUILDING)
	footprints.starts = PackedInt32Array([0, 4])
	_field = BuildingField.new()
	_field.footprints = footprints
	_arena.add_child(_field)
	var hand_made := Node2D.new()
	var area := Area2D.new()
	area.monitorable = false
	area.add_to_group("building_area")
	var poly := CollisionPolygon2D.new()
	poly.polygon = PackedVector2Array(HAND_MADE)
	area.add_child(poly)
	hand_made.add_child(area)
	_arena.add_child(hand_made)
	_player = _mecha(Vector2(-600, 200), PLAYER)
	_player.mecha_name = "Player"
	_player.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame


# Mechas other than the player are dark (illuminator off): a lit one is seen
# from anywhere (IlluminationTest).
func _mecha(pos: Vector2, scene: PackedScene = MECHA) -> Mecha:
	var mecha: Mecha = scene.instantiate()
	mecha.mech_inventory = Inventory.new()
	mecha.position = pos
	_arena.add_child(mecha)
	mecha.set_parts_from_design(PlayerProgress.DEFAULT_MECHA)
	if scene == MECHA:
		mecha.set_illuminator(false)
	_arena.mechas.append(mecha)
	return mecha


# Puts the player at `pos` facing `facing`, then runs its view long enough
# for a full fade.
func _look(pos: Vector2, facing: Vector2) -> void:
	_player.global_position = pos
	_player.global_rotation = Vector2.UP.angle_to(facing)
	await get_tree().physics_frame
	for i in 12:
		_player._update_view(0.1)


func _hidden(body) -> bool:
	return _player.is_hidden_from_view(body) and body.modulate.a < 0.05


# Swaps the field for one whose building stands (it has a height and a roof
# material), which holds a seen body for `hold` s.
func _stand_buildings(hold: float) -> void:
	var footprints := _field.footprints
	_field.free()
	footprints.height = PackedFloat32Array([12.0])
	footprints.style = PackedByteArray([BuildingFootprints.WINDOWS])
	_field = BuildingField.new()
	_field.footprints = footprints
	_field.roof_material = ShaderMaterial.new()
	_field.roof_material.shader = preload("res://assets/shaders/BuildingRoof.gdshader")
	_field.hold_time = hold
	_arena.add_child(_field)
	await get_tree().physics_frame
	await get_tree().physics_frame


# Moves `body` and runs one view check on where it now is.
func _step_to(body: Node2D, pos: Vector2) -> void:
	body.global_position = pos
	await get_tree().physics_frame
	_player._update_view(_player.VIEW_CHECK_TIME)


# How many view checks `body` stays held for, up to `limit`.
func _held_checks(body: Node2D, limit: int) -> int:
	var checks := 0
	while _player.is_held_in_view(body) and checks < limit:
		_player._update_view(_player.VIEW_CHECK_TIME)
		checks += 1
	return checks


func _test_hold() -> void:
	await _stand_buildings(1.0)
	check(_field.has_heights(), "the building stands")
	var at := Vector2(-200, 200)
	var open := Vector2(-100, 500)
	var mecha := _mecha(open)
	await _look(at, Vector2.RIGHT)
	check(_shown(mecha) and not _player.is_held_in_view(mecha), "a mecha in the open close by is seen, not held")
	await _step_to(mecha, Vector2(200, 200))
	check(_player.is_held_in_view(mecha), "it steps into the building: held")
	check(_shown(mecha), "and still shown")
	var checks := _held_checks(mecha, 100)
	check(absf(checks * _player.VIEW_CHECK_TIME - 1.0) <= _player.VIEW_CHECK_TIME + 0.001,
			"the hold lasts hold_time (%.1f s of 1.0)" % (checks * _player.VIEW_CHECK_TIME))
	for i in 4:
		_player._update_view(_player.VIEW_CHECK_TIME)
	check(_hidden(mecha), "then it is hidden")
	await _step_to(mecha, open)
	await _step_to(mecha, Vector2(200, 500))
	check(_player.global_position.distance_to(mecha.global_position) > _player.VIEW_PERIPHERAL, "round the corner it is past the 20 m too")
	check(_player.is_held_in_view(mecha), "seen again, then round the building's corner with the wall between: held")
	await _step_to(mecha, open)
	check(not _player.is_held_in_view(mecha) and not _player.is_hidden_from_view(mecha), "back in the open it is simply seen")
	await _step_to(mecha, Vector2(-200, 900))
	check(_player.is_held_in_view(mecha) and _shown(mecha), "out of the 20 m in the open dark, with no building in the way: held too")
	await _step_to(mecha, open)
	await _step_to(mecha, Vector2(200, 200))
	check(_player.is_held_in_view(mecha), "held in the building again")
	_player.lock_controls()
	_player._update_view(_player.VIEW_CHECK_TIME)
	check(not _player.is_held_in_view(mecha) and not _player.is_hidden_from_view(mecha), "controls locked: everything is shown, nothing held")
	_player.unlock_controls()


# A thick smoke cloud at `pos`.
func _cloud(pos: Vector2) -> Node2D:
	var cloud: Node2D = CLOUD.instantiate()
	cloud.position = pos
	_arena.add_child(cloud)
	await wait_until(func(): return cloud.is_thick(), 3.0)
	return cloud


func _test_hold_smoke() -> void:
	await _stand_buildings(4.0)
	var at := Vector2(-200, 200)
	var open := Vector2(-100, 500)
	var far := Vector2(-200, 3000)
	var mecha := _mecha(open)
	var other := _mecha(Vector2(-400, 400))
	await _look(at, Vector2.RIGHT)
	check(_shown(mecha) and _shown(other), "two mechas in the open close by are seen")
	var cloud := await _cloud(far)
	await _step_to(mecha, far)
	check(_player.is_hidden_from_view(mecha) and not _player.is_held_in_view(mecha), "one goes into smoke: let go at once")
	check(not _player.is_hidden_from_view(other), "the other is still seen")
	await _step_to(mecha, open)
	check(not _player.is_hidden_from_view(mecha), "out of the smoke and close by it is seen again")
	await _step_to(mecha, far + Vector2(0, 1500))
	check(_player.is_hidden_from_view(mecha) and not _player.is_held_in_view(mecha), "behind the smoke: let go at once")
	await _step_to(mecha, open)
	await _step_to(other, Vector2(200, 200))
	check(_player.is_held_in_view(other), "the other steps into the building: held")
	cloud.position = at
	await get_tree().physics_frame
	check(MapSenses.in_smoke(at), "the smoke is on the player now")
	_player._update_view(_player.VIEW_CHECK_TIME)
	check(not _player.is_held_in_view(other) and _player.is_hidden_from_view(other), "the player in smoke: the held one is let go")
	check(_player.is_hidden_from_view(mecha) and not _player.is_held_in_view(mecha), "and so is the one that was in plain view")


func _test_hold_glimpse() -> void:
	var at := Vector2(-200, 200)
	var open := Vector2(-100, 500)
	var mecha := _mecha(Vector2(200, 200))
	await _look(at, Vector2.RIGHT)
	check(_hidden(mecha), "a mecha in the building is hidden")
	await _step_to(mecha, open)
	await _step_to(mecha, Vector2(200, 200))
	check(not _player.is_held_in_view(mecha), "flat buildings: out for one check and back in, it is not held")
	for i in 4:
		_player._update_view(_player.VIEW_CHECK_TIME)
	check(_hidden(mecha), "and fades out again")
	await _stand_buildings(2.0)
	_player._update_view(_player.VIEW_CHECK_TIME)
	check(_hidden(mecha), "standing buildings: in the building it is still hidden")
	await _step_to(mecha, open)
	check(mecha.modulate.a < 0.95, "out for one check it has only begun to fade in (%.2f)" % mecha.modulate.a)
	await _step_to(mecha, Vector2(200, 200))
	check(_player.is_held_in_view(mecha), "back in the building after that one check: held")
	for i in 4:
		_player._update_view(_player.VIEW_CHECK_TIME)
	check(_shown(mecha), "and it fades all the way in")
	var checks := _held_checks(mecha, 100)
	check(checks >= 14, "and stays for the rest of the hold (%d more checks)" % checks)


func _shown(body) -> bool:
	return not _player.is_hidden_from_view(body) and body.modulate.a > 0.95


func _test_cone() -> void:
	var o := Vector2(-4000, 4000)
	var reach: float = _player.get_view_reach()
	check(reach > 2000.0, "the cone reaches well past the screen (%.0f px)" % reach)
	var ahead := _mecha(o + Vector2(0, -1500))
	var edge := _mecha(o + Vector2.UP.rotated(deg_to_rad(_player.get_view_angle() * 0.5 - 3.0)) * 1500.0)
	var aside := _mecha(o + Vector2.UP.rotated(deg_to_rad(40.0)) * 1500.0)
	var behind := _mecha(o + Vector2(0, 1500))
	var close_behind := _mecha(o + Vector2(0, _player.VIEW_PERIPHERAL - 50.0))
	var past_reach := _mecha(o + Vector2(0, -(reach + 300.0)))
	await _look(o, Vector2.UP)
	check(_shown(ahead), "a mecha ahead in the cone is seen")
	check(_shown(edge), "one just inside the cone's edge too")
	check(_hidden(aside), "one 40 degrees off is hidden")
	check(_hidden(behind), "one behind is hidden")
	check(_shown(close_behind), "one behind but within 20 m is seen")
	check(_hidden(past_reach), "one past the light's reach is hidden")
	await _look(o, Vector2.DOWN)
	check(_shown(behind) and _hidden(ahead), "turning round swaps them")


func _test_wall() -> void:
	var behind := _mecha(Vector2(800, 200))
	var open := _mecha(Vector2(800, 700))
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(behind), "the mecha behind the building is faded out")
	await _look(Vector2(-600, 200), Vector2(1400, 500).normalized())
	check(_shown(open), "one in the open in the cone is shown")
	behind.global_position = Vector2(800, 700)
	await _look(Vector2(-600, 200), Vector2(1400, 500).normalized())
	check(_shown(behind), "it fades back in once it comes out from behind")


func _test_inside() -> void:
	var same := _mecha(Vector2(300, 300))
	var outside := _mecha(Vector2(-300, 200))
	await _look(Vector2(100, 100), Vector2(200, 200).normalized())
	check(_shown(same), "a mecha in the same building is seen")
	await _look(Vector2(100, 100), Vector2(-400, 100).normalized())
	check(_hidden(outside), "one outside is hidden, even in the cone")


func _test_hand_made() -> void:
	var inside := _mecha(Vector2(2200, 200))
	await _look(Vector2(1700, 200), Vector2.RIGHT)
	check(_hidden(inside), "from outside, the mecha inside is hidden")
	await _look(Vector2(2100, 300), Vector2(100, -100).normalized())
	check(_shown(inside), "from inside, it is seen")


func _test_entity() -> void:
	var stalker: Entity = STALKER.instantiate()
	stalker.position = Vector2(800, 200)
	_arena.add_child(stalker)
	stalker.setup(_arena)
	stalker.set_pause(true)
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(stalker), "the Entity behind the building is hidden")


func _test_locked() -> void:
	var behind := _mecha(Vector2(800, 200))
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(behind), "hidden while the player is in control")
	_player.lock_controls()
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_shown(behind), "shown while controls are locked")
	_player.unlock_controls()


func _test_light_layer() -> void:
	var root := Node2D.new()
	var ground := Polygon2D.new()
	ground.light_mask = 1 | 32
	root.add_child(ground)
	var internal := Sprite2D.new()
	root.add_child(internal, false, Node.INTERNAL_MODE_BACK)
	_arena.add_child(root)
	MapSenses.join_sight_light(root)
	check(ground.light_mask & MapSenses.SIGHT_LIGHT_MASK, "a map node joins the sight light layer")
	check(ground.light_mask & 32 and ground.light_mask & 1, "keeping the layers it had")
	check(internal.light_mask & MapSenses.SIGHT_LIGHT_MASK, "internal children too")


# ---- IR ----

# A mecha held at `celsius` (absolute): its physics off so it doesn't cool.
func _hot_mecha(pos: Vector2, celsius: float) -> Mecha:
	var mecha := _mecha(pos)
	mecha.set_physics_process(false)
	mecha.external_temp = celsius - Mecha.AMBIENT_TEMP
	return mecha


func _ir_tracks() -> Array[Dictionary]:
	return _player.contacts.query({"source": IRSensing.SOURCE})


func _test_ir_mecha() -> void:
	var head = _player.build.head
	var sensitivity: float = head.ir_sensitivity
	var identification: float = head.ir_identification
	check(sensitivity > Mecha.AMBIENT_TEMP and identification > sensitivity, "the stock head senses before it identifies (%.0f, %.0f °C)" % [sensitivity, identification])
	check(StatsPanel.sum_stat({"head": head}, "ir_sensitivity") == sensitivity
			and StatsPanel.sum_stat({"head": head}, "ir_identification") == identification, "the stats panel reads both")
	var behind := _hot_mecha(Vector2(800, 200), sensitivity - 10.0)
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(behind) and _ir_tracks().is_empty(), "cooler than the sensitivity, behind a wall: nothing")
	behind.external_temp = sensitivity + 10.0 - Mecha.AMBIENT_TEMP
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	var tracks := _ir_tracks()
	check(_hidden(behind), "hot enough to sense: still not seen")
	if not check(tracks.size() == 1 and tracks[0].body == behind and tracks[0].live, "but tracked by its heat"):
		return
	check(tracks[0].kind == IRSensing.KIND and tracks[0].reveal == "ping", "as an UNKNOWN ping")
	var hud := HudContacts.new()
	add_child(hud)
	hud.setup(_player, [])
	hud._process(0.0)
	var marks := hud.get_marks()
	check(marks.size() == 1 and str(marks[0].text).begins_with("UNKNOWN"), "the HUD marks it UNKNOWN (%s)" % str(marks.map(func(m): return m.text)))
	var before: Vector2 = marks[0].at if not marks.is_empty() else Vector2.ZERO
	behind.global_position += Vector2(0, 40)
	hud._process(0.0)
	var after: Vector2 = hud.get_marks()[0].at if not hud.get_marks().is_empty() else Vector2.ZERO
	var moved: Vector2 = (_player.get_viewport().get_canvas_transform() * Vector2(0, 40)) - _player.get_viewport().get_canvas_transform() * Vector2.ZERO
	check((after - before).is_equal_approx(moved.round()) or (after - before).distance_to(moved) < 1.5,
			"and the marker follows it live, between view checks too")
	_player._update_view(0.1)
	check(_ir_tracks()[0].position == behind.global_position, "each view check puts the track where it is")
	behind.external_temp = 0.0
	_player.contacts.advance(_player.IR_TTL + 0.1)
	_player._update_view(0.1)
	var ghost := _ir_tracks()
	check(ghost.size() == 1 and not ghost[0].live, "cooled off, the track turns into a ghost where it was last")
	behind.external_temp = identification + 10.0 - Mecha.AMBIENT_TEMP
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_shown(behind), "hot enough to identify: seen through the wall, as a lit mecha is")
	check(_ir_tracks().is_empty(), "with no UNKNOWN marker trailing it")
	hud.queue_free()


func _test_ir_limits() -> void:
	var head = _player.build.head
	var inside := _hot_mecha(Vector2(2200, 200), head.ir_identification + 50.0)
	await _look(Vector2(1700, 200), Vector2.RIGHT)
	check(_hidden(inside) and _ir_tracks().is_empty(), "inside another building, however hot: no heat gets out")
	var behind := _hot_mecha(Vector2(800, 200), head.ir_identification + 50.0)
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_shown(behind), "out in the open behind a wall, it's identified")
	_player.lose_part("head")
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(behind) and _ir_tracks().is_empty(), "with the head gone, the IR sensor is gone")


func _test_ir_entity() -> void:
	var head = _player.build.head
	var stalker: Entity = STALKER.instantiate()
	stalker.position = Vector2(800, 200)
	_arena.add_child(stalker)
	stalker.setup(_arena)
	stalker.set_pause(true)
	check(stalker.body_temp < head.ir_sensitivity, "an Entity is cooler than the stock head senses by default")
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(stalker) and _ir_tracks().is_empty(), "so it isn't tracked")
	stalker.body_temp = head.ir_sensitivity + 5.0
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(stalker) and _ir_tracks().size() == 1, "a warmer one is an UNKNOWN track")
	stalker.body_temp = head.ir_identification + 5.0
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_shown(stalker), "a hot one is seen")


func _test_tethered_fisher() -> void:
	var fisher: Fisher = load("res://game/entities/fisher/Fisher.tscn").instantiate()
	fisher.position = Vector2(800, 200)
	_arena.add_child(fisher)
	fisher.setup(_arena)
	fisher.set_pause(true)
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(fisher), "a Fisher behind the building is hidden")
	fisher.harpoon = Fisher.Harpoon.LATCHED
	fisher._latched_to = _player
	check(fisher.is_tethered_to(_player), "its harpoon in the player")
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_shown(fisher), "is shown, through the wall, behind the player")
	fisher.harpoon = Fisher.Harpoon.NONE
	await _look(Vector2(-600, 200), Vector2.RIGHT)
	check(_hidden(fisher), "and hidden again once the harpoon is out")


func _test_occluders() -> void:
	_player.global_position = Vector2(-600, 200)
	var made := await wait_until(func(): return _field.occluder_count() == 1, 2.0)
	check(made, "the building near the player has an occluder")
	_field.update_occluders(Vector2(-20000, 200))
	check_eq(_field.occluder_count(), 0, "it is dropped once the player is far away")
