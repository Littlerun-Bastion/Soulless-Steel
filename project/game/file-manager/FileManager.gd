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
	TransitionManager.transition_to("res://game/start_menu/Exiting.tscn", "Closing out application...")


func save_game():
	save_profile()


func load_game():
	_move_legacy_save()
	var last := last_slot()
	if has_slot(last):
		use_slot(last)
	else:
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


func has_slot(n: int) -> bool:
	if n < 1 or n > SLOT_COUNT:
		return false
	return FileAccess.file_exists(slot_dir(n) + "profile.save") or FileAccess.file_exists(slot_dir(n) + "profile.backup")


func use_slot(n: int) -> void:
	_select_slot(n)
	Profile.reset()
	load_profile()
	# A run still marked as in progress means the game closed mid-expedition.
	PlayerProgress.resolve_abandoned_expedition()
	_remember_slot(n)


func create_slot(n: int, callsign: String) -> void:
	_select_slot(n)
	Profile.reset()
	_start_new_profile()
	PlayerProgress.set_callsign(callsign, false)
	save_profile()
	_remember_slot(n)


func slot_summary(n: int) -> Dictionary:
	if not has_slot(n):
		return {}
	var data = _read_json(_slot_save_path(n))
	if not data is Dictionary:
		return {}
	var progress = data.get("progress", {})
	if not progress is Dictionary:
		progress = {}
	return {
		"callsign": str(progress.get("callsign", PlayerProgress.DEFAULT_CALLSIGN)),
		"money": float(progress.get("money", 0.0)),
		"time": data.get("time", {}),
	}


func delete_slot(n: int) -> void:
	if not has_slot(n):
		return
	for file_name in ["profile.save", "profile.backup"]:
		var path: String = slot_dir(n) + file_name
		if FileAccess.file_exists(path):
			archive_file(path, true, "slot_%d_%s" % [n, file_name])
	_remove_dir(slot_dir(n))
	if n == slot:
		Profile.reset()
		profile_loaded = false
		slot = 0
	if last_slot() == n:
		_remember_slot(0)


func rename_slot(n: int, callsign: String) -> void:
	callsign = PlayerProgress.clean_callsign(callsign)
	if callsign == "" or not has_slot(n):
		return
	if n == slot and profile_loaded:
		PlayerProgress.set_callsign(callsign, false)
		save_profile()
		return
	var path := _slot_save_path(n)
	var data = _read_json(path)
	if not data is Dictionary or not data.get("progress") is Dictionary:
		push_warning("[FileManager] Can't rename slot %d: its save has no progress" % n)
		return
	data["progress"]["callsign"] = callsign
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		push_error("Error trying to rename a profile slot: " + str(FileAccess.get_open_error()))
		return
	file.store_line(JSON.stringify(data))
	file.close()


func last_slot() -> int:
	var data = _read_json(_slots_path())
	return int(data.get("last_slot", 0)) if data is Dictionary else 0


func _select_slot(n: int) -> void:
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


func _slot_save_path(n: int) -> String:
	var path := slot_dir(n) + "profile.save"
	return path if FileAccess.file_exists(path) else slot_dir(n) + "profile.backup"


func _remove_dir(path: String) -> void:
	for dir_name in DirAccess.get_directories_at(path):
		_remove_dir(path.path_join(dir_name))
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


func _slots_path() -> String:
	return root_dir + "profiles.json"


func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return null
	var data = JSON.parse_string(file.get_line())
	file.close()
	return data


func _start_new_profile() -> void:
	PlayerProgress.start_new_profile()
	PilotNet.reset(false)
	profile_loaded = true
	profile_created = true


func load_profile():
	profile_created = false
	var profile_file
	if FileAccess.file_exists(backup_path):
		push_warning("Something went wrong with profile in a previous sessions, trying to fix it")
		if not FileAccess.file_exists(profile_path):
			push_warning("No original profile found")
			#If there isn't an official profile, just rename the backup
			DirAccess.rename_absolute(backup_path, profile_path)
		else:
			var backup_data
			profile_file = FileAccess.open(backup_path, FileAccess.READ)
			if not profile_file:
				push_error("Error trying to open debug profile whilst fixing errors:" + str(FileAccess.get_open_error()))
				return
			while profile_file.get_position() < profile_file.get_length():
				# Get the saved dictionary from the next line in the save file
				var test_json_conv = JSON.new()
				test_json_conv.parse(profile_file.get_line())
				backup_data = test_json_conv.get_data()
			profile_file.close()
			if backup_data.has("time"):
				var profile_data
				profile_file = FileAccess.open(profile_path, FileAccess.READ)
				if not profile_file:
					push_error("Error trying to open original profile whilst fixing errors:" + str(FileAccess.get_open_error()))
					return
				while profile_file.get_position() < profile_file.get_length():
					# Get the saved dictionary from the next line in the save file
					var test_json_conv = JSON.new()
					test_json_conv.parse(profile_file.get_line())
					profile_data = test_json_conv.get_data()
				profile_file.close()
				if profile_data.has("time"):
					if is_later(backup_data.time, profile_data.time):
						push_warning("Backup data is more recent... using backup")
						archive_file(profile_path)
						DirAccess.rename_absolute(backup_path, profile_path)
					else:
						push_warning("Original profile data is more recent... archiving backup")
						archive_file(backup_path)
						DirAccess.remove_absolute(backup_path)
				else:
					push_warning("Profile data has no time information... using backup")
					archive_file(profile_path)
					DirAccess.rename_absolute(backup_path, profile_path)
			else:
				push_warning("Backup data has no time information; using backup as fallback")
				archive_file(backup_path)
				
		print("[FileManager] Profile recovery complete")


	if not FileAccess.file_exists(profile_path):
		print("[FileManager] No profile found, starting new")
		_start_new_profile()
		save_profile()
		
	profile_file = FileAccess.open(profile_path, FileAccess.READ)
	if not profile_file:
		push_error("Error trying to open profile whilst loading:" + str(FileAccess.get_open_error()))
		return
	while profile_file.get_position() < profile_file.get_length():
		# Get the saved dictionary from the next line in the save file
		var test_json_conv = JSON.new()
		test_json_conv.parse(profile_file.get_line())
		var data = test_json_conv.get_data()
		Profile.set_save_data(data)
		break

	profile_file.close()
	profile_loaded = true


func save_profile():
	if not profile_loaded:
		push_warning("[FileManager] Not saving: no profile loaded (scene run without the Intro?)")
		return
	var profile_data = Profile.get_save_data()
	
	DirAccess.make_dir_recursive_absolute(profile_path.get_base_dir())
	#First save on a separate file as to avoid corruption
	var backup_file
	backup_file = FileAccess.open(backup_path, FileAccess.WRITE)
	if not backup_file:
		push_error("Error trying to open backup profile whilst saving:" + str(FileAccess.get_open_error()))
		return
	backup_file.store_line(JSON.stringify(profile_data))
	backup_file.close()
	
	#Now save directly on official profile.save
	var profile_file
	profile_file = FileAccess.open(profile_path, FileAccess.WRITE)
	if not profile_file:
		push_error("Error trying to open profile whilst saving:" + str(FileAccess.get_open_error()))
		return
	profile_file.store_line(JSON.stringify(profile_data))
	profile_file.close()
	
	#If reached here, everything should be okay, lets delete the backup
	var err = DirAccess.remove_absolute(backup_path)
	if err != OK:
		push_error("Error trying to delete backup profile whilst saving:" + str(err))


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
		dir.list_dir_begin() # TODOGODOT4 fill missing arguments https://github.com/godotengine/godot/pull/40547
		var file_name = dir.get_next()
		while file_name != "":
			if not dir.current_is_dir() and file_name != "." and file_name != "..":
				var design_name = file_name.replace(".design", "")
				designs.append(design_name)
			file_name = dir.get_next()
	else:
		push_error("An error occurred when trying to access mecha designs dir path: " + str(DirAccess.get_open_error()))
	
	return designs


func archive_file(path, use_warning := true, archived_name := ""):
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
	
	if use_warning:
		print("[FileManager] Archived: ", archive_filename)
	else:
		print("Archived file: " + str(archive_filename))


# Whether datetime a (Time.get_datetime_dict_from_system, as saved in the
# profile's "time") is later than b. JSON loads the numbers as floats.
static func is_later(a: Dictionary, b: Dictionary) -> bool:
	for key in ["year", "month", "day", "hour", "minute", "second"]:
		var x := int(a.get(key, 0))
		var y := int(b.get(key, 0))
		if x != y:
			return x > y
	return false
