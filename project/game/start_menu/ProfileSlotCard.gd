class_name ProfileSlotCard
extends PanelContainer

signal load_requested(slot: int)
signal create_requested(slot: int, callsign: String)
signal changed

enum Mode {IDLE, NAMING, RENAMING, DELETING}

const BUTTONS_THEME := preload("res://game/customizer_buttons_theme.tres")
const IMAGE_SIZE := 192.0
const CARD_WIDTH := 460.0

var slot := 0
var mode := Mode.IDLE

var image := TextureRect.new()
var slot_label := Label.new()
var in_use_label := Label.new()
var callsign_label := Label.new()
var details_label := Label.new()
var load_button := Button.new()
var new_button := Button.new()
var rename_button := Button.new()
var delete_button := Button.new()
var prompt_label := Label.new()
var name_edit := LineEdit.new()
var confirm_button := Button.new()
var confirm_delete_button := Button.new()
var cancel_button := Button.new()

var _actions := HBoxContainer.new()
var _prompt := VBoxContainer.new()


func setup(n: int, texture: Texture2D) -> void:
	slot = n
	image.texture = texture
	slot_label.text = "SLOT %d" % n


func _init() -> void:
	custom_minimum_size.x = CARD_WIDTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.85)
	style.set_border_width_all(2)
	style.border_color = Color.WHITE
	style.set_content_margin_all(24)
	add_theme_stylebox_override("panel", style)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	add_child(box)

	var header := HBoxContainer.new()
	box.add_child(header)
	slot_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(slot_label)
	in_use_label.text = "IN USE"
	header.add_child(in_use_label)

	image.custom_minimum_size = Vector2(IMAGE_SIZE, IMAGE_SIZE)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(image)

	callsign_label.add_theme_font_size_override("font_size", 40)
	callsign_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	callsign_label.clip_text = true
	box.add_child(callsign_label)
	details_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details_label.modulate.a = 0.7
	box.add_child(details_label)

	_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions.add_theme_constant_override("separation", 12)
	box.add_child(_actions)
	for entry in [[load_button, "Load", _on_load], [new_button, "New Pilot", _on_new],
			[rename_button, "Rename", _on_rename], [delete_button, "Delete", _on_delete]]:
		_add_button(_actions, entry[0], entry[1], entry[2])

	box.add_child(_prompt)
	prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_child(prompt_label)
	name_edit.max_length = PlayerProgress.MAX_CALLSIGN_LENGTH
	name_edit.placeholder_text = "Callsign"
	name_edit.theme = BUTTONS_THEME
	name_edit.text_submitted.connect(func(_text): _on_confirm())
	_prompt.add_child(name_edit)
	var prompt_buttons := HBoxContainer.new()
	prompt_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	prompt_buttons.add_theme_constant_override("separation", 12)
	_prompt.add_child(prompt_buttons)
	_add_button(prompt_buttons, confirm_button, "Confirm", _on_confirm)
	_add_button(prompt_buttons, confirm_delete_button, "Delete", _on_confirm_delete)
	_add_button(prompt_buttons, cancel_button, "Cancel", _on_cancel)


func _ready() -> void:
	refresh()


func refresh() -> void:
	var summary := FileManager.slot_summary(slot)
	var filled := not summary.is_empty()
	# Its save can't be read: it can only be deleted, which archives it.
	var damaged := not filled and FileManager.is_slot_damaged(slot)
	var in_use := filled and slot == FileManager.slot and FileManager.profile_loaded
	if filled:
		callsign_label.text = summary.callsign
		details_label.text = _details(summary)
	else:
		callsign_label.text = "DAMAGED" if damaged else "EMPTY"
		details_label.text = "This save can't be read" if damaged else "No pilot"
	image.modulate.a = 1.0 if filled else 0.3
	in_use_label.visible = in_use
	_actions.visible = mode == Mode.IDLE
	load_button.visible = filled and not in_use
	new_button.visible = not filled and not damaged
	rename_button.visible = filled
	delete_button.visible = filled or damaged
	_prompt.visible = mode != Mode.IDLE
	name_edit.visible = mode == Mode.NAMING or mode == Mode.RENAMING
	confirm_button.visible = name_edit.visible
	confirm_delete_button.visible = mode == Mode.DELETING
	match mode:
		Mode.NAMING:
			prompt_label.text = "New pilot's callsign"
		Mode.RENAMING:
			prompt_label.text = "New callsign"
		Mode.DELETING:
			prompt_label.text = "Delete this pilot? A copy goes to the archive."


func _details(summary: Dictionary) -> String:
	var text := "%d CT" % int(summary.money)
	var time = summary.get("time")
	if time is Dictionary and time.has("year"):
		text += "  ·  %04d-%02d-%02d %02d:%02d" % [int(time.year), int(time.month), int(time.day),
				int(time.get("hour", 0)), int(time.get("minute", 0))]
	return text


func _add_button(parent: Node, button: Button, text: String, action: Callable) -> void:
	button.text = text
	button.theme = BUTTONS_THEME
	button.pressed.connect(action)
	parent.add_child(button)


func _set_mode(value: Mode) -> void:
	mode = value
	refresh()
	if name_edit.visible and name_edit.is_inside_tree():
		name_edit.grab_focus()


func _on_load() -> void:
	AudioManager.play_sfx("confirm")
	load_requested.emit(slot)


func _on_new() -> void:
	AudioManager.play_sfx("select")
	name_edit.text = ""
	_set_mode(Mode.NAMING)


func _on_rename() -> void:
	AudioManager.play_sfx("select")
	name_edit.text = callsign_label.text
	_set_mode(Mode.RENAMING)


func _on_delete() -> void:
	AudioManager.play_sfx("back")
	_set_mode(Mode.DELETING)


func _on_confirm() -> void:
	var callsign := PlayerProgress.clean_callsign(name_edit.text)
	if callsign == "":
		AudioManager.play_sfx("back")
		return
	AudioManager.play_sfx("confirm")
	if mode == Mode.NAMING:
		mode = Mode.IDLE
		create_requested.emit(slot, callsign)
	elif mode == Mode.RENAMING:
		FileManager.rename_slot(slot, callsign)
		_set_mode(Mode.IDLE)
		changed.emit()


func _on_confirm_delete() -> void:
	AudioManager.play_sfx("confirm")
	FileManager.delete_slot(slot)
	_set_mode(Mode.IDLE)
	changed.emit()


func _on_cancel() -> void:
	AudioManager.play_sfx("back")
	_set_mode(Mode.IDLE)
