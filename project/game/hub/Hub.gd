class_name Hub
extends "res://game/expedition/Expedition.gd"

## The hub: the pilot's home in the Continental African Republic, and the
## game's main menu. The game boots into it (Intro), and every other mode
## returns to it (Home.go). The pilot walks its map in the mecha it would
## deploy in; nothing is at stake here, the weapons are safe, and nobody
## else is on the map yet. People live here: the buildings are whole and
## closed (BuildingField.solid on the map), and the pilot stays outside.
##
## What the main menu did is done from Mech OS, whose home tiles are on the
## sidebar here (MechOS.set_home_apps), and at the map's facilities
## (HubFacility, by the buildings on the strip), which open the same things:
##   hangar       EQP: refit the mecha where it stands (see The Hangar)
##   stash        STS: the stash, with the mech cargo beside it
##   materials    MAT          fabricator   FAB
##   facilities   FAC          net          NET, the browser
##   deployments  DEP          simulator    SIM, the other modes
## Recycling and selling work here as in the Hangar.
##
## Deploying: DEP's button clears the pilot for a site (MechOS.deploy_handler,
## cleared_site) and does not launch it. The expedition starts when the mecha
## then stands in the exit on the north road, where that road meets the edge
## of the map, for as long as an extraction takes. Without a clearance the
## exit takes nobody: it opens DEP instead.
##
## The scene is an Expedition without its director running: the same map
## systems, player, HUD and pause menu. Its ExpeditionDirector node is there
## because Expedition.gd looks it up; nothing starts it.

const FUNCTIONS := ["hangar", "stash", "materials", "fabricator", "facilities", "net", "deployments", "simulator"]
## The refit (open_hangar): how far the camera is zoomed in on the
## mecha, how slowly it walks to the Hangar's box (the share of its throttle),
## how near (px) the box's centre counts as there, and how long (s) it may
## take before it is put there.
const REFIT_ZOOM := Vector2(1.5, 1.5)
const DOCK_THROTTLE := 0.3
const DOCK_ARRIVED := 14.0
const DOCK_TIMEOUT := 8.0
## Past the timeout the mecha is slid the rest of the way at this speed (px/s).
const DOCK_SLIDE_SPEED := 260.0
const PAN_BACK_TIME := 1.5
const REFIT_OFF := 0
const REFIT_DOCKING := 1
const REFIT_OPEN := 2
const DEPLOYING := "DEPLOYING"
const DEPLOYMENT_CANCELLED := "DEPLOYMENT CANCELLED"
const NO_DEPLOYMENT := "NO DEPLOYMENT SELECTED"

var _notice_layer: CanvasLayer = null
# The refit: its stage (REFIT_*), where the mecha is walking to and for how
# long, and the throttle it had before.
var _refit := REFIT_OFF
var _dock_target := Vector2.ZERO
var _dock_time := 0.0
var _throttle_before := 1.0
# The camera's pan before the refit, and how long (s) it is still held there
# after it while the zoom eases back.
var _pan_before := Vector2.ZERO
var _pan_hold := 0.0


func _ready() -> void:
	FrameSpikeDetector.mark("scene_load:Hub")
	if Debug.get_setting("window"):
		Debug.window_debug_mode()
	randomize()
	ShaderEffects.reset_shader_effect("arena")
	ShaderEffects.play_transition(0.0, 5000.0, 2.0)
	_setup_sight_lighting()
	_setup_exits()
	_setup_triggers()
	_setup_wrecks()
	_setup_entities()
	_remove_salvage()
	_add_player()
	_preload_map()
	_setup_heatmap()
	_make_home()
	# No boot sequence on the way home: the cover fades straight out.
	IntroAnimation.stop_animation()
	_setup_test_contact()
	_show_loss_notice()


# Nothing in the hub is salvage: the field goes before it gives anything
# (the wrecked cars on the map, a car broken here).
func _remove_salvage() -> void:
	var field := SalvageField.find(self)
	if field != null:
		field.get_parent().remove_child(field)
		field.queue_free()


# The pilot arrives at the start position Home.go named (by the Hangar, on
# the road in), or the map's first one.
func _player_start_position() -> Vector2:
	var at := Home.arrive_at
	Home.arrive_at = ""
	if at != "" and has_node("Map/StartPositions/" + at):
		return get_node("Map/StartPositions/" + at).global_position
	return super()


func _make_home() -> void:
	MechOS.set_equipment_customizable(false)
	MechOS.recycling_enabled = true
	MechOS.home_field = true
	MechOS.set_home_apps(true)
	MechOS.app_openers["equipment"] = open_hangar
	MechOS.deploy_handler = _on_deploy_chosen
	MechOS.cleared_site = {}
	PauseMenu.quits_game = true
	player.withhold(player.ABILITY_FIRE)
	PlayerHUD.set_extract_words(DEPLOYING, DEPLOYMENT_CANCELLED)
	# The road out is only pointed to once the pilot is cleared to deploy.
	PlayerHUD.setup_exit_marker([])
	for facility in get_facilities():
		if not facility.used.is_connected(_on_facility_used):
			facility.used.connect(_on_facility_used)
	# Home: pilot.net pays the gigs completed since the last visit.
	PilotNet.pay_completed()
	if HangarScreen.open_net_url != "":
		var url := HangarScreen.open_net_url
		HangarScreen.open_net_url = ""
		MechOS.open_net(url)


func _exit_tree() -> void:
	_save_progress()
	_set_desk(false)
	MechOS.set_home_apps(false)
	MechOS.home_field = false
	_refit = REFIT_OFF
	MechOS.recycling_enabled = false
	MechOS.app_openers.erase("equipment")
	MechOS.deploy_handler = Callable()
	MechOS.cleared_site = {}
	super._exit_tree()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		# A stack still being dragged goes back where it came from first.
		MechOS.drag_manager.cancel_drag()
		_save_progress()


# The stash and the cargo change in place here (dragging, selling,
# recycling): they are the objects PlayerProgress saves.
func _save_progress() -> void:
	if is_instance_valid(player) and player.mech_inventory != null:
		PlayerProgress.set_mech_inventory(player.mech_inventory)
	FileManager.save_game()


# ---- The desk ----

# While a Mech OS window is open here (a facility's, or one from the
# sidebar), the pilot is at the desk: the windows stay up and the pointer is
# free without the free-cursor key, until they are closed (ESC closes them
# all). The loot pair and the cargo alone (FieldMode.PINNED_APPS) don't
# count, as in the field.
func _process(dt: float) -> void:
	super(dt)
	var wants := false
	for app_id in MechOS.open_windows:
		if not app_id in FieldMode.PINNED_APPS:
			wants = true
			break
	if wants != MechOS.desk_open:
		_set_desk(wants)
	elif wants and not MouseManager.pointer_forced and not PauseMenu.is_paused():
		MouseManager.force_pointer(true)
	if _pan_hold > 0.0:
		_pan_hold -= dt
		if _pan_hold <= 0.0 and _refit == REFIT_OFF and is_instance_valid(player):
			player.held_pan = null
	# The refit lasts as long as its equipment window.
	if _refit == REFIT_OPEN and not MechOS.is_app_open("equipment"):
		_close_refit()


func _set_desk(on: bool) -> void:
	if MechOS.desk_open == on:
		return
	MechOS.desk_open = on
	if not PauseMenu.is_paused() and (_notice_layer == null or _notice_layer.get_child_count() == 0):
		MouseManager.force_pointer(on)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("escape") and _refit == REFIT_DOCKING:
		_end_refit()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("escape") and MechOS.desk_open and not MechOS.context_menu.is_open():
		MechOS.close_all()
		get_viewport().set_input_as_handled()
		return
	super(event)


# ---- Facilities ----

func get_facilities() -> Array:
	return get_tree().get_nodes_in_group("hub_facility")


## The facility that opens `function`, or null.
func get_facility(function: String) -> HubFacility:
	for facility in get_facilities():
		if facility.function == function:
			return facility
	return null


func _on_facility_used(facility: HubFacility) -> void:
	use_function(facility.function)


## Opens one of FUNCTIONS, as its facility and its Mech OS tile do.
func use_function(function: String) -> void:
	match function:
		"hangar":
			open_hangar()
		"stash":
			MechOS.open_stash()
		"net":
			MechOS.open_net()
		"materials", "fabricator", "facilities", "deployments", "simulator":
			MechOS.open_app(function)
		_:
			push_warning("Hub: no function '%s'" % function)


# ---- The Hangar ----

# The refit happens on the map, on the pilot's own mecha: its controls lock,
# the camera zooms in on it (Player.held_zoom, held_pan, with the mecha in
# the gap the windows leave), and EQP opens with the parts free to swap,
# beside MECH CARGO and STASH. Every swap is handed to PlayerProgress as it
# is made. Closing EQP (or ESC) ends it; with a required part missing it
# does not end, since a mecha without one can't be piloted.
#
# Started within reach of the Hangar (its facility, or the EQP tile there),
# the mecha first walks itself slowly to the middle of the Hangar's box;
# from anywhere else it is refitted where it stands.

func is_refitting() -> bool:
	return _refit != REFIT_OFF


func open_hangar() -> void:
	if _refit != REFIT_OFF or not is_instance_valid(player):
		return
	AudioManager.play_sfx("confirm")
	MechOS.close_all()
	player.lock_controls()
	if _pan_hold <= 0.0:
		_pan_before = player.get_cam().pan_offset
	_pan_hold = 0.0
	player.held_zoom = REFIT_ZOOM
	player.held_pan = _refit_pan()
	var hangar := get_facility("hangar")
	if hangar != null:
		hangar.is_open = true
	if hangar != null and player.interactables_in_range.has(hangar):
		_refit = REFIT_DOCKING
		_dock_target = hangar.global_position
		_dock_time = 0.0
		_throttle_before = player.throttle
		player.throttle = DOCK_THROTTLE
		PlayerHUD.show_notice("DOCKING", DOCK_TIMEOUT)
	else:
		_open_refit()


# The mecha walks itself to the Hangar's box (Player.scripted_move, which
# is a direction on the map or one relative to the mecha, by its chassis); a
# chassis that steers like a tank, or one that has not made it in
# DOCK_TIMEOUT, is slid there.
func _physics_process(dt: float) -> void:
	if _refit != REFIT_DOCKING or not is_instance_valid(player):
		return
	_dock_time += dt
	var to_box: Vector2 = _dock_target - player.global_position
	if to_box.length() <= DOCK_ARRIVED:
		_docked()
		return
	if player.movement_type == "tank" or _dock_time > DOCK_TIMEOUT:
		player.scripted_move = Vector2.ZERO
		player.global_position = player.global_position.move_toward(_dock_target, DOCK_SLIDE_SPEED * dt)
	elif player.movement_type == "relative":
		player.scripted_move = to_box.normalized().rotated(-player.global_rotation)
	else:
		player.scripted_move = to_box.normalized()


func _docked() -> void:
	player.scripted_move = Vector2.ZERO
	player.velocity = Vector2.ZERO
	player.throttle = _throttle_before
	PlayerHUD.show_notice("", 0.0)
	_open_refit()


func _open_refit() -> void:
	_refit = REFIT_OPEN
	MechOS.set_equipment_customizable(true)
	var equipment = MechOS.open_equipment(player)
	if equipment != null and not equipment.parts_changed.is_connected(_sync_design):
		equipment.parts_changed.connect(_sync_design)
	if not player.cargo_overflow.is_connected(_on_cargo_overflow):
		player.cargo_overflow.connect(_on_cargo_overflow)
	var cargo = MechOS.open_inventory("mech_cargo", player.mech_inventory, "MECH CARGO")
	var stash = MechOS.open_inventory("stash", PlayerProgress.get_stash_inventory(), "STASH")
	_lay_out_refit(equipment, cargo, stash)


# The Hangar screen's columns (HangarScreen.lay_out_columns), with the cargo
# at the foot of the middle one: the mecha shows in the gap above it.
func _lay_out_refit(equipment, cargo, stash) -> void:
	await get_tree().process_frame
	if not is_inside_tree() or _refit != REFIT_OPEN:
		return
	var windows := [equipment, cargo, stash]
	var mins := []
	for window in windows:
		mins.append(0.0 if not is_instance_valid(window) else maxf(window.min_size.x, window.get_combined_minimum_size().x))
	var columns := HangarScreen.lay_out_columns([HangarScreen.EQUIPMENT_SIZE.x, HangarScreen.CARGO_SIZE.x, 0.0], mins)
	var heights := [HangarScreen.EQUIPMENT_SIZE.y, HangarScreen.CARGO_SIZE.y, HangarScreen.STASH_HEIGHT]
	for i in windows.size():
		var window: MechWindow = windows[i]
		if not is_instance_valid(window):
			continue
		window.size = Vector2(columns[i].y, heights[i]).max(window.get_combined_minimum_size())
		var top := HangarScreen.LAYOUT_TOP
		if i == 1:
			top += HangarScreen.EQUIPMENT_SIZE.y - window.size.y
		window.position = Vector2(columns[i].x, top)
	player.held_pan = _refit_pan(columns[1].x + columns[1].y * 0.5)


## The camera pan (world px) that shows the mecha in the middle of the gap
## above the cargo window, whose centre is `view_x` across the screen.
func _refit_pan(view_x := -1.0) -> Vector2:
	var screen := get_viewport().get_visible_rect().size
	if view_x < 0.0:
		view_x = HangarScreen.LAYOUT_LEFT + HangarScreen.EQUIPMENT_SIZE.x + HangarScreen.LAYOUT_GAP + HangarScreen.CARGO_SIZE.x * 0.5
	var gap_height: float = HangarScreen.EQUIPMENT_SIZE.y - HangarScreen.CARGO_SIZE.y - HangarScreen.LAYOUT_GAP
	var view_at := Vector2(view_x, HangarScreen.LAYOUT_TOP + gap_height * 0.5)
	return (screen * 0.5 - view_at) / REFIT_ZOOM


# Without saving: the next save, whatever triggers it, includes the design.
func _sync_design() -> void:
	PlayerProgress.set_current_grades(player.part_grades)
	PlayerProgress.set_current_mecha(player.get_design_data(), false)


# What a smaller core's cargo can't hold goes to the stash.
func _on_cargo_overflow(stacks: Array) -> void:
	var stash := PlayerProgress.get_stash_inventory()
	for stack in stacks:
		if not stash.add_stack_anywhere(stack):
			push_warning("Hub: no room in the stash for an item pushed out of the cargo; it was lost.")
	MechOS.refresh_inventory_windows()


# EQP has closed. A mecha missing a required part stays in the refit, with
# its windows back up.
func _close_refit() -> void:
	var missing := PlayerProgress.missing_parts(player.get_design_data())
	if not missing.is_empty():
		var parts := PlayerProgress.describe_missing_parts(missing)
		PlayerHUD.show_notice("! CAN'T LEAVE · NO %s EQUIPPED" % parts)
		MechLog.write("HGR", "Can't leave: no %s equipped" % parts.to_lower(), MechLog.Kind.SYSTEM, true)
		AudioManager.play_sfx("back")
		_open_refit()
		return
	_end_refit()


func _end_refit() -> void:
	var was_open := _refit == REFIT_OPEN
	_refit = REFIT_OFF
	if not is_instance_valid(player):
		return
	if was_open:
		_sync_design()
		_save_progress()
		MechOS.drag_manager.cancel_drag()
		for app_id in ["equipment", "mech_cargo", "stash"]:
			MechOS.close_app(app_id)
		PlayerHUD.refresh_build()
		_setup_heatmap()
	else:
		player.throttle = _throttle_before
		PlayerHUD.show_notice("", 0.0)
	MechOS.set_equipment_customizable(false)
	var hangar := get_facility("hangar")
	if hangar != null:
		hangar.is_open = false
	player.scripted_move = Vector2.ZERO
	player.held_zoom = null
	player.held_pan = _pan_before
	_pan_hold = PAN_BACK_TIME
	player.unlock_controls()


# ---- Deploying ----

func get_cleared_site() -> Dictionary:
	return MechOS.cleared_site


func get_exits() -> Array:
	return get_tree().get_nodes_in_group("exit_point")


# DEP's button: a site clears the pilot for it, {} stands the deployment down.
func _on_deploy_chosen(site: Dictionary) -> void:
	if site.is_empty():
		stand_down()
	else:
		clear_to_deploy(site)


## Clears the pilot to deploy to `site` (a DeploymentsWindow.SITES entry with
## a scene): the HUD points to the road out, and standing in the exit there
## deploys.
func clear_to_deploy(site: Dictionary) -> void:
	if not site.has("scene"):
		return
	MechOS.cleared_site = site
	MechLog.write("DEP", "Cleared for %s: take the north road out" % str(site.name).capitalize())
	PlayerHUD.setup_exit_marker(get_exits())
	PlayerHUD.show_notice("CLEARED FOR %s · TAKE THE NORTH ROAD" % str(site.name).to_upper())
	if not is_instance_valid(player):
		return
	for exit in get_exits():
		if exit.has_method("mechas_inside") and exit.mechas_inside().has(player):
			_on_exit_mecha_extracting(player)
			break


func stand_down() -> void:
	if MechOS.cleared_site.is_empty():
		return
	MechLog.write("DEP", "Deployment stood down")
	MechOS.cleared_site = {}
	PlayerHUD.setup_exit_marker([])
	if is_instance_valid(player):
		player.cancel_extract()
	_set_hud_extracting(false)


# The exit takes the pilot only once cleared; until then it opens DEP.
func _on_exit_mecha_extracting(extracting_mech) -> void:
	if extracting_mech == player and MechOS.cleared_site.is_empty():
		PlayerHUD.show_notice(NO_DEPLOYMENT)
		MechOS.open_app("deployments")
		return
	super(extracting_mech)


# The mecha has left by the road: the expedition it was cleared for starts.
func _on_player_extracted(_mecha) -> void:
	var site := MechOS.cleared_site
	if not site.has("scene"):
		return
	_save_progress()
	MechLog.write("DEP", "Deploying to %s" % str(site.name).capitalize())
	AudioManager.stop_bgm()
	MechOS.close_all()
	TransitionManager.transition_to(site.scene, "Launching Expedition...")


# ---- What can't be lost here ----

func _on_player_destroyed() -> String:
	return ""


func _show_death_screen(_game_over_text: String) -> void:
	Home.go("Rebooting System...", Home.ARRIVE_HANGAR)


# ---- Notices ----

# An expedition lost without a debrief (quit from pause, game closed or
# crashed mid-run) is reported here, once.
func _show_loss_notice() -> void:
	if not PlayerProgress.has_loss_report():
		return
	var report := PlayerProgress.take_loss_report()
	var title := "EXPEDITION ABANDONED" if report.get("reason") == PlayerProgress.LOSS_ABANDONED else "EXPEDITION LOST"
	show_notice_panel("LossNotice", title, PlayerProgress.format_loss_report(report))


## A centred panel over the HUD with a title, a message and an Acknowledge
## button. One per name at a time.
func show_notice_panel(node_name: String, title_text: String, body_text: String) -> void:
	if _notice_layer == null:
		_notice_layer = CanvasLayer.new()
		_notice_layer.name = "Notices"
		_notice_layer.layer = 20
		add_child(_notice_layer)
	if _notice_layer.has_node(node_name):
		return
	var panel := PanelContainer.new()
	panel.name = node_name
	panel.theme = preload("res://game/ui/HUDFont.tres")
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.92)
	style.set_border_width_all(2)
	style.border_color = Color(1, 1, 1, 1)
	style.set_content_margin_all(32)
	panel.add_theme_stylebox_override("panel", style)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 24)
	panel.add_child(box)

	var title := Label.new()
	title.text = title_text
	box.add_child(title)

	var body := Label.new()
	body.text = body_text
	body.add_theme_font_size_override("font_size", 28)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size.x = 900
	box.add_child(body)

	var ok := Button.new()
	ok.text = "Acknowledge"
	ok.size_flags_horizontal = Control.SIZE_SHRINK_END
	ok.pressed.connect(func():
		AudioManager.play_sfx("confirm")
		MouseManager.force_pointer(false)
		panel.queue_free())
	box.add_child(ok)

	_notice_layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	MouseManager.force_pointer(true)
	AudioManager.play_sfx("back")


# A contact with a contract, for testing missions by hand (F7 prints the
# story state). Messenger is an autoload, so it is made once.
func _setup_test_contact() -> void:
	if Messenger.has_contact("Lady Volk"):
		return
	var contact = ContactData.new()
	contact.name = "Lady Volk"
	contact.add_message("Hey. I have a job for you.")
	contact.add_message("Three targets. Extract alive.")

	var mission = MissionData.new()
	mission.mission_name = "Lady Volk Contract"
	mission.add_objective("kill", "Eliminate 3 targets", 3)
	mission.add_objective("extract", "Extract from arena", 1)
	mission.story_effects = {"flags": {"test_volk_contract_done": true}}

	# Only offered once the contract has been completed. It's both a follow-up
	# to "I'm in." (picking a reply replaces the pending ones) and a top-level
	# reply (for after a restart, when the contact is rebuilt).
	var more_work := {
		"text": "Got any more work?",
		"next_replies": [],
		"requires": {"flags": {"test_volk_contract_done": true}},
	}
	contact.add_reply_option("I'm in.", [more_work], mission,
			{"flags": {"test_volk_contract_accepted": true}})
	contact.add_reply_option("Not interested.")
	contact.pending_replies.append(more_work)
	Messenger.add_contact(contact)
