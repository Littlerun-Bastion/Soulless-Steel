class_name Profiles
extends Control

const SCENE_PATH := "res://game/start_menu/Profiles.tscn"
const HUD_THEME := preload("res://game/ui/HUDFont.tres")
const BUTTONS_THEME := preload("res://game/customizer_buttons_theme.tres")
const INTRO := preload("res://game/start_menu/Intro.gd")

@export var slot_images: Array[Texture2D] = []

var cards: Array[ProfileSlotCard] = []
var back_button := Button.new()
var quit_button := Button.new()


func _ready() -> void:
	theme = HUD_THEME
	ShaderEffects.reset_shader_effect("main_menu")

	var layout := VBoxContainer.new()
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_theme_constant_override("separation", 48)
	add_child(layout)

	var title := Label.new()
	title.text = "PILOT PROFILES"
	title.add_theme_font_size_override("font_size", 56)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(title)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 40)
	layout.add_child(row)
	for n in range(1, FileManager.SLOT_COUNT + 1):
		var card := ProfileSlotCard.new()
		card.setup(n, slot_images[n - 1] if n <= slot_images.size() else null)
		card.load_requested.connect(_on_load_requested)
		card.create_requested.connect(_on_create_requested)
		card.changed.connect(_refresh)
		row.add_child(card)
		cards.append(card)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	layout.add_child(buttons)
	back_button.text = "Back"
	back_button.theme = BUTTONS_THEME
	back_button.pressed.connect(_on_back_pressed)
	buttons.add_child(back_button)
	quit_button.text = "Quit"
	quit_button.theme = BUTTONS_THEME
	quit_button.pressed.connect(_on_quit_pressed)
	buttons.add_child(quit_button)
	_refresh()


func _refresh() -> void:
	for card in cards:
		card.refresh()
	back_button.disabled = not FileManager.profile_loaded


func _on_load_requested(n: int) -> void:
	if not FileManager.use_slot(n):
		_refresh()
		return
	_leave()


func _on_create_requested(n: int, callsign: String) -> void:
	if not FileManager.create_slot(n, callsign):
		_refresh()
		return
	StoryDirector.set_flag(Onboarding.DONE_FLAG, false)
	_leave()


# With a profile loaded the page was opened from the hub, so it goes back
# there, even with the onboarding still to do.
func _on_back_pressed() -> void:
	if not FileManager.profile_loaded:
		return
	AudioManager.play_sfx("back")
	TransitionManager.transition_to(Home.SCENE_PATH, "Returning to main system...")


func _on_quit_pressed() -> void:
	AudioManager.play_sfx("back")
	FileManager.save_and_quit()


func _leave() -> void:
	TransitionManager.transition_to(INTRO.first_scene(), "Booting System.........")
