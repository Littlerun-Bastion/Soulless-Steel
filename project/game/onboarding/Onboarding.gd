class_name Onboarding
extends "res://game/expedition/Expedition.gd"

const SCENE_PATH := "res://game/onboarding/Onboarding.tscn"
const MENU_PATH := Home.SCENE_PATH
const STAGE := "onboarding"
const DONE_FLAG := "onboarding_done"
const TROBAIRITZ := "Trobairitz"
const TROBAIRITZ_DEAD := "trobairitz_dead"
const MECHA := preload("res://game/mecha/Mecha.tscn")
## The wreck the player tries its guns on; the scene finds it by this name.
const PRACTICE_WRECK := "PracticeWreck"
const CALM_NOISE_QUALITY := 5000.0

## Whether the player's key presses type the commands of the first boot. Left
## alone, and with this off, they type themselves.
@export var player_types_commands := true

@onready var TrobairitzStart: Marker2D = $TrobairitzStart
@onready var WreckSpot: Marker2D = $WreckSpot

var trobairitz: Mecha = null


static func is_due() -> bool:
	return StoryDirector.get_flag(DONE_FLAG, true) == false


func _ready() -> void:
	FrameSpikeDetector.mark("scene_load:Onboarding")
	ShaderEffects.reset_shader_effect("arena")
	ShaderEffects.play_transition(CALM_NOISE_QUALITY, CALM_NOISE_QUALITY, 5.0)
	_setup_sight_lighting()
	_setup_exits()
	_setup_triggers()
	_setup_wrecks()
	_setup_entities()
	_add_player()
	player.keeps_view_in_scenes = true
	PlayerHUD.go_dark()
	player.systems_repaired.connect(PlayerHUD.boot)
	_setup_heatmap()
	player.hides_flag_marker = true
	player.cripple_systems()
	# Only now: the crippling is the boot screen's story, not the combat log's.
	_start_combat_log()
	_add_trobairitz()
	_add_practice_wreck()
	IntroAnimation.play_boot(_boot())
	await _prewarm_fx()
	set_mechas_block_status(true)
	IntroAnimation.release()
	if Debug.get_setting("skip_intro"):
		await get_tree().create_timer(.01).timeout
		IntroAnimation.stop_animation()


func _boot() -> Dictionary:
	var to_her: Vector2 = TrobairitzStart.global_position - player.global_position
	var bearing := posmod(roundi(rad_to_deg(to_her.angle()) + 90.0), 360)
	return CLIBoots.recovery(player, bearing, player_types_commands)


## A throwaway cargo, empty, sized when the mecha is set up: the onboarding
## risks nothing, so nothing taken in it (Trobairitz's wreck) may reach the
## saved cargo, and the saved cargo isn't brought into it.
func _player_cargo() -> Inventory:
	return Inventory.new()


func _add_trobairitz() -> void:
	var design = NPCManager.get_design_data(NPCManager.get_special_npc(TROBAIRITZ))
	trobairitz = add_enemy(design, TROBAIRITZ, TrobairitzStart.global_position)
	trobairitz.hides_debug_state = true
	trobairitz.component_damaged.connect(_on_trobairitz_damaged)


# Somebody who wasn't found in time: the starting mecha's body, with nothing
# left in it.
func _add_practice_wreck() -> void:
	var mecha: Mecha = MECHA.instantiate()
	mecha.mech_inventory = Inventory.new()
	mecha.position = WreckSpot.global_position
	mecha.rotation = WreckSpot.global_rotation
	Mechas.add_child(mecha)
	mecha.set_parts_from_design(PlayerProgress.DEFAULT_MECHA)
	var wreck: Wreck = WRECK.instantiate()
	wreck.name = PRACTICE_WRECK
	wreck.position = mecha.global_position
	wreck.setup("", [])
	wreck.copy_mecha_visuals(mecha)
	wreck.body.cool_down()
	Wrecks.add_child(wreck)
	Mechas.remove_child(mecha)
	mecha.queue_free()


func _on_trobairitz_damaged(_part_name, _component_name, _hp, _max_hp) -> void:
	if trobairitz.get_last_attacker() != player:
		return
	trobairitz.component_damaged.disconnect(_on_trobairitz_damaged)
	if is_instance_valid(current_stage):
		current_stage.abort.call_deferred()


func _leave_body(mecha) -> void:
	if mecha == trobairitz:
		StoryDirector.set_flag(TROBAIRITZ_DEAD, true)
	super(mecha)


func _on_IntroAnimation_animation_ending() -> void:
	super()
	ShaderEffects.end_transitions()
	var stage := play_stage(STAGE)
	if stage != null:
		stage.finished.connect(_setup_mission, CONNECT_ONE_SHOT)
		stage.finished.connect(_stop_hiding_the_flag, CONNECT_ONE_SHOT)


func _stop_hiding_the_flag() -> void:
	if is_instance_valid(player):
		player.hides_flag_marker = false


func _setup_mission() -> void:
	var mission := MissionData.new()
	mission.mission_name = "Get to Safety"
	mission.add_objective("extract", "Reach an exit and extract", 1)
	MissionManager.start_default_mission(mission)


func _on_player_extracted(_mecha) -> void:
	StoryDirector.set_flag(DONE_FLAG, true)
	MissionManager.report_extraction()
	_remove_extracted_player()
	TransitionManager.transition_to(MENU_PATH, "home")


func _on_player_destroyed() -> String:
	return ""


func _show_death_screen(_game_over_text: String) -> void:
	TransitionManager.transition_to(MENU_PATH, "home")
