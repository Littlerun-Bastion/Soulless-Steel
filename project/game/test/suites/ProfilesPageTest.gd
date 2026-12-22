extends TestSuite

const INTRO := preload("res://game/start_menu/Intro.tscn")
const PROFILES := preload("res://game/start_menu/Profiles.tscn")
const HUB_PATH := Home.SCENE_PATH
const SYSTEM_WINDOW := preload("res://game/ui/mech_os/windows/SystemWindow.tscn")


func run_tests() -> void:
	await case("boot with no profile opens the profiles page", _test_boot_without_profile)
	await case("the page shows every slot", _test_cards)
	await case("each slot has its own image", _test_images)
	await case("a new pilot in an empty slot goes to the onboarding", _test_new_pilot)
	await case("a new pilot needs a callsign", _test_new_pilot_needs_name)
	await case("loading another slot goes to the hub", _test_load)
	await case("loading a slot that never finished the onboarding goes to it", _test_load_unfinished)
	await case("renaming a slot from the page", _test_rename)
	await case("deleting a slot asks first", _test_delete)
	await case("a slot that can't be read can only be deleted", _test_damaged)
	await case("back to the hub only with a profile loaded", _test_back)
	await case("back goes to the hub with the onboarding still to do", _test_back_unfinished)
	await case("the game can be quit from the page", _test_quit)
	await case("SYS deletes the profile in use and boots into the onboarding", _test_restart_as_new_pilot)
	await case("SYS has no profile to delete when none is loaded", _test_restart_without_profile)


func before_each() -> void:
	remove_test_files()
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	Profile.reset()
	FileManager.profile_loaded = false
	FileManager.slot = 0
	TransitionManager.captured.clear()


func _open() -> Node:
	var page = PROFILES.instantiate()
	add_child(page)
	await wait_frames()
	return page


func _close(node: Node) -> void:
	node.queue_free()
	await wait_frames()


func _create_done(n: int, callsign: String) -> void:
	FileManager.create_slot(n, callsign)
	StoryDirector.set_flag(Onboarding.DONE_FLAG, true, false)
	FileManager.save_profile()


func _test_boot_without_profile() -> void:
	var intro = INTRO.instantiate()
	add_child(intro)
	await wait_until(func(): return not TransitionManager.captured.is_empty(), 10.0)
	check_eq(TransitionManager.captured, [Profiles.SCENE_PATH], "the profiles page")
	check(not FileManager.profile_loaded, "nothing loaded")
	for n in range(1, FileManager.SLOT_COUNT + 1):
		check(not FileManager.has_slot(n), "slot %d still empty" % n)
	await _close(intro)


func _test_cards() -> void:
	_create_done(1, "Kestrel")
	_create_done(2, "Wren")
	var page = await _open()
	check_eq(page.cards.size(), FileManager.SLOT_COUNT, "a card per slot")
	var empty = page.cards[2]
	check(empty.new_button.visible, "an empty slot offers a new pilot")
	check(not empty.load_button.visible and not empty.delete_button.visible, "and nothing to load or delete")
	var used = page.cards[1]
	check_eq(used.callsign_label.text, "Wren", "a slot shows its callsign")
	check(used.in_use_label.visible, "the slot in use is marked")
	check(not used.load_button.visible, "and has nothing to load")
	var other = page.cards[0]
	check_eq(other.callsign_label.text, "Kestrel", "another slot's callsign")
	check(not other.in_use_label.visible, "not marked")
	check(other.load_button.visible and other.rename_button.visible and other.delete_button.visible,
			"it can be loaded, renamed and deleted")
	check(other.details_label.text.contains(str(int(PlayerProgress.STARTING_MONEY))), "its credits")
	await _close(page)


func _test_images() -> void:
	var page = await _open()
	var textures := []
	for card in page.cards:
		check(card.image.texture != null, "slot %d has an image" % card.slot)
		if not textures.has(card.image.texture):
			textures.append(card.image.texture)
	check_eq(textures.size(), FileManager.SLOT_COUNT, "a different one each")
	await _close(page)


func _test_new_pilot() -> void:
	var page = await _open()
	var card = page.cards[0]
	card.new_button.pressed.emit()
	check(card.name_edit.visible, "it asks for a callsign")
	card.name_edit.text = "Kestrel"
	card.confirm_button.pressed.emit()
	check(FileManager.has_slot(1), "slot 1 has a save")
	check_eq(FileManager.slot, 1, "in use")
	check_eq(PlayerProgress.get_callsign(), "Kestrel", "under that callsign")
	check(StoryDirector.get_flag(Onboarding.DONE_FLAG) == false, "with the onboarding still to do")
	check_eq(TransitionManager.captured, [Onboarding.SCENE_PATH], "and goes to it")
	await _close(page)


func _test_new_pilot_needs_name() -> void:
	var page = await _open()
	var card = page.cards[0]
	card.new_button.pressed.emit()
	card.name_edit.text = "   "
	card.confirm_button.pressed.emit()
	check(not FileManager.has_slot(1), "no slot made without a callsign")
	check(card.name_edit.visible, "it keeps asking")
	card.cancel_button.pressed.emit()
	check(not card.name_edit.visible and card.new_button.visible, "cancel goes back")
	check(TransitionManager.captured.is_empty(), "nowhere")
	await _close(page)


func _test_load() -> void:
	_create_done(1, "Kestrel")
	PlayerProgress.add_money(300, false)
	FileManager.save_profile()
	_create_done(2, "Wren")
	var page = await _open()
	page.cards[0].load_button.pressed.emit()
	check_eq(FileManager.slot, 1, "slot 1 in use")
	check_eq(PlayerProgress.get_money(), PlayerProgress.STARTING_MONEY + 300.0, "its save loaded")
	check_eq(TransitionManager.captured, [HUB_PATH], "to the hub")
	await _close(page)


func _test_load_unfinished() -> void:
	FileManager.create_slot(1, "Kestrel")
	StoryDirector.set_flag(Onboarding.DONE_FLAG, false, false)
	FileManager.save_profile()
	_create_done(2, "Wren")
	var page = await _open()
	page.cards[0].load_button.pressed.emit()
	check_eq(TransitionManager.captured, [Onboarding.SCENE_PATH], "to the onboarding")
	await _close(page)


func _test_rename() -> void:
	_create_done(1, "Kestrel")
	_create_done(2, "Wren")
	var page = await _open()
	var card = page.cards[0]
	card.rename_button.pressed.emit()
	check_eq(card.name_edit.text, "Kestrel", "it starts from the callsign")
	card.name_edit.text = "Osprey"
	card.confirm_button.pressed.emit()
	check_eq(FileManager.slot_summary(1).get("callsign"), "Osprey", "saved")
	check_eq(card.callsign_label.text, "Osprey", "shown")
	check(not card.name_edit.visible, "and done")
	check_eq(FileManager.slot, 2, "slot 2 still in use")
	check(TransitionManager.captured.is_empty(), "staying on the page")
	await _close(page)


func _test_delete() -> void:
	_create_done(1, "Kestrel")
	_create_done(2, "Wren")
	var page = await _open()
	var card = page.cards[0]
	card.delete_button.pressed.emit()
	check(card.confirm_delete_button.visible, "it asks to confirm")
	check(FileManager.has_slot(1), "nothing deleted yet")
	card.cancel_button.pressed.emit()
	check(FileManager.has_slot(1), "cancel keeps it")
	card.delete_button.pressed.emit()
	card.confirm_delete_button.pressed.emit()
	check(not FileManager.has_slot(1), "confirmed, it's gone")
	check(card.new_button.visible, "the slot is empty")
	check(not page.back_button.disabled, "slot 2 is still loaded, so back is there")

	var current = page.cards[1]
	current.delete_button.pressed.emit()
	current.confirm_delete_button.pressed.emit()
	check(not FileManager.profile_loaded, "the slot in use deleted: nothing loaded")
	check(page.back_button.disabled, "so there is nowhere to go back to")
	await _close(page)


func _test_back() -> void:
	var page = await _open()
	check(page.back_button.disabled, "no profile, no way back")
	await _close(page)
	_create_done(1, "Kestrel")
	page = await _open()
	check(not page.back_button.disabled, "with one loaded")
	page.back_button.pressed.emit()
	check_eq(TransitionManager.captured, [HUB_PATH], "back to the hub")
	await _close(page)



func _test_damaged() -> void:
	_create_done(1, "Kestrel")
	_create_done(2, "Wren")
	var file := FileAccess.open(FileManager.slot_dir(1) + "profile.save", FileAccess.WRITE)
	file.store_string("{\"version\": \"v0")
	file.close()
	var page = await _open()
	var card = page.cards[0]
	check_eq(card.callsign_label.text, "DAMAGED", "it says so, not that it's empty")
	check(not card.new_button.visible and not card.load_button.visible and not card.rename_button.visible,
			"no new pilot, nothing to load or rename")
	check(card.delete_button.visible, "only deleting")
	card.load_requested.emit(1)
	card.create_requested.emit(1, "Heron")
	check(TransitionManager.captured.is_empty(), "asked anyway, it stays on the page")
	check(FileManager.slot == 2 and FileManager.is_slot_damaged(1), "and changes nothing")
	card.delete_button.pressed.emit()
	card.confirm_delete_button.pressed.emit()
	check_eq(card.callsign_label.text, "EMPTY", "deleted, the slot is empty")
	check(card.new_button.visible, "and takes a new pilot")
	await _close(page)


func _test_back_unfinished() -> void:
	FileManager.create_slot(1, "Kestrel")
	StoryDirector.set_flag(Onboarding.DONE_FLAG, false, false)
	var page = await _open()
	page.back_button.pressed.emit()
	check_eq(TransitionManager.captured, [HUB_PATH], "to the hub it was opened from")
	await _close(page)


func _test_quit() -> void:
	var page = await _open()
	check(not page.quit_button.disabled, "even with no profile")
	page.quit_button.pressed.emit()
	check_eq(TransitionManager.captured, ["res://game/start_menu/Exiting.tscn"], "it closes the game")
	await _close(page)


func _test_restart_as_new_pilot() -> void:
	_create_done(1, "Kestrel")
	_create_done(2, "Wren")
	PlayerProgress.add_money(300, false)
	FileManager.save_profile()
	var window = SYSTEM_WINDOW.instantiate()
	add_child(window)
	await wait_frames()

	window.new_pilot_button.pressed.emit()
	check_eq(window.new_pilot_button.text, SystemWindow.NEW_PILOT_CONFIRM, "the first click asks")
	check(StoryDirector.get_flag(Onboarding.DONE_FLAG) == true, "and deletes nothing")
	check(TransitionManager.captured.is_empty(), "or goes anywhere")

	window.new_pilot_button.pressed.emit()
	check_eq(TransitionManager.captured, [SystemWindow.BOOT_SCENE], "confirmed, the game boots again")
	PlayerProgress.add_money(999, false)
	FileManager.save_game()
	await _close(window)

	TransitionManager.captured.clear()
	var intro = INTRO.instantiate()
	add_child(intro)
	await wait_until(func(): return not TransitionManager.captured.is_empty(), 10.0)
	check_eq(TransitionManager.captured, [Onboarding.SCENE_PATH], "into the onboarding")
	check_eq(FileManager.slot, 2, "in the same slot")
	check_eq(PlayerProgress.get_callsign(), "Wren", "under the same callsign")
	check_eq(PlayerProgress.get_money(), float(PlayerProgress.STARTING_MONEY),
			"with a new pilot's money, whatever the scene being left tried to save")
	check_eq(FileManager.slot_summary(1).get("callsign"), "Kestrel", "the other pilot is untouched")
	await _close(intro)


func _test_restart_without_profile() -> void:
	var window = SYSTEM_WINDOW.instantiate()
	add_child(window)
	await wait_frames()
	check(window.new_pilot_button.disabled, "the button is off")
	await _close(window)
