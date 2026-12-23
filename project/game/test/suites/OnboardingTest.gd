extends TestSuite

const ONBOARDING := preload("res://game/onboarding/Onboarding.tscn")
const SALVAGE := preload("res://database/items/salvage/actuator_bundle.tres")
const ORDER: Array[String] = ["RemoteReboot", "DropKit", "GrabKit", "Drive", "TurnToHer", "FindSound", "FindSoundAgain", "Lock", "Shield",
		"Dash", "Sprint", "Trigger", "NothingFires", "LeaveMap", "OneMoreThing", "LowerFlag", "LiveFire", "Reload", "FindTheExit"]
## Keys nobody asks for: none of them may stop a turn from being done. (The
## Flag and the guns are the player's business, and Esc the pause menu's.)
const UNPROMPTED := ["throttle_down", "reload_mode", "lock_mode", "strafe", "free_cursor", "sweep",
		"use_internal", "toggle_illuminator", "quick_chat", "quick_chat", "toggle_inventory", "toggle_inventory"]
const WHEEL_NOTCHES := 12
const CLEAR_OF_THE_PLAYER := 190.0
const CALM_NOISE_QUALITY := 2000.0
const OPENING_FRAMES := 10
const ARENA_COLOUR_SPLIT := 0.026
const STEADY_TIME := 0.3

var _scene = null
var _seen: Array[String] = []
var _flag_alerts := {}
var _gap_when_she_speaks := INF
var _sight_when_she_speaks := 0.0
var _seen_when_she_speaks := false
var _camera_off_player := INF
var _gap_at_the_kit := 0.0
var _hud_when_she_speaks_again := ""
var _ring_before_the_lesson := true
var _ring_at_the_lesson := false
var _camera_on_her_at_the_door := INF
var _in_frame_when_she_leaves := true
var _past_frame_when_she_leaves := INF
var _saw_her_type := false
var _bars_over_her_typing := false
var _saved_skip_intro = null
var _noise_quality_at_start := 0.0
var _colour_split_at_start := 0.0


func _init() -> void:
	slow = true
	time_scale = 1.0
	case_timeout = 200


func run_tests() -> void:
	_saved_skip_intro = Debug.debug_settings.get("skip_intro")
	Debug.debug_settings["skip_intro"] = true

	await _open()
	await case("the player wakes up wrecked and Flagged, and Trobairitz comes", _test_wakes_up)
	await case("the boot screen tells the onboarding's own story", _test_own_boot_screen)
	await case("the screen under the boot isn't smeared or split", _test_boot_screen_readable)
	await case("before her lessons the player can't drive, dash or raise the shield", _test_lessons_first)
	await case("a key pressed standing still isn't a dash", _test_no_dash_standing_still)
	await case("the onboarding plays through in order", _test_plays_through)
	await case("extracting finishes the onboarding and goes to the menu", _test_extract)
	await _close()

	await _open()
	await case("after the boot the screen shows the damage, and the repair clears it", _test_damaged_screen)
	await _close()

	await _open()
	await case("with the Flag already down, nobody says the guns are dead", _test_flag_down_early)
	await _close()

	await _open()
	await case("self destruct leaves for the hub", _test_self_destruct)
	await case("dying in the onboarding loses nothing and goes to the hub", _test_death)
	await _close()

	await _open()
	await case("shooting Trobairitz stops the scene and she fights back", _test_shot_at)
	await case("killing Trobairitz takes her out for good; her kit stays for the player", _test_killed)
	await _close()

	Debug.debug_settings["skip_intro"] = _saved_skip_intro


func _open() -> void:
	PlayerProgress.reset()
	StoryDirector.reset(false)
	TransitionManager.captured.clear()
	_seen = []
	_flag_alerts = {}
	_gap_when_she_speaks = INF
	_sight_when_she_speaks = 0.0
	_seen_when_she_speaks = false
	_camera_off_player = INF
	_gap_at_the_kit = 0.0
	_mashes = false
	_hud_when_she_speaks_again = ""
	_ring_before_the_lesson = true
	_ring_at_the_lesson = false
	_camera_on_her_at_the_door = INF
	_in_frame_when_she_leaves = true
	_past_frame_when_she_leaves = INF
	_saw_her_type = false
	_bars_over_her_typing = false
	MechLog.clear()
	_scene = ONBOARDING.instantiate()
	add_child(_scene)
	_noise_quality_at_start = INF
	_colour_split_at_start = 0.0
	var screen: ShaderMaterial = ShaderEffects.VCREffect.material
	var booting := [true]
	_scene.IntroAnimation.animation_ending.connect(func(): booting[0] = false, CONNECT_ONE_SHOT)
	for i in OPENING_FRAMES:
		await wait_frames(1)
		if not booting[0]:
			break
		_noise_quality_at_start = minf(_noise_quality_at_start, screen.get_shader_parameter("noiseQuality"))
		_colour_split_at_start = maxf(_colour_split_at_start, screen.get_shader_parameter("colorOffsetIntensity"))
	var started := await wait_until(func(): return _stage() != null and _stage().is_playing, 20.0)
	check(started, "the onboarding scene started")
	if started:
		_stage().step_started.connect(_on_step_started)


func _on_step_started(step: StageStep) -> void:
	if not step.only_while_flagged or _scene.player.is_flagged():
		_seen.append(step.name)
	if step.name in ["Trigger", "LowerFlag"]:
		_flag_alerts[step.name] = "FLAG" in _scene.PlayerHUD.hud_alerts.get_current()
	if step.name == "Alone":
		_ring_before_the_lesson = _flag_ring_shown()
	elif step.name == "OneMoreThing":
		_ring_at_the_lesson = _flag_ring_shown()
	if step.name == "Repaired":
		var hud = _scene.PlayerHUD
		_hud_when_she_speaks_again = "booting" if hud.is_booting() else ("dark" if hud.is_dark() else "up")
	var trobairitz = _trobairitz()
	if trobairitz == null:
		return
	var player = _scene.player
	var gap: float = trobairitz.global_position.distance_to(player.global_position)
	if step.name == "FindsThePlayer":
		_gap_when_she_speaks = gap
		_sight_when_she_speaks = player.sight_radius()
		_seen_when_she_speaks = player.can_see_body(trobairitz)
		_camera_off_player = get_viewport().get_camera_2d().get_screen_center_position().distance_to(player.global_position)
	elif step.name == "GrabKit":
		_gap_at_the_kit = gap
	elif step.name == "OutOfSight":
		_camera_on_her_at_the_door = _camera_centre().distance_to(trobairitz.global_position)
	elif step.name == "LeaveMap":
		_in_frame_when_she_leaves = _camera_frame().has_point(trobairitz.global_position)
		var frame := _camera_frame()
		_past_frame_when_she_leaves = frame.position.y - trobairitz.global_position.y


func _flag_ring_shown() -> bool:
	var marker = _scene.player._flag_marker
	return is_instance_valid(marker) and marker.is_visible_in_tree()


func _camera_centre() -> Vector2:
	return get_viewport().get_camera_2d().get_screen_center_position()


func _camera_frame() -> Rect2:
	var cam := get_viewport().get_camera_2d()
	var size: Vector2 = get_viewport().get_visible_rect().size / cam.zoom
	return Rect2(_camera_centre() - size / 2.0, size)


func _close() -> void:
	if is_instance_valid(_scene):
		_scene.queue_free()
		await wait_frames(2)
	_scene = null


func _stage() -> StageDirector:
	if not is_instance_valid(_scene):
		return null
	var stage = _scene.current_stage
	return stage if is_instance_valid(stage) else null


func _trobairitz():
	if not is_instance_valid(_scene):
		return null
	for mecha in _scene.all_mechas:
		if is_instance_valid(mecha) and mecha.mecha_name == Onboarding.TROBAIRITZ:
			return mecha
	return null


var _mashes := false
var _strayed := 0.0


func _play_through(timeout := 90.0, until := "") -> bool:
	var director := _stage()
	var handled: Array = []
	var waited := 0.0
	while is_instance_valid(director) and director.is_playing:
		if waited >= timeout:
			return false
		var step = director.current_step
		if until != "" and step != null and step.name == until:
			return true
		if step is StageSay and not director.get_dialogue().is_revealing():
			step.advance()
		elif step is StageWaitForPlayer and step.is_running() and not step in handled:
			handled.append(step)
			_take_turn(step, director)
		elif step is StageOverlay and is_instance_valid(step._shown) and step._shown._cli.get_typed_text() != "":
			_saw_her_type = true
			_bars_over_her_typing = _bars_over_her_typing or director.get_bars().is_shown()
		await get_tree().process_frame
		waited += get_process_delta_time()
	return true


func _take_turn(turn: StageWaitForPlayer, director: StageDirector) -> void:
	var player = _scene.player
	if _mashes:
		await wait_until(func(): return not player.controls_locked, 2.0)
		await _mash()
	if turn.player_signal == "systems_repaired":
		var kit = director.find_actor("Kit")
		if kit != null:
			kit.interact(player)
	elif turn.travel > 0.0:
		await _drive_up_and_down(turn)
	elif turn.dashes:
		player.dash(Vector2.UP)
	elif turn.sprint_time > 0.0:
		await _hold(["up", "thruster_dash"], turn)
	elif turn.face_actor != "":
		var other: Node2D = director.find_actor(turn.face_actor)
		await _face(turn, func(): return player.global_position.angle_to_point(other.global_position))
	elif turn.fake_sound:
		await _face(turn, func(): return float(turn._sound_wedge.bearing))
	elif turn.lock_on != "":
		player.locked_to = director.find_actor(turn.lock_on)
	elif turn.action != "" or turn.pulls_trigger:
		await _hold([turn.action if turn.action != "" else "arm_weapon_left_shoot"], turn)
	elif turn.flag_down:
		player.lower_flag()
	elif turn.shoots_at != "":
		var wreck: Node2D = director.find_actor(turn.shoots_at)
		player.global_position = wreck.global_position + Vector2(-500, -300)
		_send("arm_weapon_left_shoot", true)
		await _face(turn, func(): return player.global_position.angle_to_point(wreck.global_position))
		_send("arm_weapon_left_shoot", false)
	elif turn.player_signal == "reloading":
		player.get_node("ArmWeaponLeft").reload()


# Taps every key nobody asked for, the wheel all the way down.
func _mash() -> void:
	for action in UNPROMPTED:
		for i in WHEEL_NOTCHES if action == "throttle_down" else 1:
			_send(action, true)
			await wait_frames(1)
			_send(action, false)
			await wait_frames(1)


# Drives against the wall in front, back, and again: a player who never finds
# the way out of the room.
func _drive_up_and_down(turn: StageWaitForPlayer) -> void:
	var from: Vector2 = _scene.player.global_position
	var key := "up"
	for i in 20:
		if not is_instance_valid(turn) or not turn.is_running() or turn._done:
			break
		_send(key, true)
		await wait_seconds(0.6)
		_send(key, false)
		key = "down" if key == "up" else "up"
	_strayed = _scene.player.global_position.distance_to(from)


func _hold(actions: Array, turn: StageWaitForPlayer) -> void:
	for action in actions:
		_send(action, true)
	await wait_until(func(): return not turn.is_running(), 5.0)
	await wait_frames(2)
	for action in actions:
		_send(action, false)


# Keeps the player's SAV on a bearing until the turn is over.
func _face(turn: StageWaitForPlayer, bearing: Callable) -> void:
	for i in 600:
		if not turn.is_running() or turn._done:
			return
		_scene.player.global_rotation = float(bearing.call()) + PI / 2.0
		await get_tree().physics_frame


func _send(action: String, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


func _test_own_boot_screen() -> void:
	var cli: MechCLI = _scene.IntroAnimation.cli
	check_eq(cli._boot.title, "RECOVERY BOOT", "it is the recovery boot, not a deployment's")
	check_eq(cli._boot.sign_off, "", "with no good hunting for anyone")
	check(cli._boot.player_types, "and the player's keys type its commands")


func _test_boot_screen_readable() -> void:
	check(_noise_quality_at_start >= CALM_NOISE_QUALITY, "the screen isn't ramped in from noise (%d)" % _noise_quality_at_start)
	check(_colour_split_at_start <= ARENA_COLOUR_SPLIT, "or split in colour like a damaged screen (%.3f)" % _colour_split_at_start)


func _test_damaged_screen() -> void:
	var screen: ShaderMaterial = ShaderEffects.VCREffect.material
	var torn := await wait_until(func(): return screen.get_shader_parameter("noiseIntensity") > 0.0 \
			and screen.get_shader_parameter("colorOffsetIntensity") > ARENA_COLOUR_SPLIT, 3.0)
	check(torn, "the crippled mech's screen tears and splits (noise %.4f, split %.3f)" % [screen.get_shader_parameter("noiseIntensity"), screen.get_shader_parameter("colorOffsetIntensity")])

	_scene.player.repair_systems()
	var cleared := await wait_until(func(): return screen.get_shader_parameter("noiseIntensity") < 0.0001 \
			and screen.get_shader_parameter("colorOffsetIntensity") <= ARENA_COLOUR_SPLIT + 0.001, 3.0)
	check(cleared, "and settles back once it is repaired (noise %.4f, split %.3f)" % [screen.get_shader_parameter("noiseIntensity"), screen.get_shader_parameter("colorOffsetIntensity")])


func _test_wakes_up() -> void:
	var player = _scene.player
	check(player.is_exposed and player.is_flagged(), "the player is in the emergency state, Flag up")
	check(player.disabled_systems.sensors < 1.0 and player.disabled_systems.shield_regen == 0.0, "with its systems down")
	check(not player.disabled_systems.left_arm_weapon and not player.disabled_systems.right_arm_weapon, "but its weapons up")
	var cargo: Inventory = player.mech_inventory
	check(cargo != PlayerProgress.get_mech_inventory(), "its cargo is a throwaway one, not the saved one")
	check(cargo != null and cargo.is_empty() and cargo.grid_width > 0 and cargo.grid_height > 0, "empty, with room in it")
	check(CombatRecorder.of(player) != null, "what happens to it goes to the combat log")
	check(not MechLog.lines.any(func(line): return line.source == CombatRecorder.SOURCE),
			"but the crippling isn't logged as a fight")
	check(_trobairitz() != null, "Trobairitz is on the map")
	await wait_frames(2)
	var wreck = _scene.Wrecks.get_node_or_null(_scene.PRACTICE_WRECK)
	check(wreck != null and wreck.body.get_heat() == 0.0, "the wreck beside the player is cold, not freshly killed")
	check(_scene.PlayerHUD.is_dark(), "the HUD is dark")
	check(not _flag_ring_shown(), "and the player's Flag ring is kept off the screen")
	check(not _trobairitz().get_node("Debug/StateLabel").visible, "and Trobairitz shows no AI debug label")
	check(_scene.Heatmap.mask_state().on, "the scene keeps the player's view cut to its sight circle")
	check(not StoryDirector.has_flag(Onboarding.DONE_FLAG), "the onboarding isn't done yet")


func _test_lessons_first() -> void:
	var player = _scene.player
	var turn := await _play_through(90.0, "GrabKit")
	var handed := await wait_until(func(): return not player.controls_locked, 5.0)
	check(turn and handed, "the player has a turn, to grab the kit")
	var start: Vector2 = player.global_position

	Input.action_press("right")
	Input.action_press("down")
	await wait_seconds(1.0)
	for pressed in [true, false]:
		var dash := InputEventAction.new()
		dash.action = "thruster_dash"
		dash.pressed = pressed
		Input.parse_input_event(dash)
		await wait_frames(2)
	Input.action_release("right")
	Input.action_release("down")
	var shield := InputEventAction.new()
	shield.action = "shield"
	shield.pressed = true
	Input.parse_input_event(shield)
	await wait_frames(2)
	shield.pressed = false
	Input.parse_input_event(shield)

	for i in WHEEL_NOTCHES:
		_send("throttle_down", true)
		_send("throttle_down", false)
	await wait_frames(2)
	check_eq(player.throttle, 1.0, "the wheel doesn't take the throttle away before it can drive")

	check(player.global_position.distance_to(start) < 5.0, "neither driving nor dashing moved it (%d px)" % roundi(player.global_position.distance_to(start)))
	check(not player.shield_wanted, "and the shield stayed down")


func _test_no_dash_standing_still() -> void:
	var turn := await _play_through(90.0, "Dash")
	await wait_until(func(): return not _scene.player.controls_locked, 5.0)
	check(turn, "(her lesson on dashing came)")
	_send("thruster_dash", true)
	await wait_frames(2)
	_send("thruster_dash", false)
	await wait_seconds(STEADY_TIME)
	check_eq(_stage().current_step.name, &"Dash", "the lesson is still on")


func _test_flag_down_early() -> void:
	var turn := await _play_through(120.0, "Trigger")
	check(turn, "(it got to the guns)")
	_scene.player.lower_flag()
	await wait_until(func(): return not _scene.player.is_flagged(), Mecha.FLAG_LOWER_TIME + 2.0)
	var finished := await _play_through(120.0)
	check(finished, "the scene ran to its end")
	check(not "NothingFires" in _seen, "she doesn't wonder why nothing fired")
	check(not "OneMoreThing" in _seen, "or come back to it")


func _test_plays_through() -> void:
	_mashes = true
	var finished := await _play_through(150.0)
	check(finished, "the scene ran to its end, whatever else was pressed")
	check(_strayed < 600.0, "without the player leaving the room to learn to drive (%d px from where it woke)" % roundi(_strayed))

	var player = _scene.player
	var order := _seen.filter(func(step_name): return step_name in ORDER)
	check_eq(order, ORDER, "the reboot, the kit, the diagnostic, her leaving, the Flag, the guns and the way out came in that order")
	check(_gap_when_she_speaks < _sight_when_she_speaks, "Trobairitz walked into the player's sight before speaking (gap %d of %d)" % [roundi(minf(_gap_when_she_speaks, 99999.0)), roundi(_sight_when_she_speaks)])
	check(_seen_when_she_speaks, "where the player sees her")
	check(_gap_at_the_kit > CLEAR_OF_THE_PLAYER, "and she stopped clear of the player (gap %d)" % roundi(_gap_at_the_kit))
	check(_camera_off_player < 100.0, "with the camera on the player (%d off)" % roundi(minf(_camera_off_player, 99999.0)))
	check(_saw_her_type and not _bars_over_her_typing, "the cinema bars were out of the way of her remote session, whose commands are typed at the bottom")
	check(not player.is_exposed, "the kit repaired the player")
	check_eq(_hud_when_she_speaks_again, "up", "and the HUD booted in the player's turn, before she spoke again")
	check_eq(_flag_alerts.get("Trigger"), false, "the HUD doesn't give away why the guns are dead")
	check_eq(_flag_alerts.get("LowerFlag"), true, "until she has told")
	check(not _ring_before_the_lesson and _ring_at_the_lesson, "the Flag ring showed only once she came to the Flag")
	check(not player.is_flagged(), "the player lowered the Flag")
	check(not player.is_shielding and not player.is_sprinting, "the shield and dash held through a lesson's end were let go")
	check(_trobairitz() == null, "Trobairitz left the map")
	check(_camera_on_her_at_the_door < 200.0, "the camera followed her to the door (%d off)" % roundi(minf(_camera_on_her_at_the_door, 99999.0)))
	check(not _in_frame_when_she_leaves, "and she walked out of its frame before she went")
	check(_past_frame_when_she_leaves < 400.0, "going as soon as she was out of it (%d past the edge)" % roundi(minf(_past_frame_when_she_leaves, 99999.0)))
	check(not player.controls_locked, "the player has control")
	var mission = MissionManager.current_mission
	check(mission != null and mission.objectives.any(func(o): return o.type == "extract"), "the goal now is to extract")


func _test_extract() -> void:
	var player = _scene.player
	var saved_before: int = PlayerProgress.get_mech_inventory().get_stacks().size()
	check(player.mech_inventory.add_item(SALVAGE, 1), "(something taken in the onboarding is carried out)")
	player.emit_signal("mecha_extracted", player)
	var left := await wait_until(func(): return TransitionManager.captured.has(Home.SCENE_PATH), 10.0)

	check(left, "extracting goes to the hub")
	check(StoryDirector.has_flag(Onboarding.DONE_FLAG), "and the onboarding is done")
	check(not PlayerProgress.is_in_expedition(), "it was never an expedition")
	check_eq(PlayerProgress.get_mech_inventory().get_stacks().size(), saved_before, "and nothing from it reaches the saved cargo")


func _test_self_destruct() -> void:
	TransitionManager.captured.clear()
	_scene.PauseMenu.toggle_pause()
	_scene.PauseMenu._on_Quit_pressed()
	check_eq(TransitionManager.captured, [Onboarding.MENU_PATH], "straight to the hub")
	check(not StoryDirector.get_flag(Onboarding.DONE_FLAG, false), "the onboarding still to do")
	_scene.PauseMenu.toggle_pause()


func _test_death() -> void:
	TransitionManager.captured.clear()
	var design: Dictionary = PlayerProgress.get_current_mecha().duplicate()
	_scene.player.die({"name": "Test"}, "test")
	var left := await wait_until(func(): return not TransitionManager.captured.is_empty(), 15.0)

	check(left, "dying leaves the onboarding")
	check_eq(TransitionManager.captured, [Onboarding.MENU_PATH], "for the hub")
	check_eq(PlayerProgress.get_current_mecha(), design, "the mecha was not lost")
	check(not PlayerProgress.has_loss_report(), "nothing was reported lost")
	check(not StoryDirector.has_flag(Onboarding.DONE_FLAG), "the onboarding is still to do")



func _test_shot_at() -> void:
	var player = _scene.player
	var trobairitz = _trobairitz()
	var turn := await _play_through(90.0, "GrabKit")
	check(turn and not player.controls_locked, "the player has a turn, and control")
	player.lower_flag()
	var down := await wait_until(func(): return not player.is_flagged(), Mecha.FLAG_LOWER_TIME + 2.0)
	check(down, "the player lowered the Flag to shoot")

	EntityAttack.hit_through(player, trobairitz, 1)
	trobairitz.add_hostility(player, 1.0)
	var stopped := await wait_until(func(): return _stage() == null, 10.0)

	check(stopped, "the scene stopped")
	check(not trobairitz.scripted and not trobairitz.paused, "she is her own pilot again")
	check(not _scene.player.controls_locked, "the player has control")
	check(not _scene.player.hides_flag_marker, "its Flag ring is no longer kept hidden")
	check(not _scene.player.is_withheld("move") and not _scene.player.is_withheld("shield"), "all of it, lessons or not")
	var fights := await wait_until(func(): return is_same(trobairitz.valid_target, _scene.player), 10.0)
	check(fights, "she turns on the player")


func _test_killed() -> void:
	var trobairitz = _trobairitz()
	trobairitz.die({"name": "Player"}, "test")
	var gone := await wait_until(func(): return _trobairitz() == null, 10.0)

	check(gone, "she died")
	check(StoryDirector.has_flag(Onboarding.TROBAIRITZ_DEAD), "she is marked dead for good")
	var kits: Array = _scene.get_children().filter(func(n): return n is RepairKit)
	check_eq(kits.size(), 1, "the repair kit she dropped is still there for the player")
