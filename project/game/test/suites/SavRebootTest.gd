extends TestSuite

const REBOOT := preload("res://game/onboarding/SavReboot.tscn")

const MECHA := preload("res://game/mecha/Mecha.tscn")

var _reboot = null
var _mecha: Mecha = null


func run_tests() -> void:
	_mecha = MECHA.instantiate()
	_mecha.mech_inventory = Inventory.new()
	add_child(_mecha)
	_mecha.set_parts_from_design(PlayerProgress.DEFAULT_MECHA)
	_mecha.set_pause(true)
	await case("the reboot cuts the screen to black and types its boot log", _test_black_and_log)
	await case("then the picture comes back and the reboot ends", _test_picture_back)
	_mecha.queue_free()


func before_each() -> void:
	if is_instance_valid(_reboot):
		_reboot.queue_free()
		await wait_frames(2)
	_reboot = REBOOT.instantiate()
	_reboot.mecha = _mecha
	add_child(_reboot)
	await wait_frames(1)


func _test_black_and_log() -> void:
	check(not _reboot.is_covering(), "nothing covers the screen before it plays")

	_reboot.play()
	var black := await wait_until(func(): return _reboot.is_covering(), 2.0)
	var typed := await wait_until(func(): return "TROBAIRITZ> connect --nearest" in _reboot.get_log_text(), 6.0)

	check(black, "the screen goes black")
	check(typed, "and her session types out over it, with her name on the prompt")
	check(_reboot.layer < ShaderEffects.layer, "under the CRT effect, which bends it with the rest")


func _test_picture_back() -> void:
	var finished := [0]
	_reboot.finished.connect(func(): finished[0] += 1)

	_reboot.play()
	var done := await wait_until(func(): return finished[0] > 0, 30.0)

	check(done, "the reboot ends")
	check_eq(finished[0], 1, "once")
	check(not _reboot.is_covering(), "with the picture back")
	for line in ["SENSORS", "MOBILITY", "SAFETY FLAG"]:
		check(line in _reboot.get_log_text(), "the log reported %s" % line)
