extends CanvasLayer

## A wrecked SAV rebooted from afar: the picture collapses, Trobairitz's
## remote session plays on the command line, then the picture unfolds again.

signal finished

const LAYER := 98
const COLLAPSE_TIME := 0.9
const DARK_HOLD := 0.8

## The SAV it reboots: the scene's player (StageOverlay sets it).
var mecha = null

var _cover: ColorRect = null
var _cli: MechCLI = null
var _collapsing := false


func _ready() -> void:
	layer = LAYER
	_cover = ColorRect.new()
	_cover.color = Color.BLACK
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.visible = false
	add_child(_cover)
	_cli = MechCLI.new()
	add_child(_cli)


func play() -> void:
	AudioManager.play_sfx("low_tone")
	_collapsing = true
	var fold := create_tween()
	fold.tween_method(ShaderEffects.set_picture, 1.0, 0.0, COLLAPSE_TIME)
	await fold.finished
	_cover.visible = true
	_unfold()
	await _wait(DARK_HOLD)
	_cli.play(CLIBoots.remote_reboot(mecha))
	_cli.release()
	_cover.visible = false
	await _cli.closed
	finished.emit()


# Cut short (Trobairitz was shot): the picture isn't left folded.
func _exit_tree() -> void:
	if _collapsing:
		_unfold()


func _unfold() -> void:
	_collapsing = false
	ShaderEffects.set_picture(1.0)


func is_covering() -> bool:
	return _cover.visible or _cli.is_covering()


func get_log_text() -> String:
	return _cli.get_log_text()


func _wait(seconds: float) -> Signal:
	return create_tween().tween_interval(seconds).finished
