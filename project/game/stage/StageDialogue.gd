class_name StageDialogue
extends CanvasLayer

## A scene's lines: a MechOS comms window in the bottom bar, the speaker in
## its title bar beside the key that moves the line on. An instruction for the
## player (say() with expects_input off) is drawn brighter and has no key.

const THEME := preload("res://game/ui/mech_os/MechTheme.tres")
## Over the CRT effect, so a line stays readable while a damaged SAV's screen
## tears.
const DIALOGUE_LAYER := 101
const BOTTOM_GAP := 6.0
const MIN_WIDTH := 620.0
const MAX_WIDTH_RATIO := 0.7
## An instruction shares the screen with the HUD: it stays right of the
## status gauges (HudStatus).
const HUD_CLEAR_OF := 712.0
const TITLE_HEIGHT := 32.0
const CHANNEL := "COMMS //"
const ADVANCE_ACTION := "interact"

## Characters a second.
@export var reveal_speed := 28.0

var _box: PanelContainer
var _speaker: Label
var _body: Label
var _hint: Label
var _revealing := false
var _expects_input := true


func _ready() -> void:
	layer = DIALOGUE_LAYER
	_build()
	clear()
	get_viewport().size_changed.connect(_layout)


func say(speaker_name: String, text: String, expects_input := true) -> void:
	_expects_input = expects_input
	_speaker.text = speaker_name
	_body.text = text
	_body.theme_type_variation = &"LabelSpeech" if expects_input else &"LabelSpeechBright"
	_hint.text = "[%s] NEXT" % MechUI.key_name(ADVANCE_ACTION)
	_body.visible_ratio = 0.0
	_revealing = text != ""
	_hint.visible = false
	_box.visible = true
	_layout()


func is_revealing() -> bool:
	return _revealing


func finish_reveal() -> void:
	_body.visible_ratio = 1.0
	_revealing = false
	_hint.visible = _expects_input


func clear() -> void:
	_revealing = false
	_box.visible = false
	_speaker.text = ""
	_body.text = ""
	_hint.visible = false


func get_box() -> PanelContainer:
	return _box


func get_body_label() -> Label:
	return _body


func get_speaker_label() -> Label:
	return _speaker


func get_hint_label() -> Label:
	return _hint


func _build() -> void:
	_box = MechUI.pane(&"CommsWindow")
	_box.name = "Box"
	_box.theme = THEME
	_box.anchor_left = 0.5
	_box.anchor_right = 0.5
	_box.anchor_top = 1.0
	_box.anchor_bottom = 1.0
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_box)

	var column := MechUI.vbox(&"TightStack")
	_box.add_child(column)
	var title := MechUI.hbox()
	title.custom_minimum_size.y = TITLE_HEIGHT
	column.add_child(MechUI.pane(&"CommsTitle", title))
	title.add_child(_make_label("Channel", &"LabelMeta", CHANNEL))
	_speaker = _make_label("Speaker", &"WindowTitle")
	_speaker.uppercase = true
	_speaker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_child(_speaker)
	_hint = _make_label("Hint", &"LabelMeta")
	title.add_child(_hint)

	var margin := MarginContainer.new()
	margin.theme_type_variation = &"CommsBody"
	column.add_child(margin)
	_body = _make_label("Body", &"LabelSpeech")
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	margin.add_child(_body)
	_box.add_child(FocusBrackets.new())
	MechUI.ignore_mouse(_box)
	_layout()


func _make_label(label_name: String, variation: StringName, text := "") -> Label:
	var label := MechUI.label(variation, text)
	label.name = label_name
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


func _layout() -> void:
	var screen := get_viewport().get_visible_rect().size
	var natural := _body.get_theme_font("font").get_string_size(_body.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _body.get_theme_font_size("font_size")).x + 1.0
	_body.custom_minimum_size.x = clampf(natural, MIN_WIDTH, screen.x * MAX_WIDTH_RATIO)
	var width := _box.get_combined_minimum_size().x
	var shift := 0.0 if _expects_input else maxf(HUD_CLEAR_OF - (screen.x - width) / 2.0, 0.0)
	_box.offset_left = shift
	_box.offset_right = shift
	_box.offset_top = -BOTTOM_GAP
	_box.offset_bottom = -BOTTOM_GAP
	_box.reset_size()


func _process(dt: float) -> void:
	if not _revealing:
		return
	_body.visible_ratio = minf(_body.visible_ratio + dt * reveal_speed / maxf(_body.text.length(), 1.0), 1.0)
	if _body.visible_ratio >= 1.0:
		finish_reveal()
