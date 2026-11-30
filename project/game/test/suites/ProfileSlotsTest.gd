extends TestSuite


func run_tests() -> void:
	await case("a reset puts every saved system back to a new profile's", _test_reset)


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
