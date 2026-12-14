extends TestSuite

# HubTest: the hub (game/hub), on the real scene and its real map.
#   - it is home: the home tiles are on the Mech OS sidebar, the weapons are
#     safe, nothing on the map is salvage, and leaving puts Mech OS back
#   - each home function has a facility on the map; Interact at one opens
#     what its Mech OS tile opens
#   - its buildings can't be entered, and a wide mecha still gets from the
#     start to every facility, the exit and every arrival place
#   - the Hangar refits the mecha on the map: it walks itself to the
#     Hangar's box, the camera holds on it, parts swap on the live mecha and
#     reach the saved design, and a mecha missing a part can't leave
#   - the mouse wheel is the throttle only while aiming
#   - the mecha's movement is heard by its throttle: nowhere while it stands
#     or moves at half throttle or under, further from there up to full,
#     and the HUD's sound meter follows it
#   - the HUD brackets a facility on screen (grey) and points to one off it,
#     and brackets the exit (white)
#   - deploying: the exit takes nobody until DEP has cleared a site, then
#     standing in it launches that site; DEP stands a clearance down again
#   - Home.go's arrival place, and the lost expedition reported once
#   - the Simulator leads to the other modes
#
# Scene changes are captured (TransitionManager.captured).

const HUB := preload("res://game/hub/Hub.tscn")
const EXPEDITION_SCENE := "res://game/expedition/Expedition.tscn"

var _hub: Hub = null


func _init() -> void:
	time_scale = 2.0


func run_tests() -> void:
	await case("the hub is home", _test_home)
	await case("every home function has a facility that opens it", _test_facilities)
	await case("the buildings are closed, and every door can be reached", _test_closed_buildings)
	await case("the Hangar docks the mecha and refits it where it stands", _test_refit)
	await case("EQP away from the Hangar refits on the spot", _test_refit_anywhere)
	await case("the wheel scrolls windows without touching the throttle", _test_wheel_throttle)
	await case("the sound meter follows the noise the mecha makes", _test_sound_meter)
	await case("the HUD marks the facilities and the exit", _test_markers)
	await case("the exit takes nobody without a clearance", _test_exit_without_clearance)
	await case("a cleared pilot deploys by standing in the exit", _test_deploy)
	await case("standing down cancels the deployment", _test_stand_down)
	await case("the pilot arrives where Home.go said", _test_arrival)
	await case("a lost expedition is reported once", _test_loss_notice)
	await case("the Simulator leads to the other modes", _test_simulator)
	await case("PILOTS opens the pilot profiles", _test_pilots)
	await case("leaving the hub puts Mech OS back", _test_leaving)


func before_each() -> void:
	await _close_hub()
	PlayerProgress.reset()
	StoryDirector.reset(false)
	TransitionManager.captured.clear()
	Home.arrive_at = ""


func _open_hub() -> Hub:
	_hub = HUB.instantiate()
	add_child(_hub)
	await wait_frames(3)
	await get_tree().physics_frame
	return _hub


func _close_hub() -> void:
	if is_instance_valid(_hub):
		_hub.queue_free()
		await wait_frames(3)
	_hub = null
	MechOS.close_all()


# Puts the player somewhere and lets the areas there notice it.
func _move_player(to: Vector2) -> void:
	_hub.player.global_position = to
	_hub.player.velocity = Vector2.ZERO
	for _i in 4:
		await get_tree().physics_frame


func _test_home() -> void:
	var hub := await _open_hub()
	check(is_instance_valid(hub.player), "the pilot's mecha is on the map")
	for app_id in MechOS.HOME_APPS:
		check(MechOS.is_app_available(app_id), "%s is on the sidebar" % app_id)
	check(MechOS.is_app_available("deployments") and MechOS.is_app_available("messenger"), "with DEP and MSG, which the field hides")
	check(MechOS.recycling_enabled, "recycling and selling work here")
	check(hub.player.is_withheld(hub.player.ABILITY_FIRE), "the weapons are safe")
	check(SalvageField.find(hub) == null, "nothing on the map is salvage")
	check(not PlayerProgress.is_in_expedition(), "nothing is at stake")
	check(hub.PauseMenu.quits_game, "Quit closes the game from here")
	check_eq(hub.get_exits().size(), 1, "one way out")
	var bounds := MapBounds.find(hub)
	var exit: ExitPoint = hub.get_exits()[0]
	var play := bounds.play_rect()
	check(is_equal_approx(exit.global_position.y - exit.size.y * 0.5, play.position.y), "against the north edge of the play area")
	check(bounds.is_in_play_area(hub.player.global_position), "the pilot starts inside the play area")
	check(BuildingField.find(hub).building_at(hub.player.global_position) < 0, "and outside every building")


func _test_facilities() -> void:
	var hub := await _open_hub()
	var buildings := BuildingField.find(hub)
	var bounds := MapBounds.find(hub)
	for function in Hub.FUNCTIONS:
		var facility := hub.get_facility(function)
		if not check(facility != null, "%s has a facility" % function):
			continue
		check(bounds.is_in_play_area(facility.global_position), "%s is inside the play area" % facility.display_name)
		check(buildings.building_at(facility.global_position) < 0, "%s is at a door, not under a roof" % facility.display_name)
	check_eq(hub.get_facilities().size(), Hub.FUNCTIONS.size(), "and nothing else has one")

	var opens := {"stash": ["stash", "mech_cargo"], "materials": ["materials"], "fabricator": ["fabricator"],
			"facilities": ["facilities"], "net": ["net"], "deployments": ["deployments"], "simulator": ["simulator"]}
	for function in opens:
		MechOS.close_all()
		var facility := hub.get_facility(function)
		await _move_player(facility.global_position + Vector2(0, facility.size.y * 0.5 + 60.0))
		check(hub.player.get_closest_interactable() == facility, "%s is in reach at its door" % facility.display_name)
		facility.interact(hub.player)
		await wait_frames(2)
		for app_id in opens[function]:
			check(MechOS.is_app_open(app_id), "%s opens %s" % [facility.display_name, app_id])
	check(MechOS.desk_open, "an open window puts the pilot at the desk")
	check(MouseManager.pointer_forced, "with the pointer free")
	MechOS.close_all()
	await wait_frames(2)
	check(not MechOS.desk_open and not MouseManager.pointer_forced, "closing the windows ends that")

	await _move_player(hub.get_facility("stash").global_position + Vector2(4000, 0))
	check(hub.player.get_closest_interactable() == null, "nothing is in reach away from the doors")


func _test_closed_buildings() -> void:
	var hub := await _open_hub()
	var player = hub.player
	var buildings := BuildingField.find(hub)
	check(buildings.solid, "the hub's buildings are solid")
	var door: Vector2 = hub.get_facility("materials").global_position
	await _move_player(door)
	var nearest := -1
	for i in buildings.buildings_within(door, 1000.0):
		if nearest < 0 or buildings.distance_to_building(i, door) < buildings.distance_to_building(nearest, door):
			nearest = i
	for _i in 120:
		player.velocity = player.global_position.direction_to(buildings.polygon_centre(nearest)) * 600.0
		player.move_and_slide()
		await get_tree().physics_frame
	check(buildings.distance_to_building(nearest, player.global_position) < buildings.distance_to_building(nearest, door),
			"the mecha walks up to the Materials Yard")
	check(buildings.building_at(player.global_position) < 0, "and its wall stops it")
	check(not player.is_inside_building, "outside")

	# A circle wider than the starting mecha, over everything that stays put.
	const RADIUS := 140.0
	const STEP := 100.0
	var start: Vector2 = hub.get_node("Map/StartPositions/Pos1").global_position
	var query := PhysicsShapeQueryParameters2D.new()
	var circle := CircleShape2D.new()
	circle.radius = RADIUS
	query.shape = circle
	query.collision_mask = MapSenses.BARRIER_MASK
	var space := hub.get_world_2d().direct_space_state
	var play := MapBounds.find(hub).global_play_rect()
	var left: Array = hub.get_facilities() + hub.get_exits() + hub.get_node("Map/StartPositions").get_children()
	var seen := {Vector2i.ZERO: true}
	var todo: Array[Vector2i] = [Vector2i.ZERO]
	var k := 0
	while k < todo.size() and not left.is_empty():
		var cell := todo[k]
		k += 1
		var here := start + Vector2(cell) * STEP
		left = left.filter(func(spot): return spot.global_position.distance_to(here) > STEP)
		for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := cell + side
			var at := start + Vector2(next) * STEP
			if seen.has(next) or not play.has_point(at):
				continue
			seen[next] = true
			query.transform = Transform2D(0.0, at)
			if space.intersect_shape(query, 1).is_empty():
				todo.append(next)
	check(left.is_empty(), "every facility, the exit and the arrival places can be reached (not: %s)" % [left.map(func(spot): return spot.name)])


func _slot(equipment, part_type: String, side: int) -> PartSlot:
	for slot in equipment.part_slots:
		if slot.part_type == part_type and slot.part_side == side:
			return slot
	return null


func _test_refit() -> void:
	var hub := await _open_hub()
	var player = hub.player
	var hangar := hub.get_facility("hangar")
	PlayerProgress.add_part("arm_weapon", "Clarent-01", false)
	var old_weapon: String = PlayerProgress.get_current_mecha()["arm_weapon_left"]
	await _move_player(hangar.global_position + Vector2(160, 200))
	check(player.get_closest_interactable() == hangar, "the Hangar is in reach")
	hangar.interact(player)
	check(TransitionManager.captured.is_empty(), "the Hangar changes no scene")
	check(hub.is_refitting() and player.controls_locked, "the mecha's controls lock")
	check(not MechOS.is_app_open("equipment"), "EQP waits for the mecha to dock")
	var docked := await wait_until(func(): return MechOS.is_app_open("equipment"), 20.0)
	check(docked, "then EQP opens")
	check(player.global_position.distance_to(hangar.global_position) <= Hub.DOCK_ARRIVED + 1.0,
			"with the mecha in the middle of the Hangar's box (%.0f px off)" % player.global_position.distance_to(hangar.global_position))
	check(MechOS.is_app_open("mech_cargo") and MechOS.is_app_open("stash"), "beside the cargo and the stash")
	check(MechOS.equipment_customizable, "the parts can be swapped")
	check(hangar.is_open and not hangar.marker_shown(), "the Hangar's bracket and prompt are off the HUD meanwhile")
	check_eq(player.held_zoom, Hub.REFIT_ZOOM, "the camera is held zoomed in on the mecha")
	check(player.held_pan != null, "and panned to the gap between the windows")
	await wait_frames(3)
	var cargo: MechWindow = MechOS.open_windows["mech_cargo"]
	var equipment: EquipmentWindow = MechOS.open_windows["equipment"]
	check(cargo.position.y > equipment.position.y + 200.0, "the cargo window leaves that gap above it")

	# What a drag from the stash onto the left arm slot does.
	var stash := PlayerProgress.get_stash_inventory()
	var weapon: item_stack = null
	for stack in stash.get_stacks():
		if stack.is_part() and stack.item_id == "Clarent-01":
			weapon = stack
	if check(weapon != null, "the new weapon is in the stash"):
		stash.remove_item_stack(weapon)
		check(equipment.try_equip(_slot(equipment, "arm_weapon", PartSlot.SIDE.LEFT), weapon), "it drops onto the left arm")
		check_eq(player.build.arm_weapon_left.part_id, "Clarent-01", "the mecha on the map carries it")
		check_eq(PlayerProgress.get_current_mecha()["arm_weapon_left"], "Clarent-01", "and the saved design has it")
		check(PlayerProgress.count_part("arm_weapon", old_weapon) == 1, "the old weapon went to the stash")

	# A mecha with no core can't leave.
	var core_slot := _slot(equipment, "core", PartSlot.SIDE.SINGLE)
	var core_id: String = player.build.core.part_id
	equipment._set_mecha_part_for_slot(core_slot, null)
	equipment.refresh_slots()
	equipment.parts_changed.emit()
	await wait_frames(3)
	MechOS.close_app("equipment")
	await wait_frames(3)
	check(hub.is_refitting() and MechOS.is_app_open("equipment"), "closing EQP with no core keeps the refit open")
	check(player.controls_locked, "and the controls locked")
	check("CORE" in hub.PlayerHUD.hud_alerts._notice, "and the HUD names the missing part")
	equipment = MechOS.open_windows["equipment"]
	equipment._set_mecha_part_for_slot(_slot(equipment, "core", PartSlot.SIDE.SINGLE), core_id)
	equipment.refresh_slots()
	equipment.parts_changed.emit()
	await wait_frames(2)

	MechOS.close_app("equipment")
	await wait_frames(3)
	check(not hub.is_refitting(), "closing EQP with a whole mecha ends the refit")
	check(not player.controls_locked, "the controls come back")
	check(player.held_zoom == null, "and so does the camera's zoom")
	var pan_back := await wait_until(func(): return player.held_pan == null, 10.0)
	check(pan_back, "and, once it has eased back, its pan")
	check(not hangar.is_open and hangar.marker_shown(), "the Hangar's bracket is back on the HUD")
	check(not MechOS.equipment_customizable, "parts are fixed again")
	check(not MechOS.is_app_open("stash") and not MechOS.is_app_open("mech_cargo"), "the refit's windows close with it")
	check_eq(player.throttle, 1.0, "the throttle is what it was")


func _test_refit_anywhere() -> void:
	var hub := await _open_hub()
	var player = hub.player
	await _move_player(hub.get_facility("stash").global_position + Vector2(3000, 0))
	var at: Vector2 = player.global_position
	MechOS.toggle_app("equipment")
	await wait_frames(3)
	check(hub.is_refitting() and MechOS.is_app_open("equipment"), "EQP opens the refit at once")
	check(player.global_position.distance_to(at) < 20.0, "the mecha stays where it is")
	check(player.controls_locked and MechOS.equipment_customizable, "locked, with the parts free")
	MechOS.toggle_app("equipment")
	await wait_frames(3)
	check(not hub.is_refitting() and not player.controls_locked, "EQP again ends it")

	# ESC while the mecha is still walking to the box calls the refit off.
	var hangar := hub.get_facility("hangar")
	await _move_player(hangar.global_position + Vector2(200, 220))
	hangar.interact(player)
	check(hub.is_refitting() and not MechOS.is_app_open("equipment"), "docking")
	var escape := InputEventAction.new()
	escape.action = "escape"
	escape.pressed = true
	hub._input(escape)
	check(not hub.is_refitting() and not player.controls_locked, "ESC while docking calls it off")
	check_eq(player.throttle, 1.0, "with the throttle back")


func _wheel(action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	_hub.player._input(event)


func _test_wheel_throttle() -> void:
	var hub := await _open_hub()
	var player = hub.player
	check(MouseManager.is_aiming(), "on the map the mouse aims")
	var status: HudStatus = hub.PlayerHUD.hud_status
	await wait_frames(2)
	check_eq(status.get_throttle_text(), "100%", "the HUD's throttle bar reads full")
	_wheel("throttle_down")
	check(player.throttle < 1.0, "there the wheel lowers the throttle")
	await wait_frames(2)
	check_eq(status.get_throttle_text(), "90%", "and the bar follows")
	check(is_equal_approx(status.get_throttle_ratio(), 0.9), "by its fill too")
	_wheel("throttle_up")
	check_eq(player.throttle, 1.0, "and raises it")
	check_eq(HudStatus.format_throttle(0.0), "STOP", "at nothing the bar reads STOP")
	hub.use_function("stash")
	await wait_frames(3)
	check(not MouseManager.is_aiming(), "with a window open the pointer is free")
	for _i in 12:
		_wheel("throttle_down")
	check_eq(player.throttle, 1.0, "and the wheel leaves the throttle alone")
	MechOS.close_all()
	await wait_frames(3)


func _test_sound_meter() -> void:
	var hub := await _open_hub()
	var player = hub.player
	var status: HudStatus = hub.PlayerHUD.hud_status
	var full: float = player.build.chassis.step_sound_max_distance
	var full_level: float = HudStatus.sound_level("quiet", full)
	check(full_level > HudStatus.SOUND_THRESHOLD, "movement heard at full range stands over the tick (%.2f)" % full_level)
	check(HudStatus.sound_level("quiet", 100.0) > HudStatus.SOUND_THRESHOLD, "so does the faintest sound that is heard")
	check(HudStatus.sound_level("quiet", 100.0) < full_level, "lower, the less far it carries")
	check(HudStatus.sound_level("loud", 600.0) >= full_level, "a loud sound stands above any movement")
	check(is_equal_approx(HudStatus.sound_level("loud", 20000.0), 1.0), "gunfire heard a kilometre off fills the bar")
	check_eq(HudStatus.sound_level("quiet", 0.0), 0.0, "a sound that carries nowhere is nothing")
	check(HudStatus.drive_level(0.0, 0.0) < HudStatus.drive_level(Mecha.QUIET_THROTTLE, 0.0)
			and HudStatus.drive_level(Mecha.QUIET_THROTTLE, 0.0) < HudStatus.SOUND_THRESHOLD,
			"unheard movement rises with the throttle, under the tick")

	await wait_frames(3)
	check_eq(player.get_drive(), 0.0, "standing, the mecha isn't driving")
	check_eq(player.get_movement_sound_range(), 0.0, "and its movement is heard nowhere")
	check(is_equal_approx(status.get_sound_level(), HudStatus.SOUND_IDLE) and not status.is_sound_loud(),
			"the meter idles under the tick")

	var heard := []
	var listen := func(sound): heard.append(sound)
	player.made_sound.connect(listen)
	player.lock_controls()
	player.scripted_move = Vector2(0, -1)
	await wait_frames(4)
	check_eq(player.get_drive(), 1.0, "moving at full throttle is full drive")
	check(is_equal_approx(player.get_movement_sound_range(), full), "heard at the chassis's full range")
	check(status.is_sound_loud() and is_equal_approx(status.get_sound_level(), full_level), "and the meter is over the tick")
	check(status._sound_gauge.critical, "with the bar bright")
	var passive := await wait_until(func(): return heard.any(func(s): return s.type == "chassis"), 5.0)
	check(passive, "its running gear makes a sound others hear")
	check(heard.all(func(s): return s.volume_type == "quiet" and is_equal_approx(s.max_distance, full)), "a quiet one, at that range")

	player.throttle = 0.8
	await wait_frames(4)
	var eased: float = player.get_movement_sound_range()
	check(eased > 0.0 and eased < full, "easing the throttle shortens it (%d px)" % int(eased))
	check(status.is_sound_loud() and status.get_sound_level() < full_level, "and lowers the meter, still over the tick")

	player.throttle = Mecha.QUIET_THROTTLE
	heard.clear()
	await wait_frames(4)
	check_eq(player.get_movement_sound_range(), 0.0, "at half throttle its movement is heard nowhere")
	var fell := await wait_until(func(): return not status.is_sound_loud(), 10.0)
	check(fell, "the meter falls back under the tick")
	await wait_seconds(Mecha.PASSIVE_SOUNDS_INTERVAL * 2.5)
	check(heard.is_empty(), "and it makes no sound")
	check(status.get_sound_level() > HudStatus.SOUND_IDLE, "though the meter shows it moving")

	player.throttle = 1.0
	player.unlock_controls()
	player.made_sound.disconnect(listen)
	await wait_until(func(): return not status.is_sound_loud(), 10.0)
	player.create_sound("loud", "shooting", 20000.0)
	await wait_until(func(): return status.is_sound_loud(), 2.0)
	check(status.is_sound_loud() and status.get_sound_level() > full_level, "a shot puts it over the tick, above movement")
	fell = await wait_until(func(): return not status.is_sound_loud(), 10.0)
	check(fell, "then it falls back under")
	check(is_equal_approx(status._sound_gauge.marker, HudStatus.SOUND_THRESHOLD), "the tick is at the threshold")

	var other := Node2D.new()
	hub.add_child(other)
	var before := status.get_sound_level()
	status._on_player_sound({"volume_type": "loud", "max_distance": 20000.0, "source": other})
	status._on_player_sound({"volume_type": "quiet", "max_distance": 2000.0, "source": player,
			"position": player.global_position + Vector2(900, 0)})
	await wait_frames(3)
	check(status.get_sound_level() <= before, "someone else's noise, or a device's elsewhere, doesn't move it")
	other.queue_free()


func _test_markers() -> void:
	var hub := await _open_hub()
	var markers: HudMarkers = hub.PlayerHUD.hud_markers
	var near := hub.get_facility("fabricator")
	var far := hub.get_facility("net")
	await _move_player(near.global_position + Vector2(0, 300))
	await wait_frames(3)
	var mark := markers.mark_of(near)
	check(not mark.is_empty() and mark.arrow == false, "a facility on screen has a bracket")
	check_eq(mark.get("color"), &"g4", "in the grey of salvage")
	check_eq(mark.get("text"), "WORKSHOP", "with its name")
	var far_mark := markers.mark_of(far)
	check(not far_mark.is_empty() and far_mark.arrow == true, "a facility off screen has an arrow")
	check(str(far_mark.get("text", "")).begins_with("COMMS POST "), "with its name and distance")
	check(far_mark.is_empty() or far_mark.dir.x > 0.0, "pointing its way (east)")

	var exit: ExitPoint = hub.get_exits()[0]
	check(markers.mark_of(exit).is_empty(), "the exit is unmarked from far away (no arrow of its own)")
	check(not hub.PlayerHUD.exit_marker.visible, "and nothing points to it before a clearance")
	await _move_player(exit.global_position + Vector2(0, 700))
	await wait_frames(3)
	var exit_mark := markers.mark_of(exit)
	check(not exit_mark.is_empty() and exit_mark.arrow == false, "on screen it has a bracket")
	check_eq(exit_mark.get("color"), &"g6", "a white one")
	check_eq(exit_mark.get("text"), "DEPLOY", "named for what it does here")


func _test_exit_without_clearance() -> void:
	var hub := await _open_hub()
	var exit: ExitPoint = hub.get_exits()[0]
	await _move_player(exit.global_position)
	await wait_frames(2)
	check_eq(hub.player.get_extract_progress(), -1.0, "standing in the exit starts nothing")
	check(MechOS.is_app_open("deployments"), "it opens DEP instead")
	check(hub.get_cleared_site().is_empty(), "no site is cleared")
	await wait_seconds(6.0)
	check(TransitionManager.captured.is_empty(), "and nothing launches")


func _test_deploy() -> void:
	var hub := await _open_hub()
	var cargo: Inventory = hub.player.mech_inventory
	var dep: DeploymentsWindow = MechOS.open_app("deployments")
	check_eq(dep.deploy_button.text, "DEPLOY", "DEP offers to deploy")
	dep.deploy_button.pressed.emit()
	await wait_frames(2)
	check(TransitionManager.captured.is_empty(), "DEPLOY launches nothing here")
	check_eq(hub.get_cleared_site().get("name"), "HELWAN", "it clears the pilot for the site")
	check(dep.is_cleared() and dep.deploy_button.text == "STAND DOWN", "and DEP says so")
	MechOS.close_all()
	await wait_frames(2)
	check(hub.PlayerHUD.exit_marker.visible, "the HUD points to the road out")

	var exit: ExitPoint = hub.get_exits()[0]
	await _move_player(exit.global_position)
	check(hub.player.get_extract_progress() >= 0.0, "standing in the exit starts the countdown")
	check(hub.PlayerHUD.hud_alerts.extracting, "shown on the HUD")
	check_eq(hub.PlayerHUD.hud_alerts.extract_word, Hub.DEPLOYING, "as deploying")
	var launched := await wait_until(func(): return TransitionManager.captured.has(EXPEDITION_SCENE), 15.0)
	check(launched, "and then the expedition launches")
	check(PlayerProgress.get_mech_inventory() == cargo, "with the cargo the mecha carried")


func _test_stand_down() -> void:
	var hub := await _open_hub()
	var exit: ExitPoint = hub.get_exits()[0]
	await _move_player(exit.global_position)
	var dep: DeploymentsWindow = MechOS.open_app("deployments")
	dep.deploy_button.pressed.emit()
	await wait_frames(2)
	check(hub.player.get_extract_progress() >= 0.0, "cleared while standing in the exit: the countdown starts at once")
	dep.deploy_button.pressed.emit()
	await wait_frames(2)
	check(hub.get_cleared_site().is_empty(), "STAND DOWN clears the clearance")
	check_eq(hub.player.get_extract_progress(), -1.0, "and stops the countdown")
	check_eq(dep.deploy_button.text, "DEPLOY", "DEP offers to deploy again")
	await wait_seconds(6.0)
	check(TransitionManager.captured.is_empty(), "nothing launches")

	var design := PlayerProgress.DEFAULT_MECHA.duplicate()
	design["core"] = false
	PlayerProgress.set_current_mecha(design, false)
	await wait_frames(2)
	check(dep.deploy_button.disabled, "an incomplete mecha can't be cleared")


func _test_arrival() -> void:
	var hub := await _open_hub()
	var first: Vector2 = hub.get_node("Map/StartPositions").get_child(0).global_position
	check(hub.player.global_position.distance_to(first) < 5.0, "by default at the map's first start position")
	await _close_hub()

	Home.arrive_at = Home.ARRIVE_ROAD
	hub = await _open_hub()
	var road: Vector2 = hub.get_node("Map/StartPositions/" + Home.ARRIVE_ROAD).global_position
	check(hub.player.global_position.distance_to(road) < 5.0, "on the road in after an expedition")
	check_eq(Home.arrive_at, "", "the place is used once")
	var exit: ExitPoint = hub.get_exits()[0]
	check(not exit.mechas_inside().has(hub.player), "outside the exit")

	TransitionManager.captured.clear()
	Home.go("Leaving Hangar...", Home.ARRIVE_HANGAR)
	check_eq(TransitionManager.captured, [Home.SCENE_PATH], "Home.go leaves for the hub")
	check_eq(Home.arrive_at, Home.ARRIVE_HANGAR, "and names the place")
	check(hub.has_node("Map/StartPositions/" + Home.ARRIVE_HANGAR), "which the map has")


func _test_loss_notice() -> void:
	var cargo := Inventory.new()
	cargo.initialize_grid(6, 8)
	cargo.add_stack_anywhere(item_stack.from_generic(load("res://database/items/salvage/wiring_harness.tres")))
	PlayerProgress.set_mech_inventory(cargo)
	PlayerProgress.begin_expedition()
	PlayerProgress.lose_expedition(PlayerProgress.LOSS_ABANDONED)

	var hub := await _open_hub()
	check(hub.has_node("Notices/LossNotice"), "the hub reports the lost expedition")
	if hub.has_node("Notices/LossNotice"):
		var text := str(hub.get_node("Notices/LossNotice").find_children("*", "Label", true, false).map(func(l): return l.text))
		check("ABANDONED" in text and "Wiring Harness" in text, "saying it was abandoned and what was lost")
	await _close_hub()

	hub = await _open_hub()
	check(not hub.has_node("Notices/LossNotice"), "only once")


func _test_pilots() -> void:
	await _open_hub()
	check(MechOS.is_app_available("pilots"), "PILOTS is on the sidebar")
	TransitionManager.captured.clear()
	MechOS.toggle_app("pilots")
	check_eq(TransitionManager.captured, [Profiles.SCENE_PATH], "and opens the pilot profiles")


func _test_simulator() -> void:
	await _open_hub()
	var sim: SimulatorWindow = MechOS.open_app("simulator")
	for mode in SimulatorWindow.MODES:
		check(ResourceLoader.exists(mode.scene), "%s exists" % mode.scene)
		TransitionManager.captured.clear()
		sim = MechOS.open_app("simulator")
		sim.buttons[mode.id].pressed.emit()
		check_eq(TransitionManager.captured, [mode.scene], "%s opens %s" % [mode.name, str(mode.scene).get_file()])
	check(SimulatorWindow.MODES.any(func(m): return m.scene == Onboarding.SCENE_PATH), "the onboarding is one of them")

	var design := PlayerProgress.DEFAULT_MECHA.duplicate()
	design["core"] = false
	PlayerProgress.set_current_mecha(design, false)
	sim = MechOS.open_app("simulator")
	await wait_frames(2)
	check(sim.buttons["test_arena"].disabled, "an incomplete mecha can't enter the test arena")
	check(not sim.buttons["observer"].disabled, "the observer needs no mecha")
	check("CORE" in sim.get_block_reason(), "and the window names the missing part")


func _test_leaving() -> void:
	var hub := await _open_hub()
	hub.clear_to_deploy(DeploymentsWindow.SITES[0])
	await _close_hub()
	await wait_frames(2)
	for app_id in MechOS.HOME_APPS:
		check(not MechOS.is_app_available(app_id), "%s is off the sidebar" % app_id)
	check(not MechOS.deploy_handler.is_valid(), "DEP launches again")
	check(MechOS.cleared_site.is_empty(), "no clearance is left behind")
	check(not MechOS.recycling_enabled and not MechOS.home_field and not MechOS.desk_open, "and the home rules are off")
	check(not MechOS.app_openers.has("equipment"), "EQP opens the equipment window again")
