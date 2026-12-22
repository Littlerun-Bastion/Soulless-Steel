class_name StageLog
extends StageStep

## Lines for the scene's command line log (StageDirector.get_log). The step
## moves on at once.

@export var clear_first := false
@export var title := ""
@export var prompt := ">"
@export var command := ""
## What the command does, a line each.
@export var work: Array[String] = []
## A line each, "LABEL=VALUE".
@export var results: Array[String] = []


func _start() -> void:
	var log_lines := director.get_log()
	if clear_first:
		log_lines.clear()
	if title != "":
		log_lines.add_title(title)
	if command != "":
		log_lines.add_command(command, prompt)
	log_lines.add_work(work)
	for result in results:
		log_lines.add_result(result.get_slice("=", 0), result.get_slice("=", 1))
	_finish()
