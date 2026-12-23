class_name StageDirector
extends Node

signal started
signal finished
signal step_started(step: StageStep)

const FREEZE_SWEEP_INTERVAL := 0.2
const LOG_LAYER := 96
const LOG_POSITION := Vector2(96, 168)
const LOG_ROWS := 24

@export var shows_bars := true
@export var takes_control := true
@export var takes_camera := true
@export var freezes_world := true
@export var hides_hud := true
## What the player can't do until a turn grants it (Player.withhold).
@export var withholds: Array[String] = []

var is_playing := false
var is_skipping := false
var current_step: StageStep = null

var _bars: StageBars = null
var _camera: StageCamera = null
var _dialogue: StageDialogue = null
var _log: CLILog = null
var _actors := {}
var _frozen: Array = []
var _taken: Array = []
var _sweep_timer := 0.0
var _aborted := false
var _sweeping := false


func play() -> void:
	if is_playing:
		return
	is_playing = true
	is_skipping = false
	_aborted = false
	_frozen = []
	_sweep_timer = FREEZE_SWEEP_INTERVAL
	_show_bars()
	_set_hud_cinematic(true)
	_set_control_locked(true)
	_withhold_from_player()
	_take_camera()
	_freeze_world()
	_sweeping = true
	started.emit()
	for step in get_steps():
		if _aborted:
			break
		current_step = step
		step_started.emit(step)
		await step.run(self)
	current_step = null
	if _dialogue != null:
		_dialogue.clear()
	_sweeping = false
	_release_actors()
	_thaw_world()
	await _hide_bars()
	_set_hud_cinematic(false)
	_release_camera()
	_set_control_locked(false)
	_grant_withheld()
	is_playing = false
	finished.emit()


func set_paused(value: bool) -> void:
	process_mode = Node.PROCESS_MODE_DISABLED if value else Node.PROCESS_MODE_INHERIT


func is_paused() -> bool:
	return process_mode == Node.PROCESS_MODE_DISABLED


func skip() -> void:
	if not is_playing or is_skipping:
		return
	is_skipping = true
	if current_step != null:
		current_step.skip()


func abort() -> void:
	if not is_playing or _aborted:
		return
	_aborted = true
	if current_step != null:
		current_step.stop()


func is_aborted() -> bool:
	return _aborted


func hand_over() -> void:
	if _bars != null:
		_bars.hide_bars()
	_set_hud_cinematic(false)
	_release_camera()
	_set_control_locked(false)


func take_back() -> void:
	if not is_playing or _aborted:
		return
	_show_bars()
	_set_hud_cinematic(true)
	_take_camera()
	_set_control_locked(true)


## The bars go while a piece needs the whole screen (StageOverlay), and come
## back after it.
func clear_bars() -> void:
	if _bars != null:
		_bars.hide_bars()


func restore_bars() -> void:
	if is_playing and not _aborted:
		_show_bars()


func grant(ability: String) -> void:
	var player := get_player()
	if player != null and player.has_method("grant"):
		player.grant(ability)


func _withhold_from_player() -> void:
	var player := get_player()
	if player == null or not player.has_method("withhold"):
		return
	for ability in withholds:
		player.withhold(ability)


func _grant_withheld() -> void:
	for ability in withholds:
		grant(ability)


func get_steps() -> Array[StageStep]:
	var steps: Array[StageStep] = []
	for child in get_children():
		if child is StageStep:
			steps.append(child)
	return steps


func get_bars() -> StageBars:
	return _bars


func get_player() -> Node:
	var scene := get_scene_root()
	if scene != null:
		var known = scene.get("player")
		if known != null and is_instance_valid(known):
			return known
	for node in get_actors():
		if node.has_method("is_player") and node.is_player():
			return node
	return null


func get_actors() -> Array:
	var scene := get_scene_root()
	if scene != null and scene.has_method("get_mechas") and scene.has_method("get_entities"):
		return scene.get_mechas() + scene.get_entities()
	var all: Array = []
	for group in ["mecha", "entity"]:
		all += get_tree().get_nodes_in_group(group)
	return all


func get_camera() -> StageCamera:
	return _camera


func get_dialogue() -> StageDialogue:
	if _dialogue == null:
		_dialogue = StageDialogue.new()
		add_child(_dialogue)
	return _dialogue


## A few lines of the MechOS command line at the top left, for as long as the
## scene has something in it.
func get_log() -> CLILog:
	if _log == null:
		var layer := CanvasLayer.new()
		layer.layer = LOG_LAYER
		add_child(layer)
		_log = CLILog.new()
		_log.position = LOG_POSITION
		_log.on_panel = true
		_log.max_rows = LOG_ROWS
		layer.add_child(_log)
	return _log


func use_camera(cam: Camera2D) -> void:
	if _camera == null:
		_camera = StageCamera.new()
		add_child(_camera)
	_camera.setup(cam)


func get_scene_root() -> Node:
	var node := get_parent()
	while node != null:
		if node.has_method("activate_arena_cam"):
			return node
		node = node.get_parent()
	return null


func set_actor(alias: String, node: Node) -> void:
	_actors[alias] = node


func take_actor(node: Node) -> bool:
	if not is_instance_valid(node) or not node.has_method("set_scripted"):
		return false
	if not _taken.has(node):
		_taken.append(node)
	node.set_scripted(true)
	return true


func _release_actors() -> void:
	for node in _taken:
		if is_instance_valid(node) and node.has_method("set_scripted"):
			node.set_scripted(false)
	_taken = []


func find_actor(actor_name: String) -> Node:
	if actor_name == "":
		return null
	var bound = _actors.get(actor_name)
	if bound != null and is_instance_valid(bound):
		return bound
	for node in get_actors():
		if is_instance_valid(node) and node.get("mecha_name") == actor_name:
			return node
	var scene := get_scene_root()
	if scene != null:
		return scene.find_child(actor_name, true, false)
	return null


func _process(dt: float) -> void:
	if not _sweeping or not freezes_world:
		return
	_sweep_timer -= dt
	if _sweep_timer <= 0.0:
		_sweep_timer = FREEZE_SWEEP_INTERVAL
		_freeze_world()


func _freeze_world() -> void:
	if not freezes_world:
		return
	var player := get_player()
	for node in get_actors():
		if not is_instance_valid(node) or node == player:
			continue
		if node.get("scripted") or node.get("paused"):
			continue
		if node.has_method("set_pause"):
			node.set_pause(true)
			_frozen.append(node)


func _thaw_world() -> void:
	for node in _frozen:
		if is_instance_valid(node) and node.has_method("set_pause"):
			node.set_pause(false)
	_frozen = []


func _take_camera() -> void:
	if not takes_camera:
		return
	var scene := get_scene_root()
	if scene == null:
		return
	scene.activate_arena_cam()
	var cam = scene.get("ArenaCam")
	if cam is Camera2D:
		use_camera(cam)
		cam.make_current()


func _release_camera() -> void:
	if _camera == null:
		return
	_camera.clear_target()
	var player := get_player()
	if player == null or not player.has_method("get_cam"):
		return
	var player_cam = player.get_cam()
	if player_cam is Camera2D:
		var cam := _camera.get_camera()
		if cam != null:
			cam.enabled = false
		player_cam.make_current()


func _set_control_locked(locked: bool) -> void:
	if not takes_control:
		return
	var player := get_player()
	if player == null:
		return
	var method := "lock_controls" if locked else "unlock_controls"
	if player.has_method(method):
		player.call(method)


func is_hud_booting() -> bool:
	var hud = _hud()
	return is_instance_valid(hud) and hud.has_method("is_booting") and hud.is_booting()


func _hud():
	var scene := get_scene_root()
	return scene.get("PlayerHUD") if scene != null else null


func _set_hud_cinematic(on: bool) -> void:
	var hud = _hud()
	if hides_hud and is_instance_valid(hud) and hud.has_method("set_cinematic"):
		hud.set_cinematic(on)


func _show_bars() -> void:
	if not shows_bars:
		return
	if _bars == null:
		_bars = StageBars.new()
		add_child(_bars)
	_bars.show_bars()


func _hide_bars() -> void:
	if _bars == null:
		return
	await _bars.hide_bars().finished
