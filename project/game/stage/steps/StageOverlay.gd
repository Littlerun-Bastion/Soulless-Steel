class_name StageOverlay
extends StageStep

## Plays a full-screen piece over the scene and waits for it to end: a scene
## whose root has play() and a finished signal. If it has a `mecha`, that is
## set to the player's. The cinema bars, which are drawn over it, are away
## meanwhile.
@export var overlay: PackedScene

var _shown: Node = null


func _start() -> void:
	if overlay == null:
		_finish()
		return
	director.clear_bars()
	_shown = overlay.instantiate()
	director.add_child(_shown)
	if "mecha" in _shown:
		_shown.mecha = director.get_player()
	_shown.finished.connect(_finish, CONNECT_ONE_SHOT)
	_shown.play()


func _finish() -> void:
	if is_instance_valid(_shown):
		_shown.queue_free()
		director.restore_bars()
	_shown = null
	super()
