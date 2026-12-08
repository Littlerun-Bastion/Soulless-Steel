extends Node

class Watch extends Node:
	var started := 0
	var last := 0
	var worst := 0.0
	var out := ""
	func _process(_dt: float) -> void:
		if started == 0:
			return
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
		var scene := get_tree().current_scene
		if scene != null and scene.scene_file_path == "res://game/expedition/Expedition.tscn":
			var text := "transition to playable %.0f ms, worst frame %.0f ms" % [(now - started) / 1000.0, worst]
			print("TRANSITION ", text)
			get_tree().quit()

func _ready() -> void:
	PlayerProgress.autosave = false
	StoryDirector.autosave = false
	PilotNet.autosave = false
	Global.keep_window = true
	FileManager.profile_loaded = false
	Debug.debug_settings["skip_intro"] = true
	var watch := Watch.new()
	get_tree().root.add_child.call_deferred(watch)
	await get_tree().process_frame
	await get_tree().process_frame
	watch.started = Time.get_ticks_usec()
	watch.last = watch.started
	TransitionManager.transition_to("res://game/expedition/Expedition.tscn", "Launching Expedition...")
