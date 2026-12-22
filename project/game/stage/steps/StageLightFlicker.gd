class_name StageLightFlicker
extends StageStep

## An actor's light flickers once, and ends as it was.

const FLICKERS := [0.07, 0.06, 0.16, 0.05]

@export var actor := ""

var _mech: Node = null
var _was_on := false


func _start() -> void:
	_mech = director.find_actor(actor)
	if _mech == null or not _mech.has_method("set_illuminator"):
		_finish()
		return
	_was_on = _mech.illuminator_on
	var on := not _was_on
	for seconds in FLICKERS:
		_mech.set_illuminator(on)
		AudioManager.play_sfx("select" if on else "back")
		on = not on
		await get_tree().create_timer(seconds, false).timeout
		if not is_running() or not is_instance_valid(_mech):
			return
	_finish()


func _finish() -> void:
	if is_running() and is_instance_valid(_mech) and _mech.has_method("set_illuminator"):
		_mech.set_illuminator(_was_on)
	super()
