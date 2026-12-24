class_name MapStreamer
extends Node

# Streams a map at runtime, in three ways:
#
# Drawing, round the camera: every map chunk mesh (MeshInstance2D) under
# `chunks_root`, and every sprite batch of the PropSpriteLayers under it, is
# hidden while its bounds are more than view_margin outside the camera's view.
# Hidden nodes cost nothing to draw or to cull.
#
# Mesh loading, round the camera: a ChunkMesh's mesh is loaded (on a
# background thread) while its bounds are within mesh_load_margin of the
# camera's view, and freed once they are more than mesh_load_margin +
# mesh_unload_slack away. A chunk within MESH_WAIT_MARGIN of the view when
# its mesh is missing (after a jump) is loaded at once, waiting for it;
# waited_loads counts those waits. During the loading screen the expedition
# calls preload_around() at the player's start, which loads every chunk the
# first view wants, so play never starts with such a wait.
#
# Chunk meshes load ONE AT A TIME, always: Godot 4.8 now and then crashes or
# hangs when several threads make mesh buffers at once (its graphics memory
# allocator gets corrupted; about 1 hub load in 20 under stress). So the
# preload runs on the main thread, one chunk after another, and in play the
# chunks wait in a queue, nearest first, for one background load at a time.
# The headless renderer can't even make meshes on a thread beside the main
# one, so a headless run (the tests) loads every chunk on the main thread.
#
# Hand-made scenes, round every mecha and round the camera: each
# StreamedScene in the tree is loaded (on a background thread) while any
# mecha is within load_distance of its bounds, or the camera's screen centre
# is within the larger of load_distance and the screen's half-diagonal plus
# view_margin; it is freed once every one of them is unload_slack further
# away than that. Hand-made scenes have collision (walls, props), so they
# stream round every mecha, not only the player: NPCs far from the player
# still meet them. The camera's centre follows the player's camera pan, so
# what the player looks at is loaded too.
#
# Collision that is built by code (building walls, vehicle boxes) is handled
# by BuildingField and VehicleField; this node does not touch it.

## Seconds between checks.
const INTERVAL := 0.2

@export var chunks_root: NodePath = NodePath("..")
## How far (px) outside the camera's view a chunk stays shown.
@export var view_margin := 2000.0
@export var load_distance := 4000.0
@export var unload_slack := 1500.0
## How far (px) outside the camera's view chunk meshes are loaded.
@export var mesh_load_margin := 6000.0
@export var mesh_unload_slack := 4000.0
## A chunk this close (px) to the camera's view when its mesh is missing is
## loaded at once: the view may reach it before the next check.
const MESH_WAIT_MARGIN := 600.0

## How many times a chunk mesh near the view had to be waited for since the
## streamer started, and how long those waits took in all (ms).
var waited_loads := 0
var waited_ms := 0.0

var _items: Array = []  # [CanvasItem, Rect2 in global space]
var _chunk_meshes: Array = []  # [ChunkMesh, Rect2 in global space]
var _timer := 0.0
var _dirty := true
var _headless := DisplayServer.get_name() == "headless"
# The chunk loading in the background, and those waiting for their turn.
var _streaming: ChunkMesh = null
var _queue: Array = []


func _ready() -> void:
	add_to_group("map_streamer")
	if Engine.is_editor_hint():
		set_process(false)
		return
	_watch_layers.call_deferred()


static func find(node: Node) -> MapStreamer:
	if node == null or not node.is_inside_tree():
		return null
	return node.get_tree().get_first_node_in_group("map_streamer") as MapStreamer


## Loads now every chunk mesh a camera at `global_pos` showing `view_size`
## (world px) would want: those within mesh_load_margin of that view, one
## after another (see the top; the loading screen covers it). Returns how many
## it loaded.
func preload_around(global_pos: Vector2, view_size: Vector2) -> int:
	_collect()
	var area := Rect2(global_pos - view_size * 0.5, view_size).grow(mesh_load_margin)
	var wanted: Array[ChunkMesh] = []
	for it in _chunk_meshes:
		var chunk := it[0] as ChunkMesh
		if is_instance_valid(chunk) and not chunk.is_loaded() and area.intersects(it[1]):
			wanted.append(chunk)
	for chunk in wanted:
		_load_now(chunk)
	return wanted.size()


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0 and not _dirty:
		_stream_next()
		return
	var profile_start := FrameProfiler.start()
	_timer = INTERVAL
	if _dirty:
		_collect()
	_update_meshes()
	_update_chunks()
	_update_scenes()
	FrameProfiler.add("map_streamer", profile_start)


func mark_dirty() -> void:
	_dirty = true


func item_count() -> int:
	return _items.size()


func loaded_mesh_count() -> int:
	var n := 0
	for it in _chunk_meshes:
		if is_instance_valid(it[0]) and (it[0] as ChunkMesh).is_loaded():
			n += 1
	return n


func chunk_mesh_count() -> int:
	return _chunk_meshes.size()


func _watch_layers() -> void:
	var root := get_node_or_null(chunks_root)
	if root == null:
		return
	for layer in root.find_children("*", "PropSpriteLayer", true, false):
		if not layer.rebuilt.is_connected(mark_dirty):
			layer.rebuilt.connect(mark_dirty)
	mark_dirty()


func _collect() -> void:
	_dirty = false
	_items.clear()
	_chunk_meshes.clear()
	var root := get_node_or_null(chunks_root)
	if root == null:
		return
	for node in root.find_children("*", "MeshInstance2D", true, false):
		var mi := node as MeshInstance2D
		if mi is ChunkMesh:
			var rect := (mi as ChunkMesh).global_bounds()
			_chunk_meshes.append([mi, rect])
			_items.append([mi, rect])
		elif mi.mesh:
			_items.append([mi, _global_rect(mi, mi.mesh.get_aabb())])
	for layer in root.find_children("*", "PropSpriteLayer", true, false):
		for child in layer.get_children(true):
			var mmi := child as MultiMeshInstance2D
			if mmi and mmi.multimesh and mmi.multimesh.instance_count > 0:
				_items.append([mmi, _global_rect(mmi, mmi.multimesh.get_aabb())])


func _global_rect(node: Node2D, aabb: AABB) -> Rect2:
	var local := Rect2(aabb.position.x, aabb.position.y, aabb.size.x, aabb.size.y)
	return node.global_transform * local


func _update_chunks() -> void:
	var view := _camera_rect()
	if not view.has_area():
		return
	view = view.grow(view_margin)
	for it in _items:
		if not is_instance_valid(it[0]):
			# A sprite layer rebuilt its batches; collect them again next time.
			_dirty = true
			continue
		var item: CanvasItem = it[0]
		var near: bool = view.intersects(it[1])
		if item.visible != near:
			item.visible = near


func _update_meshes() -> void:
	var view := _camera_rect()
	if not view.has_area():
		return
	var near := view.grow(MESH_WAIT_MARGIN)
	var keep := view.grow(mesh_load_margin)
	var drop := view.grow(mesh_load_margin + mesh_unload_slack)
	var centre := view.get_center()
	var waiting := []  # [distance from the view's centre, chunk]
	if is_instance_valid(_streaming):
		_streaming.poll()
	for it in _chunk_meshes:
		var chunk := it[0] as ChunkMesh
		if not is_instance_valid(chunk):
			continue
		var rect: Rect2 = it[1]
		if near.intersects(rect):
			if not chunk.is_loaded():
				var started := Time.get_ticks_usec()
				_load_now(chunk)
				waited_loads += 1
				waited_ms += (Time.get_ticks_usec() - started) / 1000.0
		elif keep.intersects(rect):
			if _headless:
				chunk.load_now()
			elif not chunk.is_loaded() and not chunk.is_loading():
				waiting.append([rect.get_center().distance_squared_to(centre), chunk])
		elif not drop.intersects(rect):
			chunk.stream_out()
	waiting.sort_custom(func(a, b): return a[0] < b[0])
	_queue = waiting.map(func(entry): return entry[1])
	_stream_next()


# Starts the next queued chunk's background load once the last one is done.
func _stream_next() -> void:
	if is_instance_valid(_streaming):
		_streaming.poll()
		if _streaming.is_loading():
			return
	_streaming = null
	while _streaming == null and not _queue.is_empty():
		var chunk = _queue.pop_front()
		if is_instance_valid(chunk) and not chunk.is_loaded():
			chunk.stream_in()
			if chunk.is_loading():
				_streaming = chunk


# Loads a chunk on the main thread, the background load finished first.
func _load_now(chunk: ChunkMesh) -> void:
	if is_instance_valid(_streaming):
		_streaming.load_now()
	_streaming = null
	chunk.load_now()


func _camera_rect() -> Rect2:
	var viewport := get_viewport()
	var cam := viewport.get_camera_2d() if viewport else null
	if cam == null:
		return Rect2()
	var size := viewport.get_visible_rect().size / cam.zoom
	return Rect2(cam.get_screen_center_position() - size / 2.0, size)


func _update_scenes() -> void:
	var anchors: Array[Vector2] = []
	for m in get_tree().get_nodes_in_group("mecha"):
		if m is Node2D and (m as Node2D).is_inside_tree():
			anchors.append((m as Node2D).global_position)
	var view: Array[Vector2] = []
	var view_load := load_distance
	var viewport := get_viewport()
	var cam := viewport.get_camera_2d() if viewport else null
	if cam != null:
		view.append(cam.get_screen_center_position())
		var size := viewport.get_visible_rect().size / cam.zoom
		view_load = maxf(load_distance, size.length() * 0.5 + view_margin)
	for s in get_tree().get_nodes_in_group("streamed_scene"):
		var scene := s as StreamedScene
		if scene == null:
			continue
		var d := scene.distance_to_nearest(anchors)
		var d_view := scene.distance_to_nearest(view) if not view.is_empty() else INF
		if d <= load_distance or d_view <= view_load:
			scene.stream_in()
		elif d > load_distance + unload_slack and d_view > view_load + unload_slack:
			scene.stream_out()
		scene.poll()
