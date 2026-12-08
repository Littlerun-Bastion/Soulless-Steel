extends Node

const SCENES := {"expedition": "res://game/expedition/Expedition.tscn", "hub": "res://game/hub/Hub.tscn"}

var out_path := ""
var which := "expedition"
var lines := PackedStringArray()


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		if arg.begins_with("--scene="):
			which = arg.trim_prefix("--scene=")
	PlayerProgress.autosave = false
	StoryDirector.autosave = false
	PilotNet.autosave = false
	Global.keep_window = true
	FileManager.profile_loaded = false
	Debug.debug_settings["skip_intro"] = true
	PlayerProgress.reset()
	for attempt in 3:
		await _load_once(attempt + 1)
	var text := "\n".join(lines)
	print(text)
	if out_path != "":
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		file.store_string(text)
		file.close()
	get_tree().quit()


func _load_once(attempt: int) -> void:
	var path: String = SCENES[which]
	var t0 := Time.get_ticks_usec()
	var packed: PackedScene = load(path)
	var t1 := Time.get_ticks_usec()
	var scene = packed.instantiate()
	var t2 := Time.get_ticks_usec()
	var gaps := []
	var marks := [Time.get_ticks_usec()]
	var on_added := func(node: Node):
		node.ready.connect(func():
			var now := Time.get_ticks_usec()
			gaps.append([(now - marks[0]) / 1000.0, str(scene.get_path_to(node)) if scene.is_ancestor_of(node) or node == scene else str(node.get_path())])
			marks[0] = now, CONNECT_ONE_SHOT)
	get_tree().node_added.connect(on_added)
	marks[0] = Time.get_ticks_usec()
	add_child(scene)
	get_tree().node_added.disconnect(on_added)
	var t3 := Time.get_ticks_usec()
	gaps.sort_custom(func(a, b): return a[0] > b[0])
	for g in gaps.slice(0, 15):
		if g[0] >= 20.0:
			lines.append("    ready gap %6.0f ms before %s" % g)
	await get_tree().process_frame
	var t4 := Time.get_ticks_usec()
	var field: BuildingField = BuildingField.find(scene)
	var frames := 0
	var worst := 0.0
	var last := Time.get_ticks_usec()
	while field != null and not field.routes_ready():
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
		frames += 1
	var t5 := Time.get_ticks_usec()
	var settle_worst := 0.0
	last = Time.get_ticks_usec()
	for i in 120:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		settle_worst = maxf(settle_worst, (now - last) / 1000.0)
		last = now
	lines.append("%s load %d: read %.0f ms, instantiate %.0f ms, ready %.0f ms, first frame %.0f ms, routes ready after %.0f ms more (%d frames, worst frame %.0f ms); next 120 frames worst %.0f ms; total to playable %.0f ms; static memory %.0f MB" % [
			which, attempt, (t1 - t0) / 1000.0, (t2 - t1) / 1000.0, (t3 - t2) / 1000.0, (t4 - t3) / 1000.0,
			(t5 - t4) / 1000.0, frames, worst, settle_worst, (t5 - t0) / 1000.0,
			Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
	scene.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
