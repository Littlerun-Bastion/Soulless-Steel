class_name CLIBoots
extends RefCounted

## What MechOS types when it starts, as boots for MechCLI: change the wording
## and the pacing here.
##
## MechOS states facts. It never greets, advises or says "you"; the one line
## that does is SIGN_OFF, at the end of the boot into an expedition. Under
## each command it prints what it is doing (work), then what it found (row, err).

const SIGN_OFF := "Good hunting, Pilot."
## The pilot's pulse in every boot after the remote reboot settles it. It is
## always exactly this.
const HEARTBEAT := 60
const TROBAIRITZ_PROMPT := "TROBAIRITZ>"

const ALL_PARTS := ["core", "head", "left_shoulder", "right_shoulder", "chassis", "arm_weapon_left", "arm_weapon_right"]
const WEAPON_PARTS := ["arm_weapon_left", "arm_weapon_right"]
const SENSOR_PARTS := ["left_shoulder", "right_shoulder"]
## The build's slots in the order a deployment boot checks them: slot, label,
## the frame parts that come up with it.
const SLOTS := [
	["core", "CORE", ["core"]],
	["head", "HEAD", ["head"]],
	["chassis", "CHASSIS", ["chassis"]],
	["shoulders", "SHOULDERS", ["left_shoulder", "right_shoulder"]],
	["arm_weapon_left", "LEFT ARM", ["arm_weapon_left"]],
	["arm_weapon_right", "RIGHT ARM", ["arm_weapon_right"]],
	["shoulder_weapon_left", "LEFT SHOULDER", ["shoulder_weapon_left"]],
	["shoulder_weapon_right", "RIGHT SHOULDER", ["shoulder_weapon_right"]],
]
const CHECK_RUN := 0.09
const CHECK_GAP := 0.05
const CHECK_WORK := 0.04
## What each command prints while it runs, by its first words: the ones the
## loading lines type (TransitionManager).
const WORK := {
	"home": ["saving session", "closing windows", "loading home"],
	"hangar --open": ["reading stash", "loading frame", "starting visualizer"],
	"hangar --close": ["saving build", "checking weight", "loading home"],
	"arena": ["reading arena record", "loading floor plan", "assigning opponents"],
	"arena --test": ["reading arena record", "loading floor plan", "placing targets"],
	"arena --observe": ["reading arena record", "loading floor plan", "connecting cameras"],
	"deploy": ["reading site record", "loading terrain", "plotting route in"],
	"ladder": ["connecting to ladder", "reading standings", "writing result"],
	"profile --list": ["reading drive 0", "finding pilot records"],
	"profile --delete": ["finding pilot record", "erasing blocks", "writing index"],
	"shutdown": ["saving session", "stopping services", "cutting bus c"],
}


## The opening: something that isn't a pilot gets a dead SAV running, learning
## the commands as it goes. The power it brings back trips the beacon.
## `bearing` (degrees, 0 is up) is where the one who answers comes from.
static func recovery(mecha, bearing: int, player_types := true) -> Dictionary:
	var up := MechCLI.Part.UP
	var damaged := MechCLI.Part.DAMAGED
	return {
		"title": "RECOVERY BOOT",
		"player_types": player_types,
		"start": _frame_of(mecha, MechCLI.Part.DOWN).merged({"lit": false, "volt": 0.0, "wild_link": true}),
		"steps": [
			MechCLI.wait(2.2),
			MechCLI.cmd(MechCLI.MUTATING.repeat(13), 9.0, 1.1, 1.0),
			MechCLI.work(["reading input", "matching character set", "looking up command"], 0.25),
			MechCLI.err("UNKNOWN COMMAND", 1.1),
			MechCLI.cmd("start", 3.5, 0.9, 0.85),
			MechCLI.work(["finding bus a", "closing relay a1", "reading cells #/12"], 0.2),
			MechCLI.err("BUS A: NO POWER", 0.8),
			MechCLI.cmd("start --bus b", 8.0, 0.6, 0.65),
			MechCLI.work(["finding bus b", "closing relay b1", "reading cells #/12"], 0.16),
			MechCLI.err("BUS B: NO POWER", 0.8),
			MechCLI.cmd("start --bus c", 11.0, 0.5, 0.5),
			MechCLI.work(["finding bus c", "closing relay c1", "reading cells #/12"]),
			MechCLI.state({"volt": 3.1}),
			MechCLI.row("BUS C", "3.1 V", 0.8, 0.6),
			MechCLI.work(["voltage under cutout", "opening relay c1"], 0.25),
			MechCLI.state({"volt": 0.0}),
			MechCLI.wait(1.4),
			MechCLI.cmd("start --bus c --hold", 12.0, 0.7, 0.5),
			MechCLI.work(["finding bus c", "ignoring cutout", "closing relay c1", "holding relay c1", "reading cells #/12"]),
			MechCLI.state({"volt": 4.4}),
			MechCLI.row("BUS C", "4.4 V", 0.5),
			MechCLI.work(["balancing cells #/12"]),
			MechCLI.state({"volt": 9.6}),
			MechCLI.row("BUS C", "9.6 V", 0.5, 0.5),
			MechCLI.state({"lit": true}),
			MechCLI.wait(0.8),
			MechCLI.work(["loading mechos", "checking memory #/64", "mounting drive 0", "mounting drive 1", "reading shutdown record"]),
			MechCLI.row("LAST SHUTDOWN", "ABNORMAL"),
			MechCLI.work(["reading weapon counters"]),
			MechCLI.row("ROUNDS FIRED, TOTAL", "0", 0.3, 0.6),
			MechCLI.cmd("capsule --status", 14.0, 0.45, 0.35),
			MechCLI.work(["opening capsule port", "reading hatch sensors #/4"]),
			MechCLI.row("HATCH", "FAULT, SEALED", 0.3, 0.16, true),
			MechCLI.row("CAPSULE TEMP", "-41°C"),
			MechCLI.work(["listening for heartbeat", "listening for breathing"], 0.35),
			MechCLI.row("PILOT VITALS", "NO SIGNAL", 0.8, 0.9, true),
			MechCLI.cmd("link --status", 14.0, 0.45, 0.25),
			MechCLI.work(["opening neural link", "finding carrier", "reading channels #/256"]),
			MechCLI.state({"link": true}),
			MechCLI.row("NEURAL LINK", "ACTIVE", 0.5, 0.6),
			MechCLI.work(["reading pilot record", "comparing signal to pilot record", "tracing signal to capsule"], 0.22),
			MechCLI.err("LINK ACTIVE, NO PILOT", 0.8),
			MechCLI.err("BOOT HALTED: PILOT REQUIRED", 1.7, true),
			MechCLI.cmd("boot --ignore capsule", 16.0, 0.8, 0.1),
			MechCLI.work(["reading boot list", "removing capsule", "writing boot list"]),
			MechCLI.row("CAPSULE", "IGNORED", 0.3, 0.4),
			MechCLI.work(["loading core image", "checking core #/16", "starting core"], 0.1),
			MechCLI.state({"parts": MechCLI.parts(["core", "head"], up)}),
			MechCLI.row("CORE", "ONLINE"),
			MechCLI.work(["opening coolant valves", "turning generator over"], 0.2),
			MechCLI.state({"volt": 11.2}),
			MechCLI.row("GENERATOR", "4 %", 0.5),
			MechCLI.work(["loading weapon drivers", "testing trigger lines"], 0.1),
			MechCLI.state({"parts": MechCLI.parts(WEAPON_PARTS, up)}),
			MechCLI.row("WEAPONS", "ONLINE"),
			MechCLI.work(["pinging sensors #/6"], 0.1),
			MechCLI.state({"parts": MechCLI.parts(SENSOR_PARTS, damaged)}),
			MechCLI.row("SENSORS", "OFFLINE", 0.3, 0.16, true),
			MechCLI.work(["testing leg motors #/8"], 0.1),
			MechCLI.state({"parts": MechCLI.parts(["chassis"], damaged)}),
			MechCLI.row("MOBILITY", "OFFLINE", 0.3, 0.16, true),
			MechCLI.work(["reading damage report", "damage over limit"], 0.2),
			MechCLI.row("SAFETY FLAG", "RAISED, AUTO"),
			MechCLI.work(["choosing distress channel", "reading position", "warming transmitter"], 0.2),
			MechCLI.row("DISTRESS BEACON", "ON, AUTO", 0.6, 0.6),
			MechCLI.work(["sending position", "listening"], 0.22),
			MechCLI.row("REPLY", "NONE", 1.0, 0.2),
			MechCLI.work(["sending position", "listening"], 0.22),
			MechCLI.row("REPLY", "NONE", 1.0, 0.2),
			MechCLI.work(["sending position", "listening"], 0.22),
			MechCLI.row("REPLY", "1 CONTACT, BEARING %03d" % bearing, 1.6, 0.7, true),
			MechCLI.work(["tracking contact"], 0.3),
			MechCLI.row("RANGE", "CLOSING", 0.5, 1.8, true),
		],
	}


## Trobairitz restarts the player's SAV from hers. She reads the pilot's pulse
## three times, because it keeps changing.
static func remote_reboot(mecha) -> Dictionary:
	var damaged := MechCLI.Part.DAMAGED
	var start := _frame_of(mecha, MechCLI.Part.UP)
	start.parts.merge(MechCLI.parts(SENSOR_PARTS + ["chassis"], damaged), true)
	return {
		"title": "REMOTE SESSION: TROBAIRITZ",
		"prompt": TROBAIRITZ_PROMPT,
		"start": start.merged({"volt": 11.2, "bpm": 11, "link": true, "wild_link": true}),
		"steps": [
			MechCLI.wait(0.7),
			MechCLI.cmd("connect --nearest", 20.0),
			MechCLI.work(["scanning for sav signals", "asking for access"], 0.2),
			MechCLI.row("HANDSHAKE", "ACCEPTED", 0.5, 0.5),
			MechCLI.cmd("capsule --status", 20.0),
			MechCLI.work(["opening capsule port", "listening for heartbeat"], 0.2),
			MechCLI.row("PILOT VITALS", "11 BPM", 0.6, 0.9, true),
			MechCLI.state({"bpm": 240}),
			MechCLI.cmd("capsule --status", 24.0),
			MechCLI.work(["listening for heartbeat"], 0.2),
			MechCLI.row("PILOT VITALS", "240 BPM", 0.5, 1.0, true),
			MechCLI.state({"bpm": HEARTBEAT}),
			MechCLI.cmd("capsule --status", 10.0),
			MechCLI.work(["listening for heartbeat"], 0.2),
			MechCLI.row("PILOT VITALS", "%d BPM" % HEARTBEAT, 0.5, 1.1),
			MechCLI.cmd("restart --all", 20.0),
			MechCLI.work(["stopping services #/9", "clearing faults #/14", "starting core"], 0.12),
			MechCLI.state({"volt": 18.0}),
			MechCLI.row("CORE", "ONLINE"),
			MechCLI.work(["loading weapon drivers"], 0.12),
			MechCLI.row("WEAPONS", "ONLINE"),
			MechCLI.work(["pinging sensors #/6"], 0.12),
			MechCLI.row("SENSORS", "DAMAGED", 0.3, 0.16, true),
			MechCLI.work(["testing leg motors #/8"], 0.12),
			MechCLI.row("MOBILITY", "DAMAGED", 0.3, 0.16, true),
			MechCLI.work(["testing coolant pumps #/2"], 0.12),
			MechCLI.row("COOLING", "DAMAGED", 0.3, 0.16, true),
			MechCLI.work(["reading damage report"], 0.12),
			MechCLI.row("SAFETY FLAG", "RAISED", 0.3, 1.2),
		],
	}


## The way into a fight: a check of what `mecha` is really fitted with, fast.
## `command` is the one the loading screen typed, already run.
static func deployment(mecha, title: String, command: String, sign_off := "") -> Dictionary:
	var steps := [MechCLI.cmd(command, 1000.0, 0.1), _quick_work(get_work(command)),
			_check("PILOT", str(mecha.callsign)), _check("NEURAL LINK", "OK"),
			_quick_work(["pinging slots", "reading part records"])]
	for slot in SLOTS:
		var part = mecha.build.get(slot[0])
		if not part:
			continue
		steps.append(MechCLI.state({"parts": MechCLI.parts(slot[2], MechCLI.Part.UP)}))
		steps.append(_check(slot[1], _part_name(part)))
	steps.append_array([
		_quick_work(["turning generator over", "opening coolant valves"]),
		_check("GENERATOR", "OK"),
		_check("COOLANT", "OK"),
		_quick_work(["weighing frame"]),
		_check("LOAD", "%s / %s t" % [MechUI.fmt(snappedf(mecha.get_total_weight(), 0.1)), MechUI.fmt(snappedf(mecha.get_stat("weight_capacity"), 0.1))]),
		_check("OUTSIDE TEMP", "%d°C" % roundi(mecha.AMBIENT_TEMP)),
		_quick_work(["warming sensors", "testing trigger lines"]),
		_check("SENSORS", "OK"),
		_check("WEAPONS", "OK"),
		MechCLI.row("ALL CHECKS", "PASSED", 0.25, 0.6, true),
	])
	return {
		"title": title,
		"sign_off": sign_off,
		"start": _frame_of(mecha, MechCLI.Part.DOWN).merged({"volt": 24.0, "bpm": HEARTBEAT, "link": true}),
		"steps": steps,
	}


## What MechOS types to leave for a site.
static func deploy_command(site: String) -> String:
	return "deploy --site " + site.to_lower().replace(" ", "-")


## What `command` prints while it runs: WORK's longest entry that begins it.
static func get_work(command: String) -> Array:
	var best := ""
	for start: String in WORK:
		if command.begins_with(start) and start.length() > best.length():
			best = start
	return WORK.get(best, [])


static func _quick_work(lines: Array) -> Dictionary:
	return MechCLI.work(lines, CHECK_WORK)


static func _check(label: String, value: String) -> Dictionary:
	return MechCLI.row(label, value, CHECK_RUN, CHECK_GAP)


# The frame panel for this mecha, every fitted part in `part_state`.
static func _frame_of(mecha, part_state: MechCLI.Part) -> Dictionary:
	var fitted := []
	for slot in SLOTS:
		if mecha.build.get(slot[0]):
			fitted.append_array(slot[2])
	var chassis = mecha.build.get("chassis")
	var core = mecha.build.get("core")
	return {
		"parts": MechCLI.parts(fitted, part_state),
		"legs": chassis == null or bool(chassis.is_legs),
		"frame": _part_name(core) if core else "",
	}


static func _part_name(part) -> String:
	var part_name = part.get("part_name")
	return str(part_name) if part_name else str(part.get("part_id"))
