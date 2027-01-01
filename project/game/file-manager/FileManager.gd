extends Node

# Saving is refused until a profile has been loaded (or created). Scenes run
# straight from the editor (F6) skip the Intro, so nothing is loaded and
# saving there would overwrite the real profile with blank defaults.
var profile_loaded := false
var profile_created := false

# Where the profile lives. Automated tests point these at test files so the
# real profile is never read or written (see game/test/suites/SaveFileTest).
var profile_path := "user://profile.save"
var backup_path := "user://profile.backup"
var archive_dir := "user://archived_files"

const SLOT_COUNT := 3
var root_dir := "user://"
var slot := 0


func _notification(what):
	if what == MainLoop.NOTIFICATION_CRASH:
		save_profile()


func save_and_quit():
	save_game()
	TransitionManager.transition_to("res://game/start_menu/Exiting.tscn", "shutdown")


func save_game():
	save_profile()


func load_game():
	_move_legacy_save()
	var last := last_slot()
	if has_slot(last) and use_slot(last):
		return
	slot = 0
	profile_loaded = false
	profile_created = false


# The single profile saved before there were slots becomes slot 1.
func _move_legacy_save() -> void:
	var legacy := [root_dir + "profile.save", root_dir + "profile.backup"]
	if not legacy.any(FileAccess.file_exists):
		return
	for n in range(1, SLOT_COUNT + 1):
		if has_slot(n):
			return
	DirAccess.make_dir_recursive_absolute(slot_dir(1))
	for path in legacy:
		if FileAccess.file_exists(path):
			DirAccess.rename_absolute(path, slot_dir(1) + path.get_file())
	if DirAccess.dir_exists_absolute(root_dir + "mecha_designs"):
		DirAccess.rename_absolute(root_dir + "mecha_designs", slot_dir(1) + "mecha_designs")
	_remember_slot(1)
	print("[FileManager] Moved the profile into slot 1")


func slot_dir(n: int) -> String:
	return root_dir + "profiles/slot_%d/" % n


# Whether slot n has any save file, readable or not (is_slot_damaged).
func has_slot(n: int) -> bool:
	if n < 1 or n > SLOT_COUNT:
		return false
	return FileAccess.file_exists(slot_dir(n) + "profile.save") or FileAccess.file_exists(slot_dir(n) + "profile.backup")


# Slot n has save files, but neither the save nor its backup can be read.
func is_slot_damaged(n: int) -> bool:
	return has_slot(n) and _slot_save_path(n) == ""


# Loads slot n. False when its save can't be read, with its files left as they
# are and the profile in use still in use, or when a backup found there can't
# be put in place (then no profile is loaded).
func use_slot(n: int) -> bool:
	if is_slot_damaged(n):
		push_warning("[FileManager] Can't load slot %d: its save can't be read" % n)
		return false
	_select_slot(n)
	Profile.reset(false)  # loading applies the settings
	load_profile()
	if not profile_loaded:
		slot = 0
		Profile.reset()
		return false
	# A run still marked as in progress means the game closed mid-expedition.
	PlayerProgress.resolve_abandoned_expedition()
	_remember_slot(n)
	return true


# Starts a new profile in slot n. False when the slot has any save file, even
# one that can't be read: delete_slot archives it first.
func create_slot(n: int, callsign: String) -> bool:
	if has_slot(n):
		push_warning("[FileManager] Slot %d already has a save" % n)
		return false
	_select_slot(n)
	Profile.reset()
	_start_new_profile()
	PlayerProgress.set_callsign(callsign, false)
	save_profile()
	_remember_slot(n)
	return true


func slot_summary(n: int) -> Dictionary:
	if not has_slot(n):
		return {}
	var data := _read_save(_slot_save_path(n))
	if data.is_empty():
		return {}
	var progress = data.get("progress", {})
	if not progress is Dictionary:
		progress = {}
	return {
		"callsign": str(progress.get("callsign", PlayerProgress.DEFAULT_CALLSIGN)),
		"money": float(progress.get("money", 0.0)),
		"time": data.get("time", {}),
	}


# Archives slot n's save and empties the slot. False, with nothing deleted,
# when a file can't be archived.
func delete_slot(n: int) -> bool:
	if not has_slot(n):
		return false
	for file_name in ["profile.save", "profile.backup"]:
		var path: String = slot_dir(n) + file_name
		if FileAccess.file_exists(path) and not archive_file(path, true, "slot_%d_%s" % [n, file_name]):
			return false
	_remove_dir(slot_dir(n))
	if n == slot:
		Profile.reset()
		profile_loaded = false
		slot = 0
	if last_slot() == n:
		_remember_slot(0)
	return true


func rename_slot(n: int, callsign: String) -> void:
	callsign = PlayerProgress.clean_callsign(callsign)
	if callsign == "" or not has_slot(n):
		return
	if n == slot and profile_loaded:
		PlayerProgress.set_callsign(callsign, false)
		save_profile()
		return
	var save_path := slot_dir(n) + "profile.save"
	var slot_backup_path := slot_dir(n) + "profile.backup"
	# First, so writing the backup can't overwrite the only good copy.
	if not _recover_save(save_path, slot_backup_path):
		push_warning("[FileManager] Can't rename slot %d: its save can't be read" % n)
		return
	var data := _read_save(save_path)
	if not data.get("progress") is Dictionary:
		push_warning("[FileManager] Can't rename slot %d: its save has no progress" % n)
		return
	data["progress"]["callsign"] = callsign
	_write_save(data, save_path, slot_backup_path)


func last_slot() -> int:
	var data = _read_json(_slots_path())
	return int(data.get("last_slot", 0)) if data is Dictionary else 0


# Nothing is loaded from here until the slot's profile is: a save in between
# would write the profile before it, or a blank one, over the slot's.
func _select_slot(n: int) -> void:
	profile_loaded = false
	slot = n
	DirAccess.make_dir_recursive_absolute(slot_dir(n))
	profile_path = slot_dir(n) + "profile.save"
	backup_path = slot_dir(n) + "profile.backup"


func _remember_slot(n: int) -> void:
	var file := FileAccess.open(_slots_path(), FileAccess.WRITE)
	if not file:
		push_error("Error trying to save the last profile slot: " + str(FileAccess.get_open_error()))
		return
	file.store_line(JSON.stringify({"last_slot": n}))
	file.close()


# The file loading slot n would use, "" when there is none that can be read.
func _slot_save_path(n: int) -> String:
	return _best_save(slot_dir(n) + "profile.save", slot_dir(n) + "profile.backup")


func _remove_dir(path: String) -> void:
	for dir_name in DirAccess.get_directories_at(path):
		_remove_dir(path.path_join(dir_name))
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


func _slots_path() -> String:
	return root_dir + "profiles.json"


# The first line of a file as JSON, null when the file is missing or damaged.
func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return null
	var text := file.get_line()
	file.close()
	# Not JSON.parse_string: a damaged file is expected here, not an error.
	var json := JSON.new()
	return json.data if json.parse(text) == OK else null


# A save's data, {} when the file is missing, empty or cut off (the game
# closed while writing it).
func _read_save(path: String) -> Dictionary:
	var data = _read_json(path)
	return data if data is Dictionary and data.has("version") else {}


# Which of a save and its backup to load: the one that can be read, or the
# newer when both can. "" when neither can.
func _best_save(save_path: String, save_backup_path: String) -> String:
	var save_data := _read_save(save_path)
	var backup_data := _read_save(save_backup_path)
	if backup_data.is_empty():
		return save_path if not save_data.is_empty() else ""
	if save_data.is_empty() or is_later(_save_time(backup_data), _save_time(save_data)):
		return save_backup_path
	return save_path


static func _save_time(data: Dictionary) -> Dictionary:
	var time = data.get("time")
	return time if time is Dictionary else {}


# A backup is only left behind when a save was interrupted. Makes the better
# of the two (_best_save) the save and archives the other. False, with both
# files left as they are, when neither can be read or a save about to be
# replaced can't be archived.
func _recover_save(save_path: String, save_backup_path: String) -> bool:
	var best := _best_save(save_path, save_backup_path)
	if best == "":
		return false
	if not FileAccess.file_exists(save_backup_path):
		return true
	push_warning("Something went wrong with profile in a previous session, trying to fix it")
	if best == save_path:
		push_warning("Using the original profile... archiving backup")
		if archive_file(save_backup_path):
			DirAccess.remove_absolute(save_backup_path)
	else:
		push_warning("Using the backup... archiving the original profile, if any")
		if FileAccess.file_exists(save_path) and not archive_file(save_path):
			return false
		var err := DirAccess.rename_absolute(save_backup_path, save_path)
		if err != OK:
			push_error("Error trying to put the backup profile in place: " + str(err))
			return false
	print("[FileManager] Profile recovery complete")
	return true


func _start_new_profile() -> void:
	PlayerProgress.start_new_profile()
	PilotNet.reset(false)
	profile_loaded = true
	profile_created = true


# Loads the profile at profile_path, or starts one when there is no file. One
# that can't be read is left alone and profile_loaded stays false, so nothing
# saves over it.
func load_profile():
	profile_created = false
	profile_loaded = false
	if not FileAccess.file_exists(profile_path) and not FileAccess.file_exists(backup_path):
		print("[FileManager] No profile found, starting new")
		_start_new_profile()
		save_profile()
	elif not _recover_save(profile_path, backup_path):
		push_warning("[FileManager] The profile can't be read, leaving its files as they are")
		return

	var data := _read_save(profile_path)
	if data.is_empty():
		push_error("Error trying to read the profile whilst loading")
		return
	Profile.set_save_data(data)
	profile_loaded = true


func save_profile():
	if not profile_loaded:
		push_warning("[FileManager] Not saving: no profile loaded (scene run without the Intro?)")
		return
	DirAccess.make_dir_recursive_absolute(profile_path.get_base_dir())
	_write_save(Profile.get_save_data(), profile_path, backup_path)


# Writes the backup, then the save, then deletes the backup. Each is checked
# once written (_write_text), and a write that fails (a full disk) ends it
# there, so one good file is always left: the old save, or the backup.
func _write_save(data: Dictionary, save_path: String, save_backup_path: String) -> void:
	var text := JSON.stringify(data)
	# A backup left by a save that failed can be the only good file: then it
	# is the backup already, and stays as it is until the save is written.
	var backup_is_all := not _read_save(save_backup_path).is_empty() and _read_save(save_path).is_empty()
	if not backup_is_all and not _write_text(save_backup_path, text):
		push_error("Error trying to write the backup profile, the profile was not saved")
		if FileAccess.file_exists(save_backup_path):
			DirAccess.remove_absolute(save_backup_path)
		return
	if not _write_text(save_path, text):
		push_error("Error trying to write the profile, its backup is kept")
		return

	#If reached here, everything should be okay, lets delete the backup
	var err := DirAccess.remove_absolute(save_backup_path)
	if err != OK:
		push_error("Error trying to delete backup profile whilst saving:" + str(err))


# Writes `text` as the one line of a file. False unless all of it got there.
func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		push_error("Error trying to open %s whilst saving: %s" % [path.get_file(), FileAccess.get_open_error()])
		return false
	var stored := file.store_line(text)
	file.close()
	if not stored:
		return false
	file = FileAccess.open(path, FileAccess.READ)
	return file != null and file.get_line() == text


func _designs_dir() -> String:
	return slot_dir(slot) + "mecha_designs"


func has_mecha_design(design_name):
	if not DirAccess.dir_exists_absolute(_designs_dir()):
		print("[FileManager] Creating designs directory")
		var err = DirAccess.make_dir_recursive_absolute(_designs_dir())
		if err != OK:
			push_error("Error trying to create design directory: " + str(err))
			return false
	return FileAccess.file_exists(_designs_dir() + "/" +str(design_name)+".design")


func save_mecha_design(mecha, design_name):
	if has_mecha_design(design_name):
		push_warning("Overwriting previous mecha design named: " + str(design_name))
	
	var design_file
	design_file = FileAccess.open(_designs_dir() + "/" +design_name+".design", FileAccess.WRITE)
	if not design_file:
		push_error("Error trying to create design file whilst saving: " + str(FileAccess.get_open_error()))
		return
	var data = mecha.get_design_data()
	design_file.store_line(JSON.stringify(data))
	design_file.close()


func load_mecha_design(design_name):
	if not has_mecha_design(design_name):
		push_error("Not an existing mecha design name: " + str(design_name))
		return false
		
	var design_file
	design_file = FileAccess.open(_designs_dir() + "/" +design_name+".design", FileAccess.READ)
	if not design_file:
		push_error("Error trying to load mecha design file: " + str(FileAccess.get_open_error()))
		return false
	var data = false
	while design_file.get_position() < design_file.get_length():
		var test_json_conv = JSON.new()
		test_json_conv.parse(design_file.get_line())
		data = test_json_conv.get_data()
		break
	
	design_file.close()
	return data


func get_all_mecha_design_names():
	if not DirAccess.dir_exists_absolute(_designs_dir()):
		print("[FileManager] Creating designs directory")
		var err = DirAccess.make_dir_recursive_absolute(_designs_dir())
		if err != OK:
			push_error("Error trying to create design directory: " + str(err))
			return false
	
	var designs = []
	var dir = DirAccess.open(_designs_dir())
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		while file_name != "":
			if not dir.current_is_dir() and file_name != "." and file_name != "..":
				var design_name = file_name.replace(".design", "")
				designs.append(design_name)
			file_name = dir.get_next()
	else:
		push_error("An error occurred when trying to access mecha designs dir path: " + str(DirAccess.get_open_error()))
	
	return designs


# Copies a file into the archive. False when it couldn't.
func archive_file(path, use_warning := true, archived_name := "") -> bool:
	if not DirAccess.dir_exists_absolute(archive_dir):
		print("[FileManager] Creating archive directory")
		DirAccess.make_dir_absolute(archive_dir)
	var date = Time.get_datetime_dict_from_system()
	var archive_filename = str(date.year) + "y_" + str(date.month) + "mo_" + str(date.day) + "d_" +\
							str(date.hour) + "h_" + str(date.minute) + "mi_" + str(date.second) + "s_" +\
							str(randi()%1000) + "_" + (archived_name if archived_name != "" else path.get_file())
	var err =  DirAccess.copy_absolute(path, archive_dir + "/" + archive_filename)
	if err != OK:
		push_error("Error trying to duplicate file whilst archiving:" + str(err))
		return false

	if use_warning:
		print("[FileManager] Archived: ", archive_filename)
	else:
		print("Archived file: " + str(archive_filename))
	return true


# Whether datetime a (Time.get_datetime_dict_from_system, as saved in the
# profile's "time") is later than b. JSON loads the numbers as floats.
static func is_later(a: Dictionary, b: Dictionary) -> bool:
	for key in ["year", "month", "day", "hour", "minute", "second"]:
		var x := int(a.get(key, 0))
		var y := int(b.get(key, 0))
		if x != y:
			return x > y
	return false
