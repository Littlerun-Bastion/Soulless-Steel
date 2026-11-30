extends MechWindow
class_name SimulatorWindow

## SIM: the modes that aren't an expedition, each a row with what it is and
## a button that leaves the hub for it. Home only (the hub's Simulator
## building opens it too).
##   TEST ARENA   the test arena, in the current mecha
##   OBSERVER     the observer arena: NPCs to watch, no mecha needed
##   ONBOARDING   the onboarding again
## A mode that puts the current mecha on a map is off while a required part
## is missing.

const MODES := [
	{"id": "test_arena", "name": "TEST ARENA", "note": "A walled range to try a build in. Nothing is at stake.",
		"scene": "res://game/arena/TestArena.tscn", "loading": "Loading Test Arena...", "needs_mecha": true},
	{"id": "observer", "name": "OBSERVER", "note": "Watch NPCs fight, from above. No mecha needed.",
		"scene": "res://game/arena/ObserverArena.tscn", "loading": "Loading Observer Arena...", "needs_mecha": false},
	{"id": "onboarding", "name": "ONBOARDING", "note": "The first wake-up again. Nothing is at stake.",
		"scene": "res://game/onboarding/Onboarding.tscn", "loading": "Rebooting System...", "needs_mecha": false},
]

## Mode id -> its button.
var buttons := {}
var _blocked_label: Label
var _blocked_box: PanelContainer


func _ready() -> void:
	super()
	content.theme_type_variation = &"WindowContentFlush"
	var stack := MechUI.vbox(&"PaneStack")
	content.add_child(stack)
	var area := MechUI.scroll_box(&"StatsColumn")
	stack.add_child(area[0])
	for mode in MODES:
		area[1].add_child(_make_row(mode))
	_blocked_label = MechUI.label(&"AlertCriticalText")
	_blocked_box = MechUI.pane(&"AlertCritical", _blocked_label)
	stack.add_child(MechUI.pane(&"PaneFooter", _blocked_box))
	PlayerProgress.mecha_changed.connect(_refresh.unbind(1))
	_refresh()


## Why the modes that need the mecha are off ("" when they are on).
func get_block_reason() -> String:
	var missing := PlayerProgress.missing_parts(PlayerProgress.get_current_mecha())
	if not missing.is_empty():
		return "! NO %s EQUIPPED" % PlayerProgress.describe_missing_parts(missing)
	return ""


func _make_row(mode: Dictionary) -> Control:
	var group := MechUI.vbox(&"StatGroup")
	var head := MechUI.hbox()
	head.add_child(MechUI.label(&"LabelMetaBright", mode.name))
	head.add_child(MechUI.spacer())
	var button := MechUI.button("ENTER", &"ButtonPrimary")
	button.pressed.connect(_on_enter_pressed.bind(mode))
	head.add_child(button)
	buttons[mode.id] = button
	group.add_child(head)
	group.add_child(HSeparator.new())
	group.add_child(MechUI.label(&"LabelMeta", mode.note, true))
	return group


func _refresh() -> void:
	var reason := get_block_reason()
	_blocked_label.text = reason
	_blocked_box.visible = reason != ""
	for mode in MODES:
		buttons[mode.id].disabled = mode.needs_mecha and reason != ""


func _on_enter_pressed(mode: Dictionary) -> void:
	if mode.needs_mecha and get_block_reason() != "":
		return
	MechLog.write("SIM", "Entering %s" % mode.name.capitalize())
	AudioManager.play_sfx("confirm")
	AudioManager.stop_bgm()
	MechOS.close_all()
	TransitionManager.transition_to(mode.scene, mode.loading)
