extends TestSuite

# HubPilotsTest: the other pilots in the hub (HubPilots), who stroll between
# the map's StrollSpots.
#   - on arrival: how many there are, where they start, off Local, scripted.
#   - the spots: on open ground, clear of the facilities, the exit and the
#     places where the pilot arrives.
#   - strolling: each walks at its slow pace, gets to its spots without
#     getting stuck, stays a while and moves on; no two share a spot.
#   - manners: one that walks into the pilot doesn't shove it.
#   - one held in place gives up and picks another spot.
#   - the exit takes none of them, and opens nothing for them.
#   - leaving the hub takes them along; a map without spots has none.

const HUB := preload("res://game/hub/Hub.tscn")
## How far (px) a spot keeps from the middle of a facility: its box, the
## reach round it and a mecha's own size.
const FACILITY_CLEARANCE := 470.0
const EXIT_CLEARANCE := 700.0
const ARRIVAL_CLEARANCE := 750.0
const OPEN_RADIUS := 200.0
## A slow mecha's longest walk takes over three minutes: one that is this far
## (px) from where it set off is on its way.
const ON_ITS_WAY := 1500.0

var _hub: Hub = null


func _init() -> void:
	time_scale = 4.0


func run_tests() -> void:
	await case("other pilots are about when the pilot arrives", _test_arrival)
	await case("their spots are on open ground, out of the way", _test_spots)
	await case("they stroll from spot to spot, each to its own", _test_strolling)
	await case("one that walks into the pilot doesn't shove it", _test_no_shoving)
	await case("one that can't get on picks another spot", _test_gives_up)
	await case("the exit takes none of them", _test_exit)
	await case("they leave with the hub, and need spots to be there", _test_leaving)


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
	var field := BuildingField.find(_hub)
	await wait_until(func(): return field.routes_ready(), 30.0)
	return _hub


func _close_hub() -> void:
	if is_instance_valid(_hub):
		_hub.queue_free()
		await wait_frames(3)
	_hub = null
	MechOS.close_all()


func _test_arrival() -> void:
	var hub := await _open_hub()
	check_eq(hub.pilots.mechas.size(), HubPilots.COUNT, "as many as there should be")
	var near := 0
	for mecha in hub.pilots.mechas:
		var away: float = mecha.global_position.distance_to(hub.player.global_position)
		check(away > HubPilots.ARRIVAL_CLEARANCE * 0.8, "%s starts away from the pilot (%.0f px)" % [mecha.mecha_name, away])
		if away < hub.player.sight_radius():
			near += 1
		check(mecha.scripted, "%s is scripted: it doesn't think or fight" % mecha.mecha_name)
		check(not mecha.is_anonymous and mecha.mecha_name != "", "it has a name for its tag")
		check(not hub.local_pilots._pilots.has(mecha), "and isn't on Local")
	check(near >= 1, "some are near enough to be seen (%d)" % near)


func _test_spots() -> void:
	var hub := await _open_hub()
	var spots: Array = hub.get_node("Map").get_stroll_spots()
	check(spots.size() > HubPilots.COUNT, "there are more spots than pilots (%d)" % spots.size())
	var query := PhysicsShapeQueryParameters2D.new()
	var circle := CircleShape2D.new()
	circle.radius = OPEN_RADIUS
	query.shape = circle
	query.collision_mask = MapSenses.BARRIER_MASK
	var space := hub.get_world_2d().direct_space_state
	for spot in spots:
		var at: Vector2 = spot.global_position
		query.transform = Transform2D(0.0, at)
		check(hub.is_spawn_spot_open(at) and space.intersect_shape(query, 1).is_empty(), "%s is on open ground" % spot.name)
		for facility in hub.get_facilities():
			check(at.distance_to(facility.global_position) > FACILITY_CLEARANCE, "%s is clear of the %s" % [spot.name, facility.name])
		for exit in hub.get_exits():
			check(at.distance_to(exit.global_position) > EXIT_CLEARANCE, "%s is clear of the exit" % spot.name)
		for start in hub.get_node("Map/StartPositions").get_children():
			check(at.distance_to(start.global_position) > ARRIVAL_CLEARANCE, "%s is clear of where the pilot arrives" % spot.name)


func _test_strolling() -> void:
	var hub := await _open_hub()
	var pilots := hub.pilots
	var stops := {}
	var walked := {}
	var fastest := 0.0
	var shared := false
	var sprinted := false
	var last := {}
	var began := {}
	for mecha in pilots.mechas:
		began[mecha] = mecha.global_position
	var spent := 0.0
	while spent < 120.0:
		await get_tree().physics_frame
		spent += get_physics_process_delta_time()
		var headed := {}
		for mecha in pilots.mechas:
			var to := pilots.get_destination(mecha)
			shared = shared or headed.has(to)
			headed[to] = true
			sprinted = sprinted or mecha.is_sprinting
			if pilots.is_walking(mecha):
				walked[mecha] = true
				fastest = maxf(fastest, mecha.throttle)
			elif walked.has(mecha) and last.get(mecha, false):
				stops[mecha] = stops.get(mecha, 0) + 1
				check(mecha.global_position.distance_to(to) < HubPilots.ARRIVED + 50.0, "%s stops at its spot" % mecha.mecha_name)
			last[mecha] = pilots.is_walking(mecha)
	check_eq(walked.size(), HubPilots.COUNT, "every one of them sets off")
	check(stops.size() >= HubPilots.COUNT / 2, "at least half have stopped somewhere within two minutes (stops: %s)" % [stops.values()])
	for mecha in pilots.mechas:
		check(stops.has(mecha) or mecha.global_position.distance_to(began[mecha]) > ON_ITS_WAY, "%s has got somewhere, or is well on its way" % mecha.mecha_name)
	check(not shared, "no two are headed for the same spot")
	check(fastest <= HubPilots.THROTTLE + 0.001 and not sprinted, "all at a stroll")
	check_eq(pilots.mechas.size(), HubPilots.COUNT, "nobody is lost on the way")


# A pilot sent straight at the player, from `gap` px away, for a while.
# Returns how far (px) the player was moved.
func _walk_into_player(mecha: Mecha, stroll: float) -> float:
	var player = _hub.player
	var at := Vector2(1000, -7000)
	player.global_position = at
	player.velocity = Vector2.ZERO
	mecha.global_position = at + Vector2(450, 0)
	mecha.velocity = Vector2.ZERO
	mecha.stroll_throttle = stroll
	mecha.walk_straight_to(at - Vector2(1500, 0))
	await wait_seconds(5.0)
	return player.global_position.distance_to(at)


func _test_no_shoving() -> void:
	var hub := await _open_hub()
	hub.pilots.set_physics_process(false)
	var mecha: Mecha = hub.pilots.mechas[0]
	var moved := await _walk_into_player(mecha, HubPilots.THROTTLE)
	check(mecha.global_position.distance_to(hub.player.global_position) < 450.0, "(it walked up to the pilot)")
	# Two touching bodies are eased apart, a few px a second at most.
	check(moved < MapSenses.PX_PER_METRE, "the pilot stays where it stands (moved %.0f px)" % moved)
	moved = await _walk_into_player(mecha, 0.0)
	check(moved > MapSenses.PX_PER_METRE * 2.0, "where a scripted walk that is no stroll shoves it aside (%.0f px)" % moved)


func _test_gives_up() -> void:
	var hub := await _open_hub()
	var pilots := hub.pilots
	var mecha: Mecha = pilots.mechas[0]
	await wait_until(func(): return pilots.is_walking(mecha), 10.0)
	var held := mecha.global_position
	var first := pilots.get_destination(mecha)
	var spent := 0.0
	while spent < HubPilots.STUCK_TIME * 2.5 and pilots.get_destination(mecha) == first:
		mecha.global_position = held
		await get_tree().physics_frame
		spent += get_physics_process_delta_time()
	check(pilots.get_destination(mecha) != first, "held in place, it picks another spot")
	check(spent >= HubPilots.STUCK_TIME * 0.9, "but not at once (%.1f s)" % spent)
	check(pilots.is_walking(mecha) and mecha.scripted_destination == pilots.get_destination(mecha), "and walks there")


func _test_exit() -> void:
	var hub := await _open_hub()
	hub.pilots.set_physics_process(false)
	var exit: ExitPoint = hub.get_exits()[0]
	var mecha: Mecha = hub.pilots.mechas[0]
	mecha.stop_walking()
	mecha.global_position = exit.global_position
	var inside := await wait_until(func(): return exit.mechas_inside().has(mecha), 5.0)
	check(inside, "(a pilot is in the exit)")
	check(mecha.get_extract_progress() < 0.0, "it isn't leaving")
	check(not MechOS.is_app_open("deployments"), "and DEP stays closed")
	hub.clear_to_deploy(DeploymentsWindow.SITES[0])
	await wait_frames(3)
	check(not hub.PlayerHUD.hud_alerts.extracting, "nor does it deploy a cleared pilot who isn't there")


func _test_leaving() -> void:
	var hub := await _open_hub()
	var mechas := hub.pilots.mechas.duplicate()
	await _close_hub()
	check(mechas.all(func(mecha): return not is_instance_valid(mecha)), "none is left behind")

	_hub = HUB.instantiate()
	var spots := _hub.get_node("Map/StrollSpots")
	spots.get_parent().remove_child(spots)
	spots.free()
	add_child(_hub)
	await wait_frames(3)
	check(_hub.pilots.mechas.is_empty(), "and a map without spots has no pilots")
