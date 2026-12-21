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
	await case("a save cut off while writing is taken from its backup", _test_cut_off_save)
	await case("a slot that can't be read is never loaded or replaced, only deleted", _test_damaged_slot)
	await case("a new pilot can't go into a slot with a save", _test_create_taken)
	await case("a slot that can't be archived isn't deleted", _test_delete_without_archive)
	await case("the cart, the messenger and the log don't follow to another pilot", _test_session_state)
	await case("loading a slot applies its settings once", _test_settings_once)
	await case("the test contact is added once, and again for another pilot", _test_test_contact)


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
	var pilot := DesignOwner.new()
	pilot.design = PlayerProgress.DEFAULT_MECHA.duplicate()
	FileManager.create_slot(1, "Kestrel")
	FileManager.save_mecha_design(pilot, "brawler")
	FileManager.create_slot(2, "Wren")
	check(not FileManager.has_mecha_design("brawler"), "another slot doesn't see it")
	check_eq(FileManager.get_all_mecha_design_names(), [], "or list it")
	FileManager.use_slot(1)
	check(FileManager.has_mecha_design("brawler"), "its own slot does")
	check_eq(FileManager.load_mecha_design("brawler"), pilot.design, "and loads it back")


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


# Slot n as an interrupted save leaves it: the backup whole (or not), the save
# cut off half way.
func _cut_off(n: int, whole_backup: bool) -> void:
	var text := FileAccess.get_file_as_string(FileManager.slot_dir(n) + "profile.save")
	for entry in [["profile.save", false], ["profile.backup", whole_backup]]:
		var file := FileAccess.open(FileManager.slot_dir(n) + entry[0], FileAccess.WRITE)
		@warning_ignore("integer_division")
		file.store_string(text if entry[1] else text.left(text.length() / 2))
		file.close()


func _test_cut_off_save() -> void:
	FileManager.create_slot(1, "Kestrel")
	PlayerProgress.add_money(500, false)
	FileManager.save_profile()
	FileManager.create_slot(2, "Wren")
	_cut_off(1, true)
	check(not FileManager.is_slot_damaged(1), "the slot isn't damaged")
	check_eq(FileManager.slot_summary(1).get("callsign"), "Kestrel", "its summary comes from the backup")

	FileManager.rename_slot(1, "Osprey")
	check_eq(FileManager.slot_summary(1).get("callsign"), "Osprey", "it can be renamed")
	check(not FileAccess.file_exists(FileManager.slot_dir(1) + "profile.backup"), "which puts the save right first")
	check_eq(_archived().size(), 1, "archiving the cut off one")

	_cut_off(1, true)
	check(FileManager.use_slot(1), "it loads")
	check_eq(PlayerProgress.get_callsign(), "Osprey", "its callsign")
	check_eq(PlayerProgress.get_money(), PlayerProgress.STARTING_MONEY + 500.0, "its money")


func _test_damaged_slot() -> void:
	FileManager.create_slot(1, "Kestrel")
	FileManager.create_slot(2, "Wren")
	_cut_off(1, false)
	var left := FileAccess.get_file_as_string(FileManager.slot_dir(1) + "profile.save")
	check(FileManager.has_slot(1) and FileManager.is_slot_damaged(1), "the slot is damaged, not empty")
	check(FileManager.slot_summary(1).is_empty(), "with nothing to show")
	check(not FileManager.is_slot_damaged(2) and not FileManager.is_slot_damaged(3), "a good slot and an empty one aren't")

	check(not FileManager.use_slot(1), "it doesn't load")
	check(FileManager.slot == 2 and FileManager.profile_loaded, "the slot in use stays in use")
	check_eq(PlayerProgress.get_callsign(), "Wren", "with its pilot")
	check(not FileManager.create_slot(1, "Heron"), "no new pilot goes over it")
	FileManager.rename_slot(1, "Heron")
	check_eq(FileAccess.get_file_as_string(FileManager.slot_dir(1) + "profile.save"), left, "its save is as it was")
	check_eq(FileAccess.get_file_as_string(FileManager.slot_dir(1) + "profile.backup"), left, "and its backup")

	FileManager._remember_slot(1)
	FileManager.load_game()
	check(not FileManager.profile_loaded and FileManager.slot == 0, "booting into it loads nothing")

	check(FileManager.delete_slot(1), "it can be deleted")
	check(not FileManager.has_slot(1), "and is empty then")
	check_eq(_archived().size(), 2, "both files archived")
	check(FileManager.create_slot(1, "Heron"), "so a new pilot can go there")


func _test_create_taken() -> void:
	FileManager.create_slot(1, "Kestrel")
	FileManager.create_slot(2, "Wren")
	check(not FileManager.create_slot(1, "Heron"), "refused")
	check_eq(FileManager.slot_summary(1).get("callsign"), "Kestrel", "its pilot is still there")
	check(FileManager.slot == 2 and PlayerProgress.get_callsign() == "Wren", "and the slot in use still in use")


func _test_delete_without_archive() -> void:
	FileManager.create_slot(1, "Kestrel")
	var archive := FileManager.archive_dir
	FileManager.archive_dir = TEST_DIR + "missing/archive"  # can't be made: its parent isn't there
	expect_error("Failed to open")  # Godot's own, for the same copy
	expect_error("Error trying to duplicate file whilst archiving")
	check(not FileManager.delete_slot(1), "refused")
	FileManager.archive_dir = archive
	check_eq(FileManager.slot_summary(1).get("callsign"), "Kestrel", "the pilot is still there")
	check(FileManager.slot == 1 and FileManager.profile_loaded, "and still in use")


func _test_session_state() -> void:
	FileManager.create_slot(1, "Kestrel")
	for next in [func(): FileManager.create_slot(2, "Wren"), func(): FileManager.use_slot(1)]:
		Store.cart.append(["head", "any"])
		Store.last_order = {"order": "AMZ-1"}
		MechLog.write("SYS", "the last pilot's line")
		var contact := ContactData.new()
		contact.name = "The last pilot's contact"
		contact.add_message("Hello.")
		Messenger.add_contact(contact)
		next.call()
		check(Store.cart.is_empty() and Store.last_order.is_empty(), "the cart and the receipt are empty")
		check(not MechLog.lines.any(func(line): return line.text.contains("last pilot")), "the log has none of their lines")
		check(Messenger.contacts.is_empty() and Messenger.get_unread_total() == 0, "the messenger has none of their contacts")


# The music's volume stands for all of them: between one slot's settings and
# the next's, the defaults must never be applied (the window would flip to
# fullscreen and back).
func _test_settings_once() -> void:
	FileManager.create_slot(1, "Kestrel")
	Profile.set_option("bgm_volume", 0.2)
	FileManager.save_profile()
	FileManager.create_slot(2, "Wren")
	Profile.set_option("bgm_volume", 0.4)
	FileManager.save_profile()
	FileManager.use_slot(1)
	check(absf(AudioManager.get_bus_volume(AudioManager.BGM_BUS) - 0.2) < 0.01, "(slot 1's volume)")
	var heard := []
	var listen := func(): heard.append(AudioManager.get_bus_volume(AudioManager.BGM_BUS))
	StoryDirector.state_changed.connect(listen)
	FileManager.use_slot(2)
	StoryDirector.state_changed.disconnect(listen)
	check(heard.size() >= 2, "(heard while resetting and while loading)")
	check(heard.all(func(volume): return absf(volume - 0.2) < 0.01), "slot 1's until the save is in (%s)" % str(heard))
	check(absf(AudioManager.get_bus_volume(AudioManager.BGM_BUS) - 0.4) < 0.01, "then slot 2's")


func _test_test_contact() -> void:
	Messenger.reset()
	TestContact.add()
	TestContact.add()  # the start menu, then the hub
	check_eq(Messenger.contacts.size(), 1, "one contact, however often it is added")
	var contact := Messenger.get_contact(TestContact.NAME)
	check(contact != null and contact.messages.size() == 2, "with its two lines")
	check(contact.pending_replies.any(func(reply): return reply.has("mission")), "and a reply that takes the contract")
	Messenger.reset()
	TestContact.add()
	check_eq(Messenger.contacts.size(), 1, "added again after a reset")
	Messenger.reset()
