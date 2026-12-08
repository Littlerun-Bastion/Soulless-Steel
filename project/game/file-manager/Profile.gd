extends Node

const WINDOW_SIZES = [Vector2(1920, 1080), Vector2(1600, 900),
		Vector2(1366, 768), Vector2(1280, 720), Vector2(2560, 1440), 
		Vector2(3840, 2160)]

const LANGUAGES = [
	{"locale":"en", "name": "English"},
	{"locale":"pt_BR", "name": "Português"},
]

const VERSION := "v0.0.3"
const SHOW_VERSION = true

var options = {
	"master_volume": 0.25,
	"bgm_volume": 1.0,
	"sfx_volume": 1.0,
	"fullscreen": true,
	"window_size": 3,
	"screen_shake": true,
	# On: a shoulder weapon's designator stays within the mecha's look angle.
	# Off: it follows the cursor anywhere in range, dashed outside the look
	# angle, and the weapon waits for the mecha to face it (Player).
	"designator_look_limits": true,
	# On: while the player holds a lock, its head (and light) turns to the
	# target and the body follows the cursor (Player.aim_at). Off: the head
	# follows the cursor too.
	"lock_head_tracking": true,
	# On: salvage in the cargo turns into materials when the player extracts.
	# Parts stay. Needs Recycler Mk II (PlayerProgress.extract_expedition).
	"auto_salvage": false,
	"locale": 0,
	"invert_x": true,
	"invert_y": false,
	"invert_deadzone_angle": 90,
	"anti_aliasing": 2,
}

var controls = {
	"toggle_fullscreen": KEY_F11 
}


# Player progress (money, mecha, inventories) lives in PlayerProgress and story
# position in StoryDirector; this file only packs them into the save.

var leaderboards = {
	"civ-grade": [
		"Grob", "Lady Volk", "Avalynn",
		"Damiran Ghad", "Daerry-l", "AlD0H",
		"Rylan Lira", "Siv Maeck", "Tann",
	],
	"mil-grade": [
		"Rusl Senkou", "Akyra", "Allany-X",
		"Paxt", "Saria III", "Ryker",
		"Briyanna J", "Banca Ghyx", "Haelee Volk"
	],
	"state-of-the-art": [
		"LotterReed", "Nix", "Caerson",
		"Bl4yn3", "Jenzen Jen", "Jadirel",
		"Brayln", "Moargan", "Aeden Lyvl"
	],
}

var _default_options: Dictionary = options.duplicate(true)
var _default_controls: Dictionary = controls.duplicate(true)
var _default_leaderboards: Dictionary = leaderboards.duplicate(true)


func get_locale_idx(locale):
	var idx = 0
	for lang in LANGUAGES:
		if lang.locale == locale:
			return idx
		idx += 1
	push_error("Couldn't find given locale: " + str(locale))


func update_translation():
	TranslationServer.set_locale(LANGUAGES[get_option("locale")].locale)


func get_save_data():
	var data = {
		"time": Time.get_datetime_dict_from_system(),
		"version": VERSION,
		"options": options,
		"controls": controls,
		"leaderboards": leaderboards,
		"debug": Debug.debug_settings,
		"progress": PlayerProgress.get_save_data(),
		"story": StoryDirector.get_save_data(),
		"pilotnet": PilotNet.get_save_data(),
	}
	
	return data


func set_save_data(data):
	if data.version != VERSION:
		#Handle version diff here.
		push_warning("Different save version for profile. Its version: " + str(data.version) + " Current version: " + str(Profile.VERSION)) 
		push_warning("Properly updating to new save version")
		#if data.version == "v0.0.2dev":
		#	data.inventory = inventory 
		push_warning("Profile updated!")
	
	set_data(data, "options", options)
	set_data(data, "controls", controls)
	set_data(data, "leaderboards", leaderboards)
	# Debug settings are dev-only; don't load them from profile so code defaults
	# in Debug.gd always win. (Still saved in get_save_data for inspection.)
	#set_data(data, "debug", Debug.debug_settings)

	if data.has("progress"):
		PlayerProgress.set_save_data(data["progress"])
	else:
		PlayerProgress.set_save_data(PlayerProgress.migrate_legacy_save(data))

	# Before the story: the story's state_changed then shows pilot.net's posts
	# against its loaded read state, so nothing it already showed is new.
	if data.has("pilotnet"):
		PilotNet.set_save_data(data["pilotnet"])

	if data.has("story"):
		StoryDirector.set_save_data(data["story"])

	_apply_settings()


# Puts everything that belongs to a profile back to a new one's, with what
# only lasts the session (the store's cart, the messenger, the log), so
# nothing of one pilot reaches the next. apply_settings: off when a save is
# loaded right after, which applies its own (the window would go fullscreen
# and back).
func reset(apply_settings := true) -> void:
	options = _default_options.duplicate(true)
	controls = _default_controls.duplicate(true)
	leaderboards = _default_leaderboards.duplicate(true)
	MissionManager.current_mission = null
	PlayerProgress.reset()
	PilotNet.reset(false)
	StoryDirector.reset(false)
	Store.reset()
	Messenger.reset()
	MechLog.clear()  # last: the resets above can write to it
	if apply_settings:
		_apply_settings()


func _apply_settings() -> void:
	AudioManager.set_bus_volume(AudioManager.MASTER_BUS, options.master_volume)
	AudioManager.set_bus_volume(AudioManager.BGM_BUS, options.bgm_volume)
	AudioManager.set_bus_volume(AudioManager.SFX_BUS, options.sfx_volume)
	for action in controls.keys():
		edit_control_action(action, controls[action])
	Global.apply_window_mode()
	Global.apply_anti_aliasing()

func set_data(data, idx, default_values, ignore_deprecated := false):
	if not data.has(idx):
		return
	
	#Update received data with missing default values
	for key in default_values.keys():
		if not data[idx].has(key):
			data[idx][key] = default_values[key]
			push_warning("Adding new profile entry '" + str(key) + str("' for " + str(idx)))
		elif typeof(default_values[key]) == TYPE_DICTIONARY:
			set_data(data[idx], key, default_values[key])
			
	for key in data[idx].keys():
		#Ignore deprecated values
		if default_values.has(key):
			default_values[key] = data[idx][key]
		elif not ignore_deprecated:
			data[idx].erase(key)
			push_warning("Removing deprecated value '" + str(key) + str("' for " + str(idx)))


func get_option(opt_name):
	assert(options.has(opt_name), "Not a valid option: " + str(opt_name))
	return options[opt_name]


func set_option(opt_name: String, value, should_save := false):
	assert(options.has(opt_name),"Not a valid option: " + str(opt_name))
	options[opt_name] = value
	if should_save:
		FileManager.save_profile()


func get_leaderboard(lb_name):
	assert(leaderboards.has(lb_name), "Not a valid leaderboard name: " + str(lb_name))
	return leaderboards[lb_name]


func is_ctrl_pressed(ctrl_name):
	assert(controls.has(ctrl_name),"Not a valid control action: " + str(ctrl_name))
	return controls[ctrl_name]


func set_ctrl_pressed(ctrl_name: String, value):
	assert(controls.has(ctrl_name),"Not a valid control action: " + str(ctrl_name))
	controls[ctrl_name] = value
	edit_control_action(ctrl_name, value)
	FileManager.save_profile()


func edit_control_action(action: String, keycode:int):
	assert(InputMap.has_action(action),"Action not in InputMap: " + str(action))
	var key = InputEventKey.new()
	key.keycode = keycode
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, key)
