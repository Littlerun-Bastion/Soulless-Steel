extends CanvasLayer

const ACTIVE = true
const MARKER = preload("res://game/debug/Marker.tscn")

@onready var Markers = $Markers

var debug_settings = {
	"window": false,
	"navigation": false,
	"enemy_state": true,
	"debug_loadout": false,
	"player_zoom": false,
	"ai_behaviour": false,
	"go_to_mode": false,
	"skip_intro": false,
	"disable_projectiles_light": false,
	"use_debug_cam": false,
	"draw_debug_lines": false,
	"ai_overlay": false,  # per NPC: target, last-known position and destination
	"ai_log": false,  # prints AICombatLog summaries (shot distances, stuck events)
	"all_contacts": false,  # the HUD draws every mecha's contacts (HudContacts)
	"verbose_logging": true,  # gates diagnostic prints (ExpeditionDirector metrics, etc.)
	"distant_tier_m": 500.0,  # NPCs this far (m) from anything that could see them run in the distant tier (Enemy); 0 = off
	"entity_camps": true,  # Expedition Entities wait off the map in camps until someone could notice them (CampField); off = all on the map from the start
}


# The one test action that stays in an exported game: the weapon picker of
# the arena the main menu opens (TestArena).
const PLAYER_KEYS := ["debug_5"]


func _ready() -> void:
	if not OS.is_debug_build():
		disable_debug_keys()


## Takes the keys off every test action (debug_1 and so on: free camera,
## damage, self-destruct, free items...), so an exported game has none of
## them. They work in the editor and in debug builds.
static func disable_debug_keys() -> void:
	for action in InputMap.get_actions():
		if str(action).begins_with("debug_") and not str(action) in PLAYER_KEYS:
			InputMap.action_erase_events(action)


func get_setting(mode):
	assert(debug_settings.has(mode),"Not a valid debug mode:" + str(mode))
	if ACTIVE:
		return debug_settings[mode]
	return false


func window_debug_mode():
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2(1080, 600)


func create_marker(pos, color:= Color.WHITE, scale_mod := 1.0):
	if get_setting("verbose_logging"):
		print("Creating marker at ", pos, " with color ", str(color))
	var marker = MARKER.instantiate()
	Markers.add_child(marker)
	marker.global_position = pos
	marker.modulate = color
	marker.scale *= scale_mod
	
	
	return marker
	
	
