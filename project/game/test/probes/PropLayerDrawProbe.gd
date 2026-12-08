extends Node

func _ready() -> void:
	PlayerProgress.autosave = false
	StoryDirector.autosave = false
	PilotNet.autosave = false
	Global.keep_window = true
	FileManager.profile_loaded = false
	Debug.debug_settings["skip_intro"] = true
	for attempt in 2:
		var scene = load("res://game/expedition/Expedition.tscn").instantiate()
		add_child(scene)
		await get_tree().process_frame
		var checked := 0
		var wrong := 0
		for layer in scene.find_children("*", "PropSpriteLayer", true, false):
			for r in layer._r_pos.size():
				var mm: MultiMesh = layer._groups[layer._r_group[r]]
				var i: int = layer._r_index[r]
				var want := Transform2D(layer._r_rot[r], layer._r_size[r], 0.0, layer._r_pos[r])
				var got := mm.get_instance_transform_2d(i)
				var tone: float = layer._r_tone[r]
				var col := mm.get_instance_color(i)
				checked += 1
				if layer._r_hidden[r] == 0 and (not got.is_equal_approx(want) or not col.is_equal_approx(Color(tone, tone, tone, 1.0))):
					wrong += 1
					if wrong <= 3:
						print("MISMATCH ", layer.name, " r", r, " want ", want, " got ", got, " col ", col, " tone ", tone)
		print("LAYERCHECK load %d: %d sprites checked, %d wrong, cache hits so far %d" % [attempt + 1, checked, wrong, PropSpriteLayer.cache_hits])
		scene.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	get_tree().quit()
