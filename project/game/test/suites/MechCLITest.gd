extends TestSuite

# MechCLITest: the MechOS command line.
#   - no boot can be skipped, and none ends before the scene says it is ready
#   - the boot into an expedition is short, names what is really fitted and
#     signs off; no other boot does
#   - the opening's commands are typed badly at first, better as it goes, and
#     are right by the time they run; the player's keys can type them
#   - every command prints what it is doing
#   - the picture collapses to black and unfolds again (ShaderEffects)
#   - it is MechOS everywhere, and loading lines are commands

const MECHA := preload("res://game/mecha/Mecha.tscn")
const LONGEST_DEPLOYMENT := 7.0
const SHORTEST_OPENING := 40.0
const OLD_NAMES := ["HunterOS", "SAV-OS", "NEURALOS", "NeuralOS"]
const GAME_DIR := "res://game"
const TEST_FILES := "res://game/test"

var _cli: MechCLI = null
var _mecha: Mecha = null


func run_tests() -> void:
	_mecha = MECHA.instantiate()
	_mecha.mech_inventory = Inventory.new()
	add_child(_mecha)
	_mecha.set_parts_from_design(PlayerProgress.DEFAULT_MECHA)
	_mecha.callsign = "Heron"
	_mecha.set_pause(true)

	await case("no boot can be skipped", _test_no_skip)
	await case("a boot waits on its last check until the scene is ready", _test_waits_for_release)
	await case("the boot into an expedition is short, and signs off", _test_deployment)
	await case("it names the parts really fitted", _test_names_parts)
	await case("the opening finds no pilot, and says nothing to one", _test_no_pilot)
	await case("the pulse settles on one number for good", _test_pulse)
	await case("the opening's commands glitch, less and less, and come out right", _test_glitch)
	await case("the first thing typed never finds its letters", _test_never_settles)
	await case("the runes keep changing, and the line holds still under them", _test_runes)
	await case("nobody else's commands glitch", _test_no_glitch_elsewhere)
	await case("the player's keys type the opening's commands", _test_player_types)
	await case("left alone, the commands type themselves", _test_types_itself)
	await case("a small log types its lines in order", _test_small_log)
	await case("every command prints what it is doing before what it found", _test_work)
	await case("a line of work counts up", _test_counts_up)
	await case("the picture collapses, then unfolds", _test_picture)
	await case("leaving mid-collapse doesn't leave the picture folded", _test_picture_left)
	await case("a loading line prints its work above the prompt", _test_loading_work)
	await case("it is MechOS everywhere", _test_one_name)
	await case("every loading line is a command", _test_loading_lines)
	_mecha.queue_free()


func before_each() -> void:
	if is_instance_valid(_cli):
		_cli.queue_free()
	_cli = MechCLI.new()
	add_child(_cli)
	await wait_frames(1)


func _boots() -> Dictionary:
	return {
		"opening": CLIBoots.recovery(_mecha, 327, false),
		"remote reboot": CLIBoots.remote_reboot(_mecha),
		"expedition": CLIBoots.deployment(_mecha, "DEPLOYMENT: HELWAN", "deploy --site helwan", CLIBoots.SIGN_OFF),
		"arena": CLIBoots.deployment(_mecha, "ARENA", "arena --start"),
	}


func _press(action: String) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)


func _press_key(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)
	await wait_frames(1)


func _test_no_skip() -> void:
	var boots := _boots()
	for boot_name in boots:
		_cli.play(boots[boot_name])
		_cli.release()
		_cli.time = 1.0
		for action in ["skip", "confirm", "interact", "arm_weapon_left_shoot"]:
			_press(action)
		for key in [KEY_SPACE, KEY_ENTER, KEY_ESCAPE]:
			await _press_key(key)
		check(_cli.is_covering() and _cli.time < 2.5, "the %s boot plays on (%.1fs in)" % [boot_name, _cli.time])


func _test_waits_for_release() -> void:
	var opened := [0]
	_cli.opening.connect(func(): opened[0] += 1)
	_cli.play(_boots().expedition)
	_cli.time = _cli.get_length() - 4.0
	await wait_seconds(6.0)
	check(_cli.is_covering() and opened[0] == 0, "it covers the screen for as long as it takes")
	check(not "ALL CHECKS: PASSED" in _cli.get_log_text(), "with the last check still running")

	_cli.release()
	var over := await wait_until(func(): return opened[0] > 0, 8.0)
	check(over and "ALL CHECKS: PASSED" in _cli.get_log_text(), "then passes it, and opens")
	var gone := await wait_until(func(): return not _cli.is_playing(), 5.0)
	check(gone and not _cli.visible, "and goes away")


func _test_deployment() -> void:
	var boots := _boots()
	_cli.play(boots.expedition)
	check(_cli.get_length() <= LONGEST_DEPLOYMENT, "over in %.1fs" % _cli.get_length())
	check_eq(boots.expedition.sign_off, "Good hunting, Pilot.", "ending on the one line that talks")
	check_eq(boots.arena.sign_off, "", "which the Arena's doesn't have")


func _test_names_parts() -> void:
	_cli.play(_boots().expedition)
	_cli.time = _cli.get_length()
	var log_text := _cli.get_log_text()
	check("PILOT: Heron" in log_text, "the pilot")
	for slot in ["core", "head", "chassis", "arm_weapon_left"]:
		check(CLIBoots._part_name(_mecha.build[slot]) in log_text, "the %s (%s)" % [slot, CLIBoots._part_name(_mecha.build[slot])])
	check(not "LEFT SHOULDER" in log_text, "and no row for a slot with nothing in it")
	var parts: Dictionary = _cli.get_state().parts
	check(parts.values().all(func(part): return part == MechCLI.Part.UP), "every part of the frame is up")


func _test_no_pilot() -> void:
	var boot: Dictionary = _boots().opening
	_cli.play(boot)
	check(_cli.get_length() >= SHORTEST_OPENING, "it takes its time (%.0fs)" % _cli.get_length())
	check_eq(boot.get("sign_off", ""), "", "no last line")
	_cli.time = _cli.get_length()
	var log_text := _cli.get_log_text()
	for line in ["PILOT VITALS: NO SIGNAL", "NEURAL LINK: ACTIVE", "! LINK ACTIVE, NO PILOT", "ROUNDS FIRED, TOTAL: 0", "BEARING 327"]:
		check(line in log_text, line)
	check(log_text.find("DISTRESS BEACON") > log_text.find("BUS C: 9.6 V"), "the beacon comes on after the power")
	check(log_text.find("1 CONTACT") > log_text.find("DISTRESS BEACON"), "and somebody answers it after that")
	check(not "AVIS" in log_text, "MechOS never names what is aboard")


func _test_pulse() -> void:
	var boots := _boots()
	_cli.play(boots["remote reboot"])
	_cli.time = _cli.get_length()
	var pulse: int = _cli.get_state().bpm
	_cli.play(boots.expedition)
	check_eq(pulse, 60, "sixty after the remote reboot")
	check_eq(_cli.get_state().bpm, pulse, "and the same in the boots after it")


func _test_glitch() -> void:
	var boot: Dictionary = _boots().opening
	_cli.play(boot)
	var commands := _cli._events.filter(func(event): return event.kind == "cmd")
	var levels := commands.map(func(event): return event.glitch)
	var sorted := levels.duplicate()
	sorted.sort()
	sorted.reverse()
	check_eq(levels, sorted, "each command is typed no worse than the one before")
	check(levels.back() < 0.2 and levels.front() > 0.8, "from bad to nearly clean")

	_cli.set_process(false)
	var wrong := false
	for event in commands.slice(1):
		_cli.time = event.typed_by - 0.02
		wrong = wrong or MechCLI.MUTATING in _cli.get_typed_text()
		_cli.time = event.shown_at - 0.05
		check_eq(_cli.get_typed_text(), event.text, "right by the time it runs")
	check(wrong, "the letters are looked for first")
	_cli.time = commands[0].typed_by
	check(_cli.get_glitch() > 0.3, "and the screen tears with it")
	_cli.time = commands[0].shown_at + 1.0
	check_eq(_cli.get_glitch(), 0.0, "but not under MechOS's own output")


func _test_never_settles() -> void:
	_cli.play(_boots().opening)
	_cli.set_process(false)
	var first: Dictionary = _cli._events.filter(func(event): return event.kind == "cmd")[0]
	_cli.time = first.shown_at - 0.05
	check_eq(_cli.get_typed_text(), MechCLI.MUTATING.repeat(first.text.length()), "not one letter on the line")
	_cli.time = first.shown_at + 0.1
	check("> " + MechCLI.MUTATING in _cli.get_log_text(), "nor in the log")
	var letters := RegEx.create_from_string("[a-z]")
	check(letters.search(first.text) == null, "and no k")


func _rune(at_clock: float, width := 12.0) -> PackedVector2Array:
	_cli._clock = at_clock
	var strokes := PackedVector2Array()
	_cli._add_rune(strokes, Vector2(100, 100), width, 3)
	return strokes


func _test_runes() -> void:
	var shapes := {}
	var empty := 0
	for i in 60:
		var rune := _rune(i / 60.0)
		shapes[rune] = true
		empty += int(rune.is_empty())
		for point in rune:
			if point.x < 100 or point.x > 112 or point.y < 80 or point.y > 100:
				check(false, "a stroke left its place: %s" % point)
	check(shapes.size() > 25, "a second shows many shapes (%d)" % shapes.size())
	check(empty <= 3, "and hardly ever none (%d frames)" % empty)

	check_eq(_cli._width_to("start --bus", 11), _cli._width("start --bus"), "and stands where its letter will")


func _test_no_glitch_elsewhere() -> void:
	var boots := _boots()
	for boot_name in ["remote reboot", "expedition", "arena"]:
		check(not boots[boot_name].steps.any(func(step): return step.get("glitch", 0.0) > 0.0), boot_name)


func _test_player_types() -> void:
	var boot := {"player_types": true, "steps": [MechCLI.cmd("start", 1.0, 0.2), MechCLI.wait(30.0)]}
	_cli.play(boot)
	await wait_frames(2)
	check_eq(_cli.get_typed_text(), "", "nothing is typed before a key")
	for i in 5:
		await _press_key(KEY_J)
		await wait_frames(1)
	var ran := await wait_until(func(): return "> start" in _cli.get_log_text(), 1.0)
	check(ran, "five keys type the five letters, whichever they are")


func _test_types_itself() -> void:
	var boot := {"player_types": true, "steps": [MechCLI.cmd("start", 10.0, 0.2), MechCLI.cmd("again", 10.0, 0.2), MechCLI.wait(30.0)]}
	_cli.play(boot)
	var ran := await wait_until(func(): return "> start" in _cli.get_log_text(), MechCLI.IDLE_BEFORE_TYPING + 3.0)
	check(ran, "after a moment without a key it goes on")
	await wait_seconds(0.3)
	check(_cli.get_typed_text() != "", "and doesn't wait again at the next one")


func _test_small_log() -> void:
	var small := CLILog.new()
	add_child(small)
	small.add_command("legs --test", CLIBoots.TROBAIRITZ_PROMPT)
	small.add_work(["reading motors #/8"])
	small.add_result("DRIVE", "OK")
	check(small.is_typing(), "it types")
	var done := await wait_until(func(): return not small.is_typing(), 5.0)
	check(done, "and finishes")
	check_eq(small.get_text(), "TROBAIRITZ> legs --test\nreading motors 8/8\nDRIVE: OK", "with every line")
	small.queue_free()


func _test_work() -> void:
	var boots := _boots()
	for boot_name in boots:
		var steps: Array = boots[boot_name].steps
		for i in steps.size():
			if steps[i].kind == "cmd" and steps[i + 1].kind != "work":
				check(false, "%s: \"%s\" says nothing of what it does" % [boot_name, steps[i].text])
		for step in steps:
			for line: String in step.get("lines", []):
				check(line == line.to_lower() and not "you" in line, "\"%s\" isn't MechOS's voice" % line) if line != line.to_lower() or "you" in line else null
	_cli.play(boots.opening)
	_cli.time = _cli.get_length()
	var log_text := _cli.get_log_text()
	check(log_text.find("> link --status") < log_text.find("comparing signal to pilot record"), "the command, then its work")
	check(log_text.find("comparing signal to pilot record") < log_text.find("! LINK ACTIVE, NO PILOT"), "then what it found")


func _test_counts_up() -> void:
	check_eq(MechCLI.count_up("reading cells #/12", 0.0), "reading cells 0/12", "from nothing")
	check_eq(MechCLI.count_up("reading cells #/12", 0.5), "reading cells 6/12", "up")
	check_eq(MechCLI.count_up("reading cells #/12", 9.0), "reading cells 12/12", "to all of them")
	check_eq(MechCLI.count_up("starting core", 0.5), "starting core", "and a line without a count stays as it is")


func _picture_bands() -> float:
	return ShaderEffects.VCREffect.material.get_shader_parameter("noiseQuality")


func _test_picture() -> void:
	ShaderEffects.set_picture(1.0)
	_cli.play({"steps": [MechCLI.wait(0.5)]})
	_cli.release()
	var seen := {"lowest": INF, "at_open": INF}
	_cli.opening.connect(func(): seen.at_open = _picture_bands())
	while _cli.is_playing():
		seen.lowest = minf(seen.lowest, _picture_bands())
		await wait_frames(1)
	check(seen.at_open < 20.0, "collapsed when the boot gives way (%.1f bands)" % seen.at_open)
	check(seen.lowest <= 1.5, "to black (%.1f)" % seen.lowest)
	check_eq(_picture_bands(), ShaderEffects.OPEN_QUALITY, "and all there at the end")


func _test_picture_left() -> void:
	_cli.play({"steps": [MechCLI.wait(0.1)]})
	_cli.release()
	await wait_until(func(): return not _cli.is_covering(), 3.0)
	_cli.queue_free()
	await wait_frames(2)
	check_eq(_picture_bands(), ShaderEffects.OPEN_QUALITY, "it comes back whole")


func _test_loading_work() -> void:
	for command in ["home", "hangar --open", "hangar --close", "arena --test", "deploy --site helwan", "ladder --sync", "profile --list", "profile --delete", "shutdown"]:
		check(not CLIBoots.get_work(command).is_empty(), command)
	check(CLIBoots.get_work("arena --test") != CLIBoots.get_work("arena --start"), "the longest match is the one that counts")
	check(CLIBoots.get_work("parts --clear").is_empty(), "none for a command that has none")
	check(TransitionManager.CommandLine.shows_work, "the loading line shows it")


func _test_one_name() -> void:
	for path in _files(GAME_DIR):
		var text := FileAccess.get_file_as_string(path)
		for old_name in OLD_NAMES:
			check(not old_name in text, "%s says %s" % [path, old_name]) if old_name in text else null
	check(true, "no file calls it anything else")


func _test_loading_lines() -> void:
	var calls := RegEx.create_from_string("(?:transition_to|Home\\.go)\\([^\\n]*?\"([^\"\\n]*)\"[^\"\\n]*\\)")
	var command := RegEx.create_from_string("^$|^[a-z]+( --[a-z]+( [a-z-]+)?)?$|^res://")
	var found := 0
	for path in _files(GAME_DIR):
		if not path.ends_with(".gd"):
			continue
		for call: RegExMatch in calls.search_all(FileAccess.get_file_as_string(path)):
			found += 1
			var line := call.get_string(1)
			if command.search(line) == null and not "deploy_command" in call.get_string():
				check(false, "%s: \"%s\"" % [path, line])
	check(found > 10, "%d of them looked at" % found)
	for mode in SimulatorWindow.MODES:
		check(command.search(mode.loading) != null, "the simulator's \"%s\"" % mode.loading)


func _files(dir: String) -> Array[String]:
	var result: Array[String] = []
	if dir == TEST_FILES:
		return result
	for sub in DirAccess.get_directories_at(dir):
		result.append_array(_files(dir.path_join(sub)))
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in ["gd", "tscn", "tres"]:
			result.append(dir.path_join(file))
	return result
