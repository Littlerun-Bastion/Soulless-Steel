extends Node

const EXPEDITION := preload("res://game/expedition/Expedition.tscn")
const SEED := 20261104
const NPC_COUNT := 12
const WARMUP := 3.0
const MEASURE := 30.0

var out_path := ""
var near := NPC_COUNT
var ring_min := 350.0
var ring_max := 900.0
var scene = null
var made_this_frame := {}
var made_total := {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		if arg.begins_with("--near="):
			near = int(arg.trim_prefix("--near="))
		if arg.begins_with("--ring="):
			var parts := arg.trim_prefix("--ring=").split(",")
			ring_min = float(parts[0])
			ring_max = float(parts[1])
	PlayerProgress.autosave = false
	StoryDirector.autosave = false
	PilotNet.autosave = false
	Global.keep_window = true
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	FileManager.profile_loaded = false
	Debug.debug_settings["skip_intro"] = true
	seed(SEED)
	PlayerProgress.reset()
	scene = EXPEDITION.instantiate()
	scene.get_node("ExpeditionDirector").max_population_scale = 1.0
	add_child(scene)
	while _enemies().is_empty():
		await get_tree().process_frame
	scene.ExpeditionDirector.set_process(false)
	var n := 0
	while _enemies().size() < NPC_COUNT and n < NPC_COUNT:
		scene.add_enemy(NPCManager.random_design_data(), "Probe_%d" % n)
		n += 1
	var player = scene.player
	player.flag_grace = 1.0e9
	var i := 0
	var enemies := _enemies()
	for enemy in enemies:
		var ring := Vector2(ring_min, ring_max) if i < near else Vector2(6000.0, 9000.0)
		var offset := Vector2.from_angle(TAU * i / enemies.size()) * randf_range(ring.x, ring.y)
		enemy.global_position = scene._clear_spawn_spot(player.global_position + offset)
		enemy.flag_grace = 0.0
		i += 1
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	var containers := {"rounds": scene.Projectiles, "flashes": scene.Flashes,
			"impacts": scene.Explosions, "trails": scene.Trails}
	for kind in containers:
		made_total[kind] = 0
		containers[kind].child_entered_tree.connect(func(_node):
			made_this_frame[kind] = int(made_this_frame.get(kind, 0)) + 1
			made_total[kind] += 1)
	var warm_start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - warm_start < WARMUP * 1000.0:
		await get_tree().process_frame
	for kind in made_total:
		made_total[kind] = 0
	FrameProfiler.reset()
	FrameProfiler.enabled = true
	var frames := []
	var last := Time.get_ticks_usec()
	var last_physics := Engine.get_physics_frames()
	var rid := get_viewport().get_viewport_rid()
	var started := Time.get_ticks_msec()
	made_this_frame.clear()
	while Time.get_ticks_msec() - started < MEASURE * 1000.0:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frames.append({"ms": (now - last) / 1000.0,
				"process": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				"physics": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				"made": made_this_frame.duplicate(),
				"render_cpu": RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu(),
				"render_gpu": RenderingServer.viewport_get_measured_render_time_gpu(rid),
				"steps": Engine.get_physics_frames() - last_physics})
		last_physics = Engine.get_physics_frames()
		made_this_frame.clear()
		last = now
	FrameProfiler.enabled = false
	_report(frames)
	get_tree().quit()


func _enemies() -> Array:
	if not is_instance_valid(scene):
		return []
	return scene.all_mechas.filter(func(m): return is_instance_valid(m) and m != scene.player and not m.is_dead)


func _pc(sorted: Array, p: float) -> float:
	return sorted[mini(int(sorted.size() * p), sorted.size() - 1)]


func _report(frames: Array) -> void:
	var ms := frames.map(func(f): return f.ms)
	var sorted := ms.duplicate()
	sorted.sort()
	var total := 0.0
	for v in ms:
		total += v
	var lines := PackedStringArray()
	lines.append("near NPCs %d; frames %d over %.0f s, %.1f fps" % [near, frames.size(), MEASURE, frames.size() / MEASURE])
	lines.append("frame ms: mean %.2f  median %.2f  p95 %.2f  p99 %.2f  worst %.2f" % [
			total / ms.size(), _pc(sorted, 0.5), _pc(sorted, 0.95), _pc(sorted, 0.99), sorted[-1]])
	lines.append("frames over 25 ms: %d, over 33 ms: %d, over 50 ms: %d" % [
			ms.filter(func(v): return v > 25.0).size(), ms.filter(func(v): return v > 33.0).size(),
			ms.filter(func(v): return v > 50.0).size()])
	var process := frames.map(func(f): return f.process)
	var physics := frames.map(func(f): return f.physics)
	lines.append("process mean %.2f ms, physics mean %.2f ms, render cpu mean %.2f ms, render gpu mean %.2f ms, physics steps per frame %.2f" % [
			_mean(process), _mean(physics), _mean(frames.map(func(f): return f.render_cpu)),
			_mean(frames.map(func(f): return f.render_gpu)), _mean(frames.map(func(f): return f.steps))])
	var made := PackedStringArray()
	for kind in made_total:
		made.append("%s %.1f/s" % [kind, made_total[kind] / MEASURE])
	lines.append("made: " + ", ".join(made))
	lines.append("NPCs standing at the end: %d" % _enemies().size())
	var by_ms := frames.duplicate()
	by_ms.sort_custom(func(a, b): return a.ms > b.ms)
	lines.append("worst frames (ms / process / physics / render cpu / render gpu / steps / effects made that frame):")
	for f in by_ms.slice(0, 12):
		lines.append("  %6.2f  %6.2f  %6.2f  %6.2f  %6.2f  %d  %s" % [f.ms, f.process, f.physics, f.render_cpu, f.render_gpu, f.steps, str(f.made)])
	var npc_total := 0.0
	for row in FrameProfiler.report():
		if str(row.key).begins_with(" npc step"):
			npc_total += row.mean_ms
	lines.append("NPC steps, all tiers: %.3f ms per physics frame" % npc_total)
	lines.append(FrameProfiler.report_text())
	var text := "\n".join(lines)
	print(text)
	if out_path != "":
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		file.store_string(text)
		file.close()


func _mean(values: Array) -> float:
	var total := 0.0
	for v in values:
		total += v
	return total / maxi(values.size(), 1)
