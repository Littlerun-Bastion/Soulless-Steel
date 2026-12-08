extends Node

var out_dir := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.trim_prefix("--out=")
	PlayerProgress.autosave = false
	StoryDirector.autosave = false
	PilotNet.autosave = false
	Global.keep_window = true
	FileManager.profile_loaded = false
	Debug.debug_settings["skip_intro"] = true
	for attempt in 2:
		seed(7)
		var scene = load("res://game/expedition/Expedition.tscn").instantiate()
		add_child(scene)
		scene.ExpeditionDirector.set_process(false)
		for i in 90:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/load_%d.png" % [out_dir, attempt + 1])
		print("VISUAL load %d saved, layer cache hits %d, layout hits %d" % [attempt + 1, PropSpriteLayer.cache_hits, BuildingField.layout_hits])
		scene.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	get_tree().quit()
