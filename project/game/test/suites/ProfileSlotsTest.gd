extends TestSuite


func run_tests() -> void:
	await case("a reset puts every saved system back to a new profile's", _test_reset)
	await case("a new slot starts a new profile under its callsign", _test_create)
	await case("switching slots loads only that slot's save", _test_switch)
	await case("a slot with an older save takes nothing from the slot before", _test_switch_to_old_save)
	await case("boot loads the slot used last", _test_boot_last)
	await case("each slot keeps its own mecha designs", _test_designs)
	await case("the save from before slots becomes slot 1", _test_legacy_save)
	await case("an old save left over doesn't replace a slot", _test_legacy_left_over)
	await case("a slot's summary reads its save without loading it", _test_summary)
	await case("deleting a slot empties it and archives a copy", _test_delete)
	await case("deleting the slot in use leaves no profile loaded", _test_delete_current)
	await case("renaming a slot changes its callsign", _test_rename)


func before_each() -> void:
	remove_test_files()
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	Profile.reset()
	FileManager.profile_loaded = false


func _test_reset() -> void:
	PlayerProgress.add_money(900, false)
	PlayerProgress.set_callsign("Kestrel", false)
	StoryDirector.set_flag("slot_test", true, false)
	Profile.set_option("bgm_volume", 0.1)
	Profile.set_option("anti_aliasing", 0)
	MissionManager.current_mission = MissionData.new()

	Profile.reset()
	check_eq(PlayerProgress.get_money(), 0.0, "money")
	check_eq(PlayerProgress.get_callsign(), PlayerProgress.DEFAULT_CALLSIGN, "callsign")
	check(not StoryDirector.has_flag("slot_test"), "story flags")
	check_eq(Profile.get_option("bgm_volume"), 1.0, "settings")
	check_eq(Profile.get_option("anti_aliasing"), 2, "every setting")
	check(MissionManager.current_mission == null, "the mission in progress")
	Profile.set_option("bgm_volume", 0.3)
	Profile.reset()
	check_eq(Profile.get_option("bgm_volume"), 1.0, "the defaults aren't changed by a profile's settings")


class DesignOwner:
	var design: Dictionary
	func get_design_data() -> Dictionary:
		return design


func _test_create() -> void:
	FileManager.create_slot(2, "Kestrel")
	check(FileManager.has_slot(2), "the slot has a save")
	check(not FileManager.has_slot(1), "the others don't")
	check(FileAccess.file_exists(FileManager.slot_dir(2) + "profile.save"), "in its own folder")
	check_eq(FileManager.slot, 2, "it's the slot in use")
	check(FileManager.profile_loaded and FileManager.profile_created, "a new profile, loaded")
	check_eq(PlayerProgress.get_callsign(), "Kestrel", "under its callsign")
	check_eq(PlayerProgress.get_money(), float(PlayerProgress.STARTING_MONEY), "with the starting credits")
	check_eq(FileManager.last_slot(), 2, "remembered as the last one used")


func _test_switch() -> void:
	FileManager.create_slot(1, "Kestrel")
	PlayerProgress.add_money(500, false)
	StoryDirector.set_flag("only_in_one", true, false)
	Profile.set_option("bgm_volume", 0.2)
	FileManager.save_profile()
	FileManager.create_slot(2, "Wren")
	check(not StoryDirector.has_flag("only_in_one"), "a new slot starts clean")
	check_eq(Profile.get_option("bgm_volume"), 1.0, "with default settings")
	Profile.set_option("bgm_volume", 0.7)
	FileManager.save_profile()

	FileManager.use_slot(1)
	check_eq(FileManager.slot, 1, "slot 1 in use")
	check_eq(PlayerProgress.get_callsign(), "Kestrel", "its callsign")
	check_eq(PlayerProgress.get_money(), PlayerProgress.STARTING_MONEY + 500.0, "its money")
	check(StoryDirector.has_flag("only_in_one"), "its story")
	check_eq(Profile.get_option("bgm_volume"), 0.2, "its settings")
	check_eq(FileManager.last_slot(), 1, "remembered")

	FileManager.use_slot(2)
	check_eq(PlayerProgress.get_callsign(), "Wren", "slot 2's callsign")
	check_eq(PlayerProgress.get_money(), float(PlayerProgress.STARTING_MONEY), "slot 2's money")
	check(not StoryDirector.has_flag("only_in_one"), "nothing of slot 1 carried over")
	check_eq(Profile.get_option("bgm_volume"), 0.7, "slot 2's settings")


func _test_switch_to_old_save() -> void:
	FileManager.create_slot(1, "Kestrel")
	StoryDirector.set_flag("only_in_one", true, false)
	Profile.set_option("bgm_volume", 0.2)
	FileManager.save_profile()
	var old: Dictionary = JSON.parse_string(JSON.stringify(Profile.get_save_data()))
	for key in ["story", "pilotnet", "options"]:
		old.erase(key)
	old["progress"]["callsign"] = "Wren"
	DirAccess.make_dir_recursive_absolute(FileManager.slot_dir(2))
	var file := FileAccess.open(FileManager.slot_dir(2) + "profile.save", FileAccess.WRITE)
	file.store_line(JSON.stringify(old))
	file.close()

	FileManager.use_slot(2)
	check_eq(PlayerProgress.get_callsign(), "Wren", "(slot 2's save loaded)")
	check(not StoryDirector.has_flag("only_in_one"), "no story from slot 1")
	check_eq(Profile.get_option("bgm_volume"), 1.0, "no settings from slot 1")


func _test_boot_last() -> void:
	FileManager.create_slot(1, "Kestrel")
	FileManager.create_slot(3, "Wren")
	FileManager.use_slot(1)
	Profile.reset()
	FileManager.profile_loaded = false
	FileManager.slot = 0
	FileManager.load_game()
	check_eq(FileManager.slot, 1, "the last slot used")
	check(FileManager.profile_loaded and not FileManager.profile_created, "loaded, not created")
	check_eq(PlayerProgress.get_callsign(), "Kestrel", "its save")


func _test_designs() -> void:
	var owner := DesignOwner.new()
	owner.design = PlayerProgress.DEFAULT_MECHA.duplicate()
	FileManager.create_slot(1, "Kestrel")
	FileManager.save_mecha_design(owner, "brawler")
	FileManager.create_slot(2, "Wren")
	check(not FileManager.has_mecha_design("brawler"), "another slot doesn't see it")
	check_eq(FileManager.get_all_mecha_design_names(), [], "or list it")
	FileManager.use_slot(1)
	check(FileManager.has_mecha_design("brawler"), "its own slot does")
	check_eq(FileManager.load_mecha_design("brawler"), owner.design, "and loads it back")


func _write_legacy(callsign: String, money: float) -> void:
	Profile.reset()
	PlayerProgress.set_callsign(callsign, false)
	PlayerProgress.add_money(money, false)
	var file := FileAccess.open(TEST_DIR + "profile.save", FileAccess.WRITE)
	file.store_line(JSON.stringify(Profile.get_save_data()))
	file.close()
	Profile.reset()


func _test_legacy_save() -> void:
	_write_legacy("Old Hand", 4242)
	DirAccess.make_dir_recursive_absolute(TEST_DIR + "mecha_designs")
	var design := FileAccess.open(TEST_DIR + "mecha_designs/brawler.design", FileAccess.WRITE)
	design.store_line(JSON.stringify(PlayerProgress.DEFAULT_MECHA))
	design.close()

	FileManager.slot = 0
	FileManager.load_game()
	check_eq(FileManager.slot, 1, "slot 1 in use")
	check(not FileManager.profile_created, "the old profile, not a new one")
	check_eq(PlayerProgress.get_callsign(), "Old Hand", "its callsign")
	check_eq(PlayerProgress.get_money(), 4242.0, "its progress")
	check(not FileAccess.file_exists(TEST_DIR + "profile.save"), "moved, not copied")
	check(FileManager.has_mecha_design("brawler"), "its mecha designs came along")
	check_eq(FileManager.last_slot(), 1, "remembered as the last one used")


func _test_legacy_left_over() -> void:
	FileManager.create_slot(1, "Kestrel")
	_write_legacy("Old Hand", 4242)
	FileManager.slot = 0
	FileManager.load_game()
	check_eq(PlayerProgress.get_callsign(), "Kestrel", "slot 1 kept its own save")
	check(FileAccess.file_exists(TEST_DIR + "profile.save"), "and the old file is left alone")


func _archived() -> Array:
	return Array(DirAccess.get_files_at(FileManager.archive_dir)) if DirAccess.dir_exists_absolute(FileManager.archive_dir) else []


func _test_summary() -> void:
	check(FileManager.slot_summary(1).is_empty(), "an empty slot has none")
	FileManager.create_slot(1, "Kestrel")
	PlayerProgress.add_money(250, false)
	FileManager.save_profile()
	FileManager.create_slot(2, "Wren")
	var summary := FileManager.slot_summary(1)
	check_eq(summary.get("callsign"), "Kestrel", "its callsign")
	check_eq(summary.get("money"), PlayerProgress.STARTING_MONEY + 250.0, "its money")
	check(summary.get("time") is Dictionary and summary["time"].has("year"), "when it was last saved")
	check_eq(PlayerProgress.get_callsign(), "Wren", "the slot in use is still loaded")


func _test_delete() -> void:
	FileManager.create_slot(1, "Kestrel")
	FileManager.create_slot(2, "Wren")
	FileManager.delete_slot(1)
	check(not FileManager.has_slot(1), "slot 1 is empty")
	check(not DirAccess.dir_exists_absolute(FileManager.slot_dir(1)), "its folder is gone")
	check(FileManager.has_slot(2), "slot 2 is untouched")
	check_eq(FileManager.slot, 2, "and still in use")
	check_eq(PlayerProgress.get_callsign(), "Wren", "still loaded")
	var archived := _archived()
	check_eq(archived.size(), 1, "one copy archived")
	check(archived.size() == 1 and archived[0].ends_with("slot_1_profile.save"), "named after its slot")


func _test_delete_current() -> void:
	FileManager.create_slot(1, "Kestrel")
	PlayerProgress.add_money(250, false)
	FileManager.delete_slot(1)
	check(not FileManager.profile_loaded, "no profile loaded")
	check_eq(FileManager.slot, 0, "no slot in use")
	check_eq(FileManager.last_slot(), 0, "none remembered")
	check_eq(PlayerProgress.get_money(), 0.0, "its progress is gone from the game too")
	FileManager.save_profile()
	check(not FileManager.has_slot(1), "and nothing saves it back")


func _test_rename() -> void:
	FileManager.create_slot(1, "Kestrel")
	FileManager.create_slot(2, "Wren")
	FileManager.rename_slot(2, "  Heron  ")
	check_eq(PlayerProgress.get_callsign(), "Heron", "the slot in use, trimmed")
	check_eq(FileManager.slot_summary(2).get("callsign"), "Heron", "and saved")
	FileManager.rename_slot(1, "Osprey")
	check_eq(FileManager.slot_summary(1).get("callsign"), "Osprey", "a slot not in use, in its save")
	check_eq(PlayerProgress.get_callsign(), "Heron", "without loading it")
	FileManager.rename_slot(1, "   ")
	check_eq(FileManager.slot_summary(1).get("callsign"), "Osprey", "an empty name changes nothing")
	FileManager.rename_slot(1, "A".repeat(40))
	check_eq(FileManager.slot_summary(1).get("callsign").length(), PlayerProgress.MAX_CALLSIGN_LENGTH, "a long one is cut")
	FileManager.use_slot(1)
	check_eq(PlayerProgress.get_callsign(), "A".repeat(PlayerProgress.MAX_CALLSIGN_LENGTH), "and it loads")
