class_name StageSay
extends StageStep

## A line in the scene's dialogue window. The first press of the key
## (StageDialogue.ADVANCE_ACTION) finishes typing it, the second moves on;
## a TIMED one goes after `seconds`. The scene then stays quiet for `gap` s.

enum Advance { INPUT, TIMED }

@export var speaker := ""
@export_multiline var text := ""
@export var advance_on: Advance = Advance.INPUT
@export var seconds := 2.5
@export var gap := 0.35

var _elapsed := 0.0
var _quiet := false


func advance() -> void:
	if not is_running() or _quiet:
		return
	var dialogue := director.get_dialogue()
	if dialogue != null and dialogue.is_revealing():
		dialogue.finish_reveal()
		return
	_go_quiet()


func _start() -> void:
	var dialogue := director.get_dialogue()
	if dialogue == null:
		_finish()
		return
	dialogue.say(speaker, StageKeys.expand(text), advance_on == Advance.INPUT)
	_elapsed = 0.0
	_quiet = false


func _process(dt: float) -> void:
	if not is_running():
		return
	_elapsed += dt
	if _quiet:
		if _elapsed >= gap:
			_finish()
	elif advance_on == Advance.TIMED and _elapsed >= seconds:
		_go_quiet()


func _go_quiet() -> void:
	if _quiet:
		return
	_quiet = true
	_elapsed = 0.0
	var dialogue := director.get_dialogue()
	if dialogue != null:
		dialogue.clear()
	if gap <= 0.0:
		_finish()


func _finish() -> void:
	if not is_running():
		return
	var dialogue := director.get_dialogue()
	if dialogue != null:
		dialogue.clear()
	super()


func _unhandled_input(event: InputEvent) -> void:
	if not is_running() or advance_on != Advance.INPUT:
		return
	if event.is_action_pressed(StageDialogue.ADVANCE_ACTION):
		if not _quiet:
			advance()
		get_viewport().set_input_as_handled()
