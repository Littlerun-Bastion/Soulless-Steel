extends Node

func _ready() -> void:
	var probe := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--probe="):
			probe = arg.trim_prefix("--probe=")
	get_tree().change_scene_to_file.call_deferred("res://game/test/probes/%s.tscn" % probe)
