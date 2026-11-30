extends TestSuite

# ExitAreasTest: the expedition map's exits (ExitPoint), on the real
# Expedition scene and the Helwan map.
#   - an exit is an area with nothing drawn in the world, lying against an
#     edge of the play area, on open ground
#   - the HUD puts a white bracket box round one that is on screen
#   - standing in one extracts

const EXPEDITION := preload("res://game/expedition/Expedition.tscn")

var _scene = null
var _saved_skip_intro = null


func _init() -> void:
	slow = true
	time_scale = 2.0


func run_tests() -> void:
	_saved_skip_intro = Debug.debug_settings.get("skip_intro")
	Debug.debug_settings["skip_intro"] = true
	PlayerProgress.reset()
	TransitionManager.captured.clear()
	_scene = EXPEDITION.instantiate()
	add_child(_scene)
	await wait_until(func(): return is_instance_valid(_scene.player) and not _scene.mechas_blocked, 20.0)
	_scene.ExpeditionDirector.set_process(false)

	await case("the exits lie against the edges of the play area", _test_places)
	await case("an exit on screen has a white bracket", _test_bracket)
	await case("standing in an exit extracts", _test_extracts)

	_scene.queue_free()
	await wait_frames(2)
	Debug.debug_settings["skip_intro"] = _saved_skip_intro


func _exits() -> Array:
	return _scene.get_node("Map").get_exits()


# The direction from an exit into the map.
func _inward(exit: ExitPoint, play: Rect2) -> Vector2:
	var rect := Rect2(exit.global_position - exit.size * 0.5, exit.size)
	if is_equal_approx(rect.position.y, play.position.y):
		return Vector2.DOWN
	if is_equal_approx(rect.end.y, play.end.y):
		return Vector2.UP
	if is_equal_approx(rect.position.x, play.position.x):
		return Vector2.RIGHT
	if is_equal_approx(rect.end.x, play.end.x):
		return Vector2.LEFT
	return Vector2.ZERO


func _move_player(to: Vector2) -> void:
	_scene.player.global_position = to
	_scene.player.velocity = Vector2.ZERO
	for _i in 4:
		await get_tree().physics_frame


func _test_places() -> void:
	var bounds := MapBounds.find(_scene)
	var play := bounds.global_play_rect()
	var buildings := BuildingField.find(_scene)
	check_eq(_exits().size(), 4, "Helwan has four exits")
	for exit in _exits():
		if not check(exit is ExitPoint, "%s is an ExitPoint" % exit.name):
			continue
		check(exit.is_in_group("exit_point"), "%s is in the exit group" % exit.name)
		check(exit.find_children("*", "Sprite2D", true, false).is_empty(), "%s draws nothing in the world" % exit.name)
		var rect := Rect2(exit.global_position - exit.size * 0.5, exit.size)
		check(play.encloses(rect), "%s is inside the play area" % exit.name)
		check(_inward(exit, play) != Vector2.ZERO, "%s has a side on the play area's edge" % exit.name)
		check(buildings.building_at(exit.global_position) < 0, "%s is not under a roof" % exit.name)
		check(not is_inf(buildings.route_cost_at(exit.global_position)), "%s can be walked to" % exit.name)


func _test_bracket() -> void:
	var play := MapBounds.find(_scene).global_play_rect()
	var markers: HudMarkers = _scene.PlayerHUD.hud_markers
	var exit: ExitPoint = _scene.get_node("Map/Exits/Exit_N")
	check(markers.mark_of(exit).is_empty(), "an exit far away has no bracket")
	await _move_player(exit.global_position + _inward(exit, play) * 600.0)
	var shown := await wait_until(func(): return not markers.mark_of(exit).is_empty(), 10.0)
	check(shown, "an exit on screen has one")
	var mark := markers.mark_of(exit)
	check_eq(mark.get("color"), &"g6", "a white one")
	check_eq(mark.get("text"), "EXTRACT", "named EXTRACT")
	check(mark.get("arrow") == false, "a bracket, not an arrow")


func _test_extracts() -> void:
	var exit: ExitPoint = _scene.get_node("Map/Exits/Exit_N")
	await _move_player(exit.global_position)
	await wait_frames(2)
	check(exit.mechas_inside().has(_scene.player), "the player is in the area")
	check(_scene.player.get_extract_progress() >= 0.0, "and the extraction has started")
	check(_scene.PlayerHUD.hud_alerts.extracting, "shown on the HUD")
	await _move_player(exit.global_position + Vector2(0, 1500))
	await wait_frames(2)
	check_eq(_scene.player.get_extract_progress(), -1.0, "leaving the area stops it")
