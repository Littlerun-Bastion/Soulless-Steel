extends TestSuite

const SCENE := "res://game/start_menu/Exiting.tscn"
const MISSING := "res://game/no_such_scene.tscn"


func run_tests() -> void:
	await case("a transition reads its scene in the background", _test_background_read)
	await case("a scene that can't be read falls back to the plain change", _test_missing)


func _test_background_read() -> void:
	var started: bool = TransitionManager._start_loading(SCENE)
	check(started, "the read starts")
	check(ResourceLoader.load_threaded_get_status(SCENE) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE, "on a loader thread")
	var packed: PackedScene = TransitionManager._loaded_scene(SCENE, started)
	check(packed != null and packed.resource_path == SCENE, "and hands back the scene")


func _test_missing() -> void:
	var started: bool = TransitionManager._start_loading(MISSING)
	check(not started, "nothing to read")
	check(TransitionManager._loaded_scene(MISSING, started) == null, "so the change goes by path")
