class_name StageWaitForPlayer
extends StageStep

## The player's turn: control goes back to them, with `hint` on screen, until
## they have done what it asks for. Set one of the conditions below; with
## several set, the first one met ends the turn. A turn the player's build
## can't do (no dash on a tank, no gun to fire, nothing to reload) is passed
## over, and one it can't get done is given up (gives_up_after), so no turn
## holds the scene up for good.

const FACING_WITHIN := 12.0
const FACING_TIME := 0.3
const SOUND_DISTANCE := 1500.0
const SOUND_REPEAT := 2.5
const SOUND_SFX := "boop"
const TARGET_RADIUS := 150.0
const RELOADING := "reloading"
## An input this recent (s) counts as the player still trying.
const TRYING_FOR := 2.0
const GAVE_UP := "SKIPPED"
const TRIGGERS := ["arm_weapon_left_shoot", "arm_weapon_right_shoot"]

## Presses this action, and keeps it down for hold_time s.
@export var action := ""
@export var hold_time := 0.0
## Drives this far (px) in all, there and back included.
@export var travel := 0.0
## Dashes (the key alone, standing still, is no dash).
@export var dashes := false
## Sprints forward for this long (s).
@export var sprint_time := 0.0
## Turns its SAV to this actor.
@export var face_actor := ""
## Turns its SAV to a sound that isn't there: a sound track on its radar,
## sound_angle degrees clockwise from where it faces as the turn begins.
@export var fake_sound := false
@export var sound_angle := 0.0
## Makes a lock on this actor.
@export var lock_on := ""
## Pulls the trigger of an arm weapon, whether or not it fires.
@export var pulls_trigger := false
## Fires `shots` rounds at this actor, or anywhere once it is gone.
@export var shoots_at := ""
@export var shots := 5
## The player emits this signal.
@export var player_signal := ""
@export var flag_down := false

@export_group("On screen")
@export var speaker := ""
@export_multiline var hint := ""
## The scene's log (StageDirector.get_log): the command typed as the turn
## begins, and a line for each result as it ends, "LABEL=VALUE".
@export var log_prompt := ">"
@export var log_command := ""
@export var log_work: Array[String] = []
@export var log_results: Array[String] = []

@export_group("")
## What the player may do from this turn on, if the scene withheld it.
@export var grants: Array[String] = []
## Seconds the player keeps control once it is done.
@export var settle := 0.0
## Moves on by itself after the player has been at it, keys and mouse going,
## for this long (s) without getting it done. 0 for never.
@export var gives_up_after := 60.0

var _player = null
var _last_position := Vector2.ZERO
var _driven := 0.0
var _tried := 0.0
var _since_input := INF
var _done := false
var _timer := 0.0
var _sound_at := Vector2.ZERO
var _sound_timer := 0.0
var _sound_wedge := {}
var _shots := 0


func _start() -> void:
	_done = false
	_timer = 0.0
	_shots = 0
	_driven = 0.0
	_tried = 0.0
	_since_input = INF
	_player = director.get_player()
	if _player == null:
		_finish()
		return
	if not _can_be_done():
		for ability in grants:
			director.grant(ability)
		_finish()
		return
	_last_position = _player.global_position
	if player_signal != "" and _player.has_signal(player_signal):
		_player.connect(player_signal, _on_player_signal)
	if shoots_at != "" and _player.has_signal("shoot_signal"):
		_player.shoot_signal.connect(_on_player_shot)
	if fake_sound:
		_sound_at = _last_position + _facing().rotated(deg_to_rad(sound_angle)) * SOUND_DISTANCE
		_make_sound()
	if hint != "":
		director.get_dialogue().say(speaker, StageKeys.expand(hint), false)
	if log_command != "":
		director.get_log().add_command(log_command, log_prompt)
	if not log_work.is_empty():
		director.get_log().add_work(log_work)
	for ability in grants:
		director.grant(ability)
	director.hand_over()


# Whether the player's build has what the turn asks it to use.
func _can_be_done() -> bool:
	var build = _player.get("build")
	if not build is Dictionary:
		return true
	if dashes or sprint_time > 0.0:
		return build.thruster and (_player.movement_type != "tank" or not dashes)
	if fake_sound:
		return build.chipset and build.chipset.has_radar
	if lock_on != "":
		return build.chipset and build.chipset.can_lock
	if shoots_at != "" and not [build.arm_weapon_left, build.arm_weapon_right].any(func(gun): return gun and not gun.is_melee):
		return false
	if player_signal == RELOADING:
		return _guns().any(func(gun): return gun.reloading or gun.can_reload() == "yes")
	return true


# The arm weapons on the player that take a reload.
func _guns() -> Array:
	return ["arm_weapon_left", "arm_weapon_right"] \
			.filter(func(slot): return _player.build.get(slot) and not _player.build[slot].is_melee) \
			.map(func(slot): return _player.get_weapon_part(slot))


func _process(dt: float) -> void:
	if not is_running():
		return
	if _done:
		_timer -= dt
		if _timer <= 0.0 and not director.is_hud_booting():
			_finish()
		return
	if not is_instance_valid(_player):
		return
	if fake_sound:
		_sound_timer -= dt
		if _sound_timer <= 0.0:
			_make_sound()
	_driven += _last_position.distance_to(_player.global_position)
	_last_position = _player.global_position
	if _is_met(dt):
		_complete()
		return
	_since_input += dt
	if _since_input <= TRYING_FOR:
		_tried += dt
	if gives_up_after > 0.0 and _tried >= gives_up_after:
		_complete(true)


func _is_met(dt: float) -> bool:
	if travel > 0.0 and _driven >= travel:
		return true
	if flag_down and not _player.is_flagged():
		return true
	# A gun reloaded before being asked to is reloading all the same.
	if player_signal == RELOADING and _player.get("build") is Dictionary and _guns().any(func(gun): return gun.reloading):
		return true
	if dashes and _player.dash_velocity.length() > 0.0:
		return true
	if lock_on != "" and is_same(_player.get_locked_to(), director.find_actor(lock_on)):
		return true
	if action != "" and hold_time > 0.0:
		return _kept(Input.is_action_pressed(action), hold_time, dt)
	if sprint_time > 0.0:
		return _kept(_player.is_sprinting and _player.velocity.length() > 0.0, sprint_time, dt)
	if face_actor != "":
		var other := director.find_actor(face_actor)
		return other is Node2D and _kept(_off_from(_player.global_position.direction_to(other.global_position).angle()) <= deg_to_rad(FACING_WITHIN), FACING_TIME, dt)
	if fake_sound and not _sound_wedge.is_empty():
		return _kept(_off_from(float(_sound_wedge.bearing)) <= deg_to_rad(FACING_WITHIN), FACING_TIME, dt)
	return false


# Whether `now` has stayed true for `seconds`.
func _kept(now: bool, seconds: float, dt: float) -> bool:
	_timer = _timer + dt if now else 0.0
	return _timer >= seconds


func _facing() -> Vector2:
	return Vector2.UP.rotated(_player.global_rotation)


func _off_from(angle: float) -> float:
	return absf(angle_difference(_facing().angle(), angle))


func _make_sound() -> void:
	_sound_timer = SOUND_REPEAT
	if _player.get("contacts") != null:
		_sound_wedge = _player.contacts.report_wedge(self, "sound", _player.global_position, _sound_at, -1.0, true)
	AudioManager.play_sfx(SOUND_SFX, _sound_at)


func _input(event: InputEvent) -> void:
	if not is_running() or _done:
		return
	if event is InputEventMouseMotion or event.is_pressed():
		_since_input = 0.0
	if action != "" and hold_time <= 0.0 and event.is_action_pressed(action):
		_complete()
	elif pulls_trigger and TRIGGERS.any(func(trigger): return event.is_action_pressed(trigger)):
		_complete()


func _on_player_signal(_a = null, _b = null, _c = null) -> void:
	_complete()


func _on_player_shot() -> void:
	var target := director.find_actor(shoots_at)
	if _done:
		return
	var on_target := true
	if target is Node2D:
		var to: Vector2 = target.global_position - _player.global_position
		on_target = _off_from(to.angle()) <= atan2(TARGET_RADIUS, to.length())
	if on_target:
		_shots += 1
		if _shots >= shots:
			_complete()


## Done (or given up), but the screen stays the player's for `settle` s, and until the HUD
## has booted.
func _complete(gave_up := false) -> void:
	if not is_running() or _done:
		return
	_done = true
	_timer = settle
	_drop_sound()
	for result in log_results:
		director.get_log().add_result(result.get_slice("=", 0), GAVE_UP if gave_up else result.get_slice("=", 1))
	if pulls_trigger and not gave_up:
		director.get_log().add_result("TRIGGER", "HELD" if _player.is_flagged() else "OK")
	if hint != "":
		director.get_dialogue().clear()


func _drop_sound() -> void:
	if fake_sound and is_instance_valid(_player) and _player.get("contacts") != null:
		_player.contacts.drop_wedge(self, "sound")


func _finish() -> void:
	if not is_running():
		return
	_drop_sound()
	if is_instance_valid(_player):
		if player_signal != "" and _player.has_signal(player_signal) and _player.is_connected(player_signal, _on_player_signal):
			_player.disconnect(player_signal, _on_player_signal)
		if shoots_at != "" and _player.has_signal("shoot_signal") and _player.shoot_signal.is_connected(_on_player_shot):
			_player.shoot_signal.disconnect(_on_player_shot)
	if hint != "":
		director.get_dialogue().clear()
	director.take_back()
	super()
