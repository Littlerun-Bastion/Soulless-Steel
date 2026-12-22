extends CanvasLayer

signal finished

@onready var BlockScreen = $BlockScreen
@onready var CommandLine = $CommandLine
@onready var BlurScreen = $BlurScreen
@onready var VCREffect = $VCREffect
@onready var VCREffect2 = $VCREffect2

var sound_repeat_time = 0.1
var sound_tick = 0.0

var active = false
var play_sound = false

# Automated tests (game/test) turn this on so nothing they trigger changes the
# scene under them: transition_to only records where it would have gone.
var capture_only := false
var captured: Array[String] = []

func _ready():
	BlockScreen.hide()
	BlurScreen.hide()
	VCREffect.hide()
	VCREffect2.hide()
	
func _process(dt):
	if play_sound:
		if sound_tick >= sound_repeat_time:
			AudioManager.play_sfx("rapid_beep")
			sound_tick = 0.0
		else:
			sound_tick += dt

func _start_loading(scene_path: String) -> bool:
	return ResourceLoader.exists(scene_path) and ResourceLoader.load_threaded_request(scene_path) == OK


func _loaded_scene(scene_path: String, started: bool) -> PackedScene:
	if not started:
		return null
	return ResourceLoader.load_threaded_get(scene_path) as PackedScene


## Leaves for a scene: black, `command` typed on the MechOS command line while
## it loads, then the new scene through a flash of static. A scene that opens
## with a boot (is_booting) is cut to straight away. With "" nothing is typed
## or heard.
func transition_to(scene_path: String, command: String):
	if capture_only:
		captured.append(scene_path)
		return
	if active:
		return
	active = true
	var loading := _start_loading(scene_path)
	
	MechOS.close_all()
	BlockScreen.show()
	BlockScreen.color = Color.BLACK
	BlockScreen.color.a = 0.0
	var tween = create_tween()
	tween.tween_property(BlockScreen, "color:a", 1.0, .1)
	
	await tween.finished
	play_sound = command != ""
	VCREffect2.visible = command != ""
	CommandLine.display(command)
	
	await CommandLine.finished
	
	var packed := _loaded_scene(scene_path, loading)
	if packed != null:
		get_tree().change_scene_to_packed(packed)
	else:
		get_tree().change_scene_to_file(scene_path)
	if command != "":
		AudioManager.play_sfx("low_tone")
	
	await get_tree().process_frame
	
	play_sound = false
	VCREffect2.hide()
	if _opens_with_a_boot(get_tree().current_scene):
		BlockScreen.hide()
		emit_signal("finished")
		active = false
		return
	BlockScreen.color = Color.WHITE
	BlurScreen.show()
	VCREffect.show()
	tween = create_tween()
	tween.tween_property(BlockScreen, "color:a", 0.0, .8)
	tween.parallel().tween_method(set_blur_value, 5.0, 0.0, .8)
	set_noise_value(10)
	tween.parallel().tween_method(set_noise_value, 10.0, 2000.0, .8).set_delay(.2)
	
	await tween.finished
	
	BlockScreen.hide()
	BlurScreen.hide()
	VCREffect.hide()
	
	emit_signal("finished")
	active = false


func _opens_with_a_boot(scene: Node) -> bool:
	return scene != null and scene.has_method("is_booting") and scene.is_booting()


func set_blur_value(value: float):
	BlurScreen.material.set_shader_parameter("lod", value)


func set_noise_value(value: float):
	VCREffect.material.set_shader_parameter("noiseQuality", value);
