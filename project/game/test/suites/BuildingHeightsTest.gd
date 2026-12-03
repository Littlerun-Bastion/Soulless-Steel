extends TestSuite

# BuildingHeightsTest: buildings that stand up (game/map/BuildingField.gd,
# BuildingReveal.gd, BuildingFootprints.gd, MapMeshFile.gd, the
# BuildingRoof and BuildingWall shaders). A wall mesh file (the generator's
# flag 3) loads with the building id and bay coordinate in UV and the face's
# shade, bay width and direction in COLOR; footprints answer heights and
# styles, and none when the map has no heights; a field with heights puts
# one texel per building in the info texture of its roof and wall materials
# and gives both the centre of the screen and the player's position every
# frame; the bodies the player sees get a hole, weighted by their view
# alpha, and of more bodies than the shaders hold the shown ones come first;
# and the built Helwan map has heights for its standing buildings only, its
# roof triangles in order of height, a wall quad per edge of a building
# with a height, and a walls layer under its roofs layer.

const ROOF_SHADER := preload("res://assets/shaders/BuildingRoof.gdshader")
const WALL_SHADER := preload("res://assets/shaders/BuildingWall.gdshader")
const DIR := "user://test/heights/"
const MAP_DIR := "res://assets/maps/helwan/"
const TOP_FLAG := 4096.0
# Building squares 400 px wide: A at x 0..400, B at 1000..1400, both y 0..400.
const A := [Vector2(0, 0), Vector2(400, 0), Vector2(400, 400), Vector2(0, 400)]
const B := [Vector2(1000, 0), Vector2(1400, 0), Vector2(1400, 400), Vector2(1000, 400)]


class FakePlayer extends Node2D:
	func _init() -> void:
		add_to_group("mecha")

	func is_player() -> bool:
		return true

	func entering_building(_near: bool) -> void:
		pass

	func entered_building() -> void:
		pass

	func exited_building() -> void:
		pass


class FakeMecha extends Node2D:
	var is_dead := false

	func _init() -> void:
		add_to_group("mecha")


var _root: Node2D = null


func run_tests() -> void:
	await case("a wall mesh file keeps its channels", _test_wall_file)
	await case("footprints answer heights and styles", _test_footprints)
	await case("the field tells its materials every building's height", _test_info_texture)
	await case("the materials follow the camera and the player", _test_follow)
	await case("a seen body gets a hole, an unseen one none", _test_holes)
	await case("the built Helwan map stands up", _test_built_map)


func before_each() -> void:
	if is_instance_valid(_root):
		_root.queue_free()
		await wait_frames(2)
	_root = Node2D.new()
	add_child(_root)
	DirAccess.make_dir_recursive_absolute(DIR)


func _test_wall_file() -> void:
	var a := Vector2(100, 200)
	var b := Vector2(340, 200)
	var verts := PackedVector2Array([a, b, b, a])
	var greys := PackedFloat32Array([0.8, 0.8, 0.8, 0.8])
	var alphas := PackedFloat32Array([1.0, 1.0, 1.0, 1.0])
	var indices := PackedInt32Array([0, 1, 2, 0, 2, 3])
	var channels := [Vector4(7, 0, 0.25, 0.75), Vector4(7, 3, 0.25, 0.75), Vector4(7, TOP_FLAG + 3, 0.25, 0.75),
			Vector4(7, TOP_FLAG, 0.25, 0.75)]
	var path := DIR + "walls_0_0.bin"
	check_eq(MapMeshFile.write_mesh(path, verts, greys, alphas, indices, MapMeshFile.WALL, channels), OK,
			"the synthetic file is written")
	var mesh := MapMeshFile.load_mesh(path)
	if not check(mesh != null and mesh.get_surface_count() == 1, "it loads as one surface"):
		return
	check_eq(int(mesh.get_meta("triangles", 0)), 2, "of two triangles")
	var arrays := mesh.surface_get_arrays(0)
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	check_eq((arrays[Mesh.ARRAY_VERTEX] as PackedVector2Array).size(), 4, "with four vertices")
	check(uvs[0] == Vector2(7, 0) and uvs[1] == Vector2(7, 3), "the ground vertices carry the id and the bay coordinate")
	check(uvs[2] == Vector2(7, TOP_FLAG + 3) and uvs[3] == Vector2(7, TOP_FLAG), "the top vertices the top flag as well")
	check(absf(colors[0].r - 0.8) < 0.003, "COLOR.r is the face's shade (%f)" % colors[0].r)
	check(absf(colors[0].g - 0.25) < 0.003, "COLOR.g the bay width (%f)" % colors[0].g)
	check(absf(colors[0].b - 0.75) < 0.003, "COLOR.b the face's direction (%f)" % colors[0].b)


func _footprints(heights: Array, styles: Array, states: Array = []) -> BuildingFootprints:
	var footprints := BuildingFootprints.new()
	footprints.points = PackedVector2Array(A + B)
	footprints.starts = PackedInt32Array([0, 4, 8])
	footprints.state = PackedByteArray(states)
	footprints.height = PackedFloat32Array(heights)
	footprints.style = PackedByteArray(styles)
	return footprints


func _test_footprints() -> void:
	var fp := _footprints([10.4, 0.0], [BuildingFootprints.BALCONY, BuildingFootprints.PLAIN])
	check(fp.has_heights(), "a map with a height per building has heights")
	check(is_equal_approx(fp.height_of(0), 10.4) and fp.height_of(1) == 0.0, "and answers each building's")
	check_eq(fp.style_of(0), BuildingFootprints.BALCONY, "and its wall style")
	check_eq(BuildingFootprints.STYLE_NAMES.size(), BuildingFootprints.BLANK + 1, "every style has a name")
	var flat := _footprints([], [])
	check(not flat.has_heights(), "a map without them has none")
	check(flat.height_of(1) == 0.0 and flat.style_of(1) == BuildingFootprints.PLAIN, "and every building is flat and plain")
	var image := fp.info_image()
	check_eq(image.get_size(), Vector2i(BuildingFootprints.INFO_WIDTH, 1), "the info image has one row for two buildings")
	check(is_equal_approx(image.get_pixel(0, 0).r, 10.4) and image.get_pixel(1, 0).r == 0.0, "with each one's height")
	check_eq(roundi(image.get_pixel(0, 0).g), BuildingFootprints.BALCONY, "and wall style")
	var many := BuildingFootprints.new()
	many.starts.resize(BuildingFootprints.INFO_WIDTH + 2)
	check_eq(many.info_image().get_height(), 2, "one building more than a row holds takes a second row")


# A field over buildings A and B with the roof and wall materials on two
# layers, each with one chunk.
func _field(fp: BuildingFootprints) -> BuildingField:
	var field := BuildingField.new()
	field.footprints = fp
	field.roof_material = ShaderMaterial.new()
	field.roof_material.shader = ROOF_SHADER
	field.wall_material = ShaderMaterial.new()
	field.wall_material.shader = WALL_SHADER
	for pair in [["Walls", field.wall_material], ["Roofs", field.roof_material]]:
		var layer := Node2D.new()
		layer.name = pair[0]
		layer.material = pair[1]
		var chunk := ChunkMesh.new()
		chunk.bounds = Rect2(0, 0, 1400, 400)
		chunk.use_parent_material = true
		layer.add_child(chunk)
		_root.add_child(layer)
	_root.add_child(field)
	return field


func _test_info_texture() -> void:
	var field := _field(_footprints([10.4, 22.4], [BuildingFootprints.BALCONY, BuildingFootprints.GLASS],
			[BuildingFootprints.INTACT, BuildingFootprints.DAMAGED]))
	await wait_frames(2)
	check(field.has_heights(), "the field has heights")
	check(is_equal_approx(field.height_of(1), 22.4), "and answers a building's")
	check_eq(field.height_layers().size(), 2, "it finds the walls and the roofs layer")
	for mat in [field.roof_material, field.wall_material]:
		var info := mat.get_shader_parameter("info_tex") as Texture2D
		if not check(info != null, "the material has the info texture"):
			return
		var image := info.get_image()
		var texel := image.get_pixel(1, 0)
		check(is_equal_approx(texel.r, 22.4), "building 1's texel has its height (%f)" % texel.r)
		check_eq(roundi(texel.g), BuildingFootprints.GLASS, "its wall style")
		check(texel.b > 0.1 and texel.b < 0.4, "a wall tone (%f)" % texel.b)
		check(is_equal_approx(image.get_pixel(0, 0).r, 10.4), "and building 0's its own")
		check(image.get_pixel(2, 0).r == 0.0, "a texel past the last building is flat")
		check_eq(float(mat.get_shader_parameter("eye_m")), TallsLean.EYE_M, "the eye is the talls' eye")
		check(mat.get_shader_parameter("fade_tex") != null and bool(mat.get_shader_parameter("use_fade")),
				"and it fades with the roofs")
		check_eq(mat.get_shader_parameter("view_lean"), false, "and the field, not the view, gives the lean's centre")
	var intact := BuildingFootprints.wall_tone(3, BuildingFootprints.WINDOWS, BuildingFootprints.INTACT)
	var damaged := BuildingFootprints.wall_tone(3, BuildingFootprints.WINDOWS, BuildingFootprints.DAMAGED)
	check(damaged < intact, "a damaged building's walls are darker")
	var flat := _field(_footprints([], []))
	await wait_frames(2)
	check(not flat.has_heights(), "a field over a map with no heights has none")
	check(flat.height_of(0) == 0.0, "and its buildings are flat")


func _test_follow() -> void:
	var field := _field(_footprints([10.4, 22.4], [1, 3]))
	var roof := field.roof_material
	var wall := field.wall_material
	await wait_frames(2)
	check(not bool(roof.get_shader_parameter("lean")), "with no camera the buildings stand flat")
	var cam := Camera2D.new()
	cam.position = Vector2(700, 600)
	cam.offset = Vector2(200, -100)
	cam.zoom = Vector2(0.5, 0.5)
	_root.add_child(cam)
	cam.make_current()
	var player := FakePlayer.new()
	player.position = Vector2(600, 700)
	_root.add_child(player)
	await wait_frames(4)
	for mat in [roof, wall]:
		check(bool(mat.get_shader_parameter("lean")), "with a camera they lean")
		var centre: Vector2 = mat.get_shader_parameter("camera_centre")
		check(centre.distance_to(Vector2(900, 500)) < 0.5, "away from the screen's centre, pan included (%s)" % str(centre))
		var hole: Vector2 = mat.get_shader_parameter("reveal_centre")
		check(hole.is_equal_approx(player.global_position), "and open a hole over the player (%s)" % str(hole))
		check_eq(float(mat.get_shader_parameter("reveal_radius")), field.player_hole_radius, "of the export's radius")
	player.position = Vector2(-300, 900)
	cam.offset = Vector2.ZERO
	await wait_frames(4)
	check((roof.get_shader_parameter("camera_centre") as Vector2).distance_to(Vector2(700, 600)) < 0.5,
			"a new pan moves the centre")
	check((wall.get_shader_parameter("reveal_centre") as Vector2).is_equal_approx(Vector2(-300, 900)),
			"and the hole follows the player")


func _ghosts(mat: ShaderMaterial) -> Array:
	var out := []
	var packed: PackedVector3Array = mat.get_shader_parameter("ghosts")
	for i in int(mat.get_shader_parameter("ghost_count")):
		out.append(packed[i])
	return out


func _test_holes() -> void:
	var field := _field(_footprints([10.4, 22.4], [1, 3]))
	var cam := Camera2D.new()
	cam.position = Vector2(700, 600)
	_root.add_child(cam)
	cam.make_current()
	var player := FakePlayer.new()
	player.position = Vector2(700, 600)
	_root.add_child(player)
	var seen := FakeMecha.new()
	seen.position = Vector2(900, 500)
	_root.add_child(seen)
	var dim := FakeMecha.new()
	dim.position = Vector2(500, 700)
	dim.modulate.a = 0.4
	_root.add_child(dim)
	var unseen := FakeMecha.new()
	unseen.position = Vector2(700, 300)
	unseen.modulate.a = 0.0
	_root.add_child(unseen)
	var dead := FakeMecha.new()
	dead.position = Vector2(800, 800)
	dead.is_dead = true
	_root.add_child(dead)
	var far := FakeMecha.new()
	far.position = Vector2(60000, 600)
	_root.add_child(far)
	await wait_seconds(BuildingReveal.LIST_TIME * 3.0)
	for mat in [field.roof_material, field.wall_material]:
		var ghosts := _ghosts(mat)
		check_eq(ghosts.size(), 2, "two bodies get a hole: not the unseen, the dead or the far one")
		var weights := {}
		for g in ghosts:
			weights[Vector2(g.x, g.y)] = g.z
		check(is_equal_approx(weights.get(Vector2(900, 500), -1.0), 1.0), "the seen body a full one")
		check(is_equal_approx(weights.get(Vector2(500, 700), -1.0), 0.4), "the fading body one by its alpha")
	# More unseen bodies than the shaders hold, all nearer the screen's centre
	# than the two the player sees.
	var extras: Array[Node2D] = []
	for i in BuildingReveal.MAX + 6:
		var extra := FakeMecha.new()
		extra.position = Vector2(700 + i * 5, 600)
		extra.modulate.a = 0.0
		_root.add_child(extra)
		extras.append(extra)
	await wait_seconds(BuildingReveal.LIST_TIME * 3.0)
	check_eq(_ghosts(field.roof_material).size(), 2, "a crowd of unseen bodies takes no hole from the seen ones")
	for extra in extras:
		extra.modulate.a = 1.0
	await wait_seconds(BuildingReveal.LIST_TIME * 3.0)
	check_eq(_ghosts(field.roof_material).size(), BuildingReveal.MAX, "never more holes than the shader holds")


# The id of each triangle's building and the triangles' heights, in draw
# order.
# The level of each triangle of a roofs mesh, in draw order: its building's
# height plus its highest rise above the roof (minus UV.y, where that is
# below 0), 0 for a building without a height.
func _roof_levels(mesh: ArrayMesh, fp: BuildingFootprints) -> PackedFloat32Array:
	var arrays := mesh.surface_get_arrays(0)
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var out := PackedFloat32Array()
	@warning_ignore("integer_division")
	out.resize(idx.size() / 3)
	for t in out.size():
		var id := uvs[idx[t * 3]].x
		var level := fp.height_of(int(id + 0.5)) if id >= 0.0 else 0.0
		if level > 0.0:
			var rise := 0.0
			for k in 3:
				rise = maxf(rise, -uvs[idx[t * 3 + k]].y)
			level += rise
		out[t] = level
	return out


# How many vertices of a roofs mesh stand above their roof, and the highest
# rise among them (m).
func _roof_rises(mesh: ArrayMesh) -> Array:
	var uvs: PackedVector2Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var raised := 0
	var highest := 0.0
	for uv in uvs:
		raised += int(uv.y < 0.0)
		highest = maxf(highest, -uv.y)
	return [raised, highest]


func _test_built_map() -> void:
	var fp := load(MAP_DIR + "footprints.res") as BuildingFootprints
	if not check(fp != null and fp.has_heights(), "the map's footprints have heights"):
		return
	var n := fp.count()
	var ruins_up := 0
	var standing := 0
	var up := 0
	var bad_style := 0
	var too_high := 0
	for i in n:
		var h := fp.height_of(i)
		if fp.state_of(i) >= BuildingFootprints.GUTTED:
			ruins_up += int(h > 0.0)
			continue
		standing += 1
		up += int(h > 0.0)
		bad_style += int(fp.style_of(i) > BuildingFootprints.BLANK)
		too_high += int(h > TallsLean.MAX_HEIGHT_M)
	check_eq(ruins_up, 0, "no gutted or collapsed building has a height")
	check(up > standing * 0.95, "nearly every standing building has one (%d of %d)" % [up, standing])
	check_eq(bad_style, 0, "every wall style is a known one")
	check_eq(too_high, 0, "no building is higher than the lean allows")
	var info := load(MAP_DIR + "building_info.res") as Texture2D
	if check(info != null, "the map has its building info texture"):
		var image := info.get_image()
		var wrong := 0
		for i in range(0, n, 97):
			@warning_ignore("integer_division")
			var texel := image.get_pixel(i % BuildingFootprints.INFO_WIDTH, i / BuildingFootprints.INFO_WIDTH)
			wrong += int(not is_equal_approx(texel.r, fp.height_of(i)) or roundi(texel.g) != fp.style_of(i))
		check_eq(wrong, 0, "with the footprints' heights and wall styles")
	var roofs_seen := 0
	var walls_seen := 0
	var raised := 0
	var highest := 0.0
	for chunk in ["5_5", "2_7", "8_3"]:
		var roofs := load(MAP_DIR + "roofs_%s.res" % chunk) as ArrayMesh
		if roofs != null and roofs.get_surface_count() > 0:
			roofs_seen += 1
			var levels := _roof_levels(roofs, fp)
			var drops := 0
			for t in range(1, levels.size()):
				drops += int(levels[t] < levels[t - 1])
			check_eq(drops, 0, "roofs_%s draws its roofs lowest first (%d triangles)" % [chunk, levels.size()])
			var rises := _roof_rises(roofs)
			raised += rises[0]
			highest = maxf(highest, rises[1])
		var walls := load(MAP_DIR + "walls_%s.res" % chunk) as ArrayMesh
		if walls == null or walls.get_surface_count() == 0:
			continue
		walls_seen += 1
		var arrays := walls.surface_get_arrays(0)
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var flat := 0
		var tops := 0
		var edges := {}
		for uv in uvs:
			flat += int(fp.height_of(int(uv.x + 0.5)) <= 0.0)
			tops += int(uv.y >= TOP_FLAG * 0.5)
			edges[int(uv.x + 0.5)] = edges.get(int(uv.x + 0.5), 0) + 1
		check_eq(flat, 0, "walls_%s has walls only for buildings with a height" % chunk)
		check_eq(tops * 2, uvs.size(), "half its vertices are tops")
		var short := 0
		for id in edges:
			short += int(edges[id] > fp.polygon(id).size() * 4)
		check_eq(short, 0, "and no building has more quads than edges")
	check(roofs_seen > 0 and walls_seen > 0, "roof and wall chunks were found (%d, %d)" % [roofs_seen, walls_seen])
	check(raised > 0, "roof items stand above their roofs (%d vertices)" % raised)
	check(highest > 1.0 and highest <= 6.0, "by a few metres at most (%.1f)" % highest)
	var scene := load("res://database/maps/helwan_generated.tscn") as PackedScene
	if not check(scene != null, "the generated scene loads"):
		return
	var state := scene.get_state()
	var walls_at := -1
	var roofs_at := -1
	var field_has_walls := false
	var layers_with_info := 0
	for i in state.get_node_count():
		var path := str(state.get_node_path(i))
		if path == "./City/Walls" or path == "./City/Roofs":
			for p in state.get_node_property_count(i):
				if state.get_node_property_name(i, p) == "material":
					var mat := state.get_node_property_value(i, p) as ShaderMaterial
					layers_with_info += int(mat != null and mat.get_shader_parameter("info_tex") == info and info != null)
		if path == "./City/Walls":
			walls_at = i
		elif path == "./City/Roofs":
			roofs_at = i
		elif state.get_node_name(i) == "BuildingField":
			for p in state.get_node_property_count(i):
				if state.get_node_property_name(i, p) == "wall_material":
					field_has_walls = state.get_node_property_value(i, p) != null
	check(walls_at >= 0 and roofs_at > walls_at, "the scene's walls layer is drawn before its roofs layer")
	check(field_has_walls, "and the BuildingField has the wall material")
	check_eq(layers_with_info, 2, "both layers' materials have the info texture, for the editor")
