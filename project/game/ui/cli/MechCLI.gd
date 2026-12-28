class_name MechCLI
extends Control

## The MechOS command line, full screen: plays a boot, a list of steps
## (CLIBoots writes them), then collapses, and the picture under it unfolds
## (ShaderEffects.set_picture).
##
##   left    the log: commands, results whose dots run out while they are
##           checked, errors. The command being typed is on the bottom line.
##   right   the machine: the frame with its parts coming up, the pilot's
##           vitals and neural link, the bus voltage, memory.
##
## A boot can't be skipped. It is a Dictionary:
##   title         shown in the frame's title bar
##   prompt        before each command (">" for the SAV itself)
##   steps         the step list, in order (kinds below)
##   start         what the panels show at the start (STATE_DEFAULTS)
##   sign_off      a last line, alone on the black ("" for none)
##   player_types  whether the player's key presses type the commands; left
##                 alone for IDLE_BEFORE_TYPING s, it goes on by itself
##                 until a key is pressed again
##
## Steps, made by the static functions below:
##   cmd     typed at `speed` characters a second, kept `hold` s, then run.
##           `glitch` (0..1) is how badly it is typed. It is typed in the
##           Entity's own script (_draw_rune): each character keeps changing
##           shape until it finds the right letter, longer the worse the
##           typing, and the line tears (CLIGlitch). MUTATING in the text is
##           a character that never finds one.
##   work    what the command is doing, a dim line each, `each` s apart. "#/12"
##           in a line counts up to 12, over COUNT_LINES times as long.
##   row     a label, dots for `run` s, then its value; `gap` s before the
##           next step. `hot` draws the value bright.
##   err     "! text"; `inverted` for a full stop
##   wait    nothing for some seconds
##   state   changes what the panels show
##
## The script waits before its last row until release() is called, so a boot
## never ends on a map that isn't ready.
##
## Colours and fonts come from MechTheme.

## The script is over and the picture starts to open.
signal opening
## Nothing of it is left on the screen.
signal closed

const THEME := preload("res://game/ui/mech_os/MechTheme.tres")
const OUTLINES: WireframeOutlines = preload("res://game/ui/wireframe/wireframe_outlines.tres")
const GLITCH_SHADER := preload("res://game/ui/cli/CLIGlitch.gdshader")

const SCREEN := Vector2(1920, 1080)
const TEXT := 32
const SMALL := 16
const SIGN_OFF := 48
const ROW := 28.0
const FRAME := Rect2(72, 56, 1776, 968)
const TITLE_HEIGHT := 48.0
const PANEL_LEFT := 1284.0
const PANEL_X := 1308.0
const PANEL_END := 1824.0
const COMMAND_TOP := 952.0
const LOG_X := 180.0
const VALUE_X := 656.0
const TIME_X := 96.0
const LOG_BOTTOM := 928.0
const LOG_ROWS := 28
const DOT := 4.0
const DOT_STEP := 12.0

const MAX_STEP := 0.1
const IDLE_BEFORE_TYPING := 1.5
const LIT_AFTER := 0.7
const SIGN_OFF_DELAY := 0.25
const SIGN_OFF_SPEED := 34.0
const SIGN_OFF_HOLD := 1.1
const COLLAPSE_TIME := 0.4
const OPEN_TIME := 1.3
const COUNT_LINES := 3.0
const WORK_X := 212.0
const WORK_LIGHT := 0.62
const FULL_VOLTAGE := 28.0
const RUN_VOLTAGE := 8.0
const TRACE_SPEED := 150.0
const MUTATING := "\u25A1"
## How long (s) a character of a glitching command looks for its letter: at
## least SEARCH_LEAST, and up to SEARCH_MOST more at glitch 1. For the last
## SEARCH_FLICKER of it the letter shows through now and then.
const SEARCH_LEAST := 0.14
const SEARCH_MOST := 0.85
const SEARCH_FLICKER := 0.12
## A rune: strokes between points of a small lattice, RUNE_SIZE px, each
## stroke coming and going on its own clock (changes a second).
const RUNE_SIZE := Vector2(12, 20)
const RUNE_STEP := 3.0
## The room between runes that have no letter to stand in for.
const RUNE_GAP := 7.0
const RUNE_POINTS := Vector2i(3, 4)
const RUNE_CHANGES := Vector2(9.0, 22.0)
const RUNE_STROKES := 0.34
const RUNE_SLANTS := 0.08
const RUNE_WIDTH := 2.0
## How hard the line tears (CLIGlitch) at glitch 1: under this the runes can
## still be made out.
const TEAR := 0.6

const PARTS := ["core", "head", "left_shoulder", "right_shoulder", "chassis", "arm_weapon_left",
		"arm_weapon_right", "shoulder_weapon_left", "shoulder_weapon_right"]
enum Part { NONE, DOWN, DAMAGED, UP }
const STATE_DEFAULTS := {
	"lit": true,       # the frame and panels are on
	"volt": 24.0,
	"bpm": 0,          # 0: no signal
	"link": false,
	"wild_link": false,  # the link's trace is no pilot's
	"legs": true,      # two legs, or one hull
	"frame": "",
	"parts": {},       # PARTS name -> Part
}
## Where each outline of the frame readout goes: outline, centre, mirrored,
## the part it belongs to (WireframeDisplay's layout). Drawn in this order.
const LEGS := [["chassis_leg", Vector2(-33, 63), false, "chassis"], ["chassis_leg", Vector2(32, 62), true, "chassis"]]
const HULL := [["chassis_single", Vector2.ZERO, false, "chassis"]]
const BODY := [
	["shoulder", Vector2(-37, 4), false, "left_shoulder"], ["shoulder", Vector2(37, 4), true, "right_shoulder"],
	["weapon", Vector2(-39, -27), false, "arm_weapon_left"], ["weapon", Vector2(39, -27), true, "arm_weapon_right"],
	["core", Vector2.ZERO, false, "core"],
	["weapon", Vector2(-21, 23), false, "shoulder_weapon_left"], ["weapon", Vector2(21, 23), true, "shoulder_weapon_right"],
	["head", Vector2.ZERO, false, "head"],
]
const FRAME_CENTRE := Vector2(1566, 318)
const FRAME_ZOOM := 1.75

var time := 0.0
var _boot := {}
var _events: Array[Dictionary] = []
var _script_end := 0.0
var _hold_at := 0.0
var _playing := false
var _opened := false
var _released := false
# Runs on while a command waits for the player's next key, so the characters
# still looking for their letter keep changing.
var _clock := 0.0
var _waiting := 0.0
var _keys := 0
var _idle := 0.0
var _typing_event := -1
var _types_itself := false
var _glitch: ColorRect
var _text_font: Font
var _caps_font: Font
var _grid := PackedVector2Array()


static func cmd(text: String, speed := 14.0, hold := 0.45, glitch := 0.0) -> Dictionary:
	return {"kind": "cmd", "text": text, "speed": speed, "hold": hold, "glitch": glitch}


static func work(lines: Array, each := 0.13) -> Dictionary:
	return {"kind": "work", "lines": lines, "each": each}


static func row(label: String, value: String, run := 0.3, gap := 0.16, hot := false) -> Dictionary:
	return {"kind": "row", "text": label, "value": value, "run": run, "gap": gap, "hot": hot}


static func err(text: String, gap := 0.7, inverted := false) -> Dictionary:
	return {"kind": "err", "text": text, "gap": gap, "inverted": inverted}


static func wait(seconds: float) -> Dictionary:
	return {"kind": "wait", "gap": seconds}


static func state(changes: Dictionary) -> Dictionary:
	return {"kind": "state", "changes": changes}


## `names` (PARTS) all in one Part state, for state()'s "parts".
static func parts(names: Array, part_state: Part) -> Dictionary:
	var result := {}
	for part_name in names:
		result[part_name] = part_state
	return result


## A line of work as it reads `share` (0..1) of the way through it.
static func count_up(line: String, share: float) -> String:
	var at := line.find("#/")
	if at < 0:
		return line
	return line.replace("#/", "%d/" % ceili(line.substr(at + 2).to_int() * clampf(share, 0.0, 1.0)))


func _ready() -> void:
	theme = THEME
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = SCREEN
	_text_font = THEME.get_font(&"font", &"LabelMeta")
	_caps_font = THEME.get_font(&"font", &"LabelTitle")
	for y in range(64, 1040, 40):
		for x in range(80, 1860, 40):
			_grid.append_array([Vector2(x, y), Vector2(x + 2, y)])
	_glitch = _shader_rect(GLITCH_SHADER)
	visible = false
	set_process(false)


func play(boot: Dictionary) -> void:
	_boot = {"title": "", "prompt": ">", "steps": [], "start": {}, "sign_off": "", "player_types": false}
	_boot.merge(boot, true)
	_compile()
	time = 0.0
	_opened = false
	_released = false
	_waiting = 0.0
	_typing_event = -1
	_types_itself = false
	_playing = true
	visible = true
	set_process(true)
	queue_redraw()


## What the boot covers is ready: it may end.
func release() -> void:
	_released = true


func is_playing() -> bool:
	return _playing


## Whether it still hides what is under it.
func is_covering() -> bool:
	return _playing and not _opened


## Takes it off the screen at once.
func stop() -> void:
	if not _playing:
		return
	var was_open := _opened
	_opened = true
	ShaderEffects.set_picture(1.0)
	if not was_open:
		opening.emit()
	_close()


# Gone in the middle of it (the scene was left): the picture isn't left folded.
func _exit_tree() -> void:
	if _playing:
		ShaderEffects.set_picture(1.0)


## Seconds from the start until the picture opens, if nothing holds it.
func get_length() -> float:
	return _script_end + _sign_off_time() + COLLAPSE_TIME


## The log so far, a line a row, as it reads on the screen.
func get_log_text() -> String:
	var lines: Array[String] = []
	for event in _events:
		if time < event.shown_at:
			continue
		match event.kind:
			"cmd": lines.append("%s %s" % [_boot.prompt, event.text])
			"err": lines.append("! " + event.text)
			"work": lines.append(count_up(event.text, (time - event.at) / event.run))
			"row": lines.append(event.text + (": " + event.value if time >= event.at + event.run else ""))
	return "\n".join(lines)


## What is on the bottom line now, a MUTATING for each character that hasn't
## found its letter.
func get_typed_text() -> String:
	var event := _typing()
	return _typed_text(event) if not event.is_empty() else ""


func get_state() -> Dictionary:
	var result := STATE_DEFAULTS.duplicate(true)
	result.merge(_boot.get("start", {}).duplicate(true), true)
	for event in _events:
		if event.kind == "state" and time >= event.at:
			var changes: Dictionary = event.changes.duplicate(true)
			if changes.has("parts"):
				result.parts.merge(changes.parts, true)
				changes.erase("parts")
			result.merge(changes, true)
	return result


# ---- Time ----

# Works out when each step comes ("at"), and when it is in the log
# ("shown_at": a command only once it has run).
func _compile() -> void:
	_events.clear()
	var at := 0.0
	_hold_at = -1.0
	for step: Dictionary in _boot.steps:
		if step.kind == "work":
			for line: String in step.lines:
				var run: float = step.each * (COUNT_LINES if "#/" in line else 1.0)
				_events.append({"kind": "work", "text": line, "run": run, "at": at, "shown_at": at})
				at += run
			continue
		var event := step.duplicate(true)
		event.at = at
		event.shown_at = at
		match event.kind:
			"cmd":
				event.typed_by = at + event.text.length() / float(event.speed)
				event.shown_at = event.typed_by + event.hold
				at = event.shown_at
			"row":
				# The last row's dots are what waits for release().
				_hold_at = at + event.run * 0.8
				at += event.run + event.gap
			"err", "wait":
				at += event.gap
		_events.append(event)
	_script_end = at
	if _hold_at < 0.0:
		_hold_at = at


func _process(dt: float) -> void:
	var before := time
	# A frame that stalls (shaders compiling under the boot) doesn't jump it.
	_clock += dt
	time += _allowed_step(minf(dt, MAX_STEP))
	_play_sounds(before, time)
	_update_glitch()
	if not _opened and time >= get_length():
		_open()
	if _opened:
		var since := time - get_length()
		ShaderEffects.set_picture(since / OPEN_TIME)
		if since >= OPEN_TIME:
			_close()
			return
	elif time > get_length() - COLLAPSE_TIME:
		ShaderEffects.set_picture((get_length() - time) / COLLAPSE_TIME)
	queue_redraw()


# How far time may go this frame: held for release(), or by a command the
# player is typing.
func _allowed_step(dt: float) -> float:
	if not _released and time < _hold_at and time + dt >= _hold_at:
		_waiting += dt
		return 0.0
	if not _boot.player_types:
		return dt
	var event := _typing()
	if event.is_empty() or time >= event.typed_by:
		_typing_event = -1
		return dt
	if _typing_event != event.index:
		_typing_event = event.index
		_idle = 0.0
		_keys = 0
	_idle += dt
	if _keys > 0:
		var step := _keys / float(event.speed)
		_keys = 0
		_idle = 0.0
		_types_itself = false
		return minf(step, event.typed_by - time)
	_types_itself = _types_itself or _idle >= IDLE_BEFORE_TYPING
	return dt if _types_itself else 0.0


func _input(event: InputEvent) -> void:
	if not is_covering() or not _boot.get("player_types", false) or not can_process():
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo and not event.is_action("escape")) \
			or (event is InputEventMouseButton and event.pressed)
	if pressed and _typing_event >= 0:
		_keys += 1
		get_viewport().set_input_as_handled()


func _open() -> void:
	_opened = true
	AudioManager.play_sfx("startup")
	opening.emit()


func _close() -> void:
	_playing = false
	visible = false
	_glitch.visible = false
	set_process(false)
	closed.emit()


func _sign_off_time() -> float:
	if _boot.get("sign_off", "") == "":
		return 0.0
	return SIGN_OFF_DELAY + _boot.sign_off.length() / SIGN_OFF_SPEED + SIGN_OFF_HOLD


# The command on the bottom line, {} for none.
func _typing() -> Dictionary:
	for i in _events.size():
		var event := _events[i]
		if event.kind == "cmd" and time >= event.at and time < event.shown_at:
			event.index = i
			return event
	return {}


func _play_sounds(from: float, to: float) -> void:
	for event in _events:
		if event.at > to:
			break
		match event.kind:
			"cmd":
				if from < event.typed_by and floori((to - event.at) * event.speed) > floori((from - event.at) * event.speed):
					var wrong: bool = randf() < event.glitch
					if wrong:
						AudioManager.play_sfx("keystroke", false, randf_range(0.45, 0.7))
					else:
						AudioManager.play_sfx("keystroke_light")
				if event.shown_at > from and event.shown_at <= to:
					AudioManager.play_sfx("keystrike")
			"row":
				var done: float = event.at + event.run
				if done > from and done <= to:
					AudioManager.play_sfx("rapid_beep")
			"err":
				if event.at > from and event.at <= to:
					AudioManager.play_sfx("deny_softer")
			"state":
				if event.at > from and event.at <= to:
					if event.changes.get("volt", -1.0) == 0.0:
						AudioManager.play_sfx("low_tone")
					elif event.changes.get("lit", false):
						AudioManager.play_sfx("startup")


# ---- The glitch ----

# How torn the screen is now: all through a badly typed command, in bursts,
# and a moment after it.
func get_glitch() -> float:
	if _opened:
		return 0.0
	var worst := 0.0
	for event in _events:
		if event.kind != "cmd" or event.glitch <= 0.0 or time < event.at:
			continue
		var fade := 1.0 - clampf((time - event.shown_at) / 0.4, 0.0, 1.0)
		worst = maxf(worst, event.glitch * fade)
	return worst * (0.45 + 0.55 * _noise(floorf(_clock * 11.0)))


func _update_glitch() -> void:
	var amount := get_glitch()
	_glitch.visible = amount > 0.02
	if not _glitch.visible:
		return
	var lit: bool = get_state().lit
	var line := _command_line_y(lit)
	var shader := _glitch.material as ShaderMaterial
	shader.set_shader_parameter("amount", amount * TEAR)
	shader.set_shader_parameter("strip_top", (line - 30.0) / SCREEN.y)
	shader.set_shader_parameter("strip_bottom", (line + 12.0) / SCREEN.y)
	shader.set_shader_parameter("panel_left", PANEL_LEFT / SCREEN.x if lit else 2.0)


# What of a command is typed so far. Each character of a glitching one is a
# MUTATING until it finds its letter; all of them have a moment before the
# command runs.
func _typed_text(event: Dictionary) -> String:
	var typed := mini(floori((time - event.at) * event.speed + 0.001), event.text.length())
	if event.glitch <= 0.0:
		return event.text.left(typed)
	var result := ""
	for i in typed:
		var left := _search_left(event, i)
		var shows: bool = left <= 0.0 or (left < SEARCH_FLICKER and _noise(i + floorf(_clock * 30.0)) > 0.5)
		result += event.text[i] if shows else MUTATING
	return result


# How long (s) character `i` still has to look for its letter.
func _search_left(event: Dictionary, i: int) -> float:
	var search: float = SEARCH_LEAST + SEARCH_MOST * event.glitch * _noise(i * 3.7 + event.at)
	return minf(event.at + (i + 1) / float(event.speed) + search, event.shown_at - 0.1) - time


# ---- Drawing ----

func _draw() -> void:
	if not _playing:
		return
	if _opened:
		return
	draw_rect(Rect2(Vector2.ZERO, SCREEN), Color.BLACK)
	if time >= _script_end and _boot.sign_off != "":
		_draw_sign_off(time - _script_end)
		return
	var now := get_state()
	var lit := _is_frame_lit(now)
	if lit:
		_draw_frame()
		_draw_mech(now)
		_draw_pilot(now)
		_draw_bus(now)
		_draw_memory()
	# Without the frame there is only the bus's own light to read by.
	var light := 1.0
	if not now.lit:
		light = 0.62 if now.volt <= 0.0 else 0.5 + 0.35 * _noise(floorf(time * 18.0))
	_draw_log(lit, light)
	_draw_command_line(lit, light)


# The frame flickers on when it comes up during a boot.
func _is_frame_lit(now: Dictionary) -> bool:
	if not now.lit:
		return false
	for event in _events:
		if event.kind == "state" and event.changes.get("lit", false):
			var since: float = time - event.at
			return since > LIT_AFTER or _noise(floorf(since * 24.0)) > 0.45
	return true


func _draw_frame() -> void:
	draw_multiline(_grid, _grey(2), 2.0)
	draw_rect(Rect2(FRAME.position, Vector2(FRAME.size.x, TITLE_HEIGHT)), _grey(1))
	draw_rect(Rect2(FRAME.position + Vector2(0.5, 0.5), FRAME.size - Vector2.ONE), _grey(4), false, 1.0)
	_line(Vector2(FRAME.position.x, FRAME.position.y + TITLE_HEIGHT), FRAME.size.x, true, 4)
	_line(Vector2(PANEL_LEFT, FRAME.position.y + TITLE_HEIGHT), COMMAND_TOP - FRAME.position.y - TITLE_HEIGHT, false, 3)
	_line(Vector2(FRAME.position.x, COMMAND_TOP), FRAME.size.x, true, 3)
	_draw_brackets()
	draw_string(_caps_font, Vector2(TIME_X, 92), "MECHOS", HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT, _grey(6))
	_text("1.02", Vector2(262, 90), 4)
	_text(_boot.title, Vector2(360, 90), 6)
	_text("WU-ZHI  BUILD 3210.05  KEY 192SK0A-LN4C-H4R", Vector2(PANEL_END, 85), 4, SMALL, true)


func _draw_brackets() -> void:
	var arm := float(get_theme_constant("bracket", "MechTokens"))
	var thick := float(get_theme_constant("s2", "MechTokens"))
	for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
		var at: Vector2 = FRAME.position + FRAME.size * corner
		draw_rect(Rect2(at - Vector2(arm, thick) * corner, Vector2(arm, thick)), _grey(6))
		draw_rect(Rect2(at - Vector2(thick, arm) * corner, Vector2(thick, arm)), _grey(6))


func _draw_log(lit: bool, light: float) -> void:
	var shown := _events.filter(func(event): return event.kind in ["cmd", "work", "row", "err"] and time >= event.shown_at)
	var scrolled: bool = shown.size() > LOG_ROWS or not lit
	var first := maxi(shown.size() - LOG_ROWS, 0)
	var rows := shown.size() - first
	var dots := PackedVector2Array()
	for i in rows:
		var event: Dictionary = shown[first + i]
		var y := LOG_BOTTOM - (rows - 1 - i) * ROW if scrolled else LOG_BOTTOM - (LOG_ROWS - 1 - i) * ROW
		if lit:
			_text("%06.2f" % event.shown_at, Vector2(TIME_X, y - 3), 3, SMALL)
		match event.kind:
			"cmd":
				_text(_boot.prompt, Vector2(LOG_X, y), 6, TEXT, false, light)
				_draw_typed(event.text, event, Vector2(LOG_X + _width(_boot.prompt + " "), y), light)
			"err":
				if event.inverted:
					draw_rect(Rect2(LOG_X - 8, y - 24, _width("! " + event.text) + 16, 30), _grey(6))
				_text("! " + event.text, Vector2(LOG_X, y), 0 if event.inverted else 6, TEXT, false, light)
			"work":
				_text(count_up(event.text, (time - event.at) / event.run), Vector2(WORK_X, y), 4, TEXT, false, light * WORK_LIGHT)
			"row":
				_text(event.text, Vector2(LOG_X, y), 4, TEXT, false, light)
				dots.append_array(_dots(event, y))
				if time >= event.at + event.run:
					_text(event.value, Vector2(VALUE_X, y), 6 if event.hot else 5, TEXT, false, light)
	if not dots.is_empty():
		draw_multiline(dots, _grey(3), DOT)


# The dots from a row's label to its value: they run out over `run` s, and
# go round again while the boot waits for release().
func _dots(event: Dictionary, y: float) -> PackedVector2Array:
	var from := ceilf((LOG_X + _width(event.text) + 10.0) / DOT_STEP) * DOT_STEP
	var room := floori((VALUE_X - 14.0 - from) / DOT_STEP)
	var share: float = minf((time - event.at) / event.run, 1.0)
	if _waiting > 0.0 and share < 1.0 and not _released:
		share = fposmod(_waiting, 1.0)
	var result := PackedVector2Array()
	for i in floori(room * share):
		result.append_array([Vector2(from + i * DOT_STEP, y - 2), Vector2(from + i * DOT_STEP + DOT, y - 2)])
	return result


func _command_line_y(lit: bool) -> float:
	return 996.0 if lit else LOG_BOTTOM + ROW + 14.0


func _draw_command_line(lit: bool, light: float) -> void:
	var y := _command_line_y(lit)
	var event := _typing()
	var typed := _typed_text(event) if not event.is_empty() else ""
	_text(_boot.prompt, Vector2(LOG_X, y), 6 if lit else 5, TEXT, false, light)
	var x := LOG_X + _width(_boot.prompt + " ")
	x = _draw_typed(typed, event, Vector2(x, y), light)
	var busy: bool = not event.is_empty() and time < event.typed_by
	if busy or fposmod(time * 2.2, 2.0) < 1.0:
		draw_rect(Rect2(x + 3, y - 21, 13, 24), Color(_grey(6), light))


# A command, a rune for each MUTATING in it, as wide as the letter it is
# looking for, so the line holds still. Returns where it ends.
func _draw_typed(typed: String, event: Dictionary, at: Vector2, light: float) -> float:
	if not MUTATING in typed:
		_text(typed, at, 6, TEXT, false, light)
		return at.x + _width(typed)
	var strokes := PackedVector2Array()
	for i in typed.length():
		var letter: String = event.text[i]
		var x := at.x + _width_to(event.text, i)
		var width := at.x + _width_to(event.text, i + 1) - x
		if typed[i] == MUTATING:
			_add_rune(strokes, Vector2(x + 1.0, at.y), minf(width - RUNE_STEP, RUNE_SIZE.x), i)
		else:
			_text(letter, Vector2(x, at.y), 6, TEXT, false, light)
	if not strokes.is_empty():
		draw_multiline(strokes, Color(_grey(6), light), RUNE_WIDTH)
	return at.x + _width_to(event.text, typed.length())


# How far along `text` its character `i` stands. All of a text is MUTATING or
# none of it.
func _width_to(text: String, i: int) -> float:
	return i * (RUNE_SIZE.x + RUNE_GAP) if MUTATING in text else _width(text.left(i))


# The rune at place `i`, standing on `at`. Each of its strokes is there or not
# by a clock of its own, so it changes a piece at a time and never holds a
# shape. A narrow letter's rune has one column fewer.
func _add_rune(strokes: PackedVector2Array, at: Vector2, width: float, i: int) -> void:
	var columns := RUNE_POINTS.x if width >= RUNE_SIZE.x * 0.6 else RUNE_POINTS.x - 1
	var step := Vector2(maxf(width, 4.0) / (columns - 1), RUNE_SIZE.y / (RUNE_POINTS.y - 1))
	var corner := at - Vector2(0, RUNE_SIZE.y)
	var stroke := i * 64
	for level in RUNE_POINTS.y:
		for column in columns:
			var from := Vector2(column, level)
			for way: Vector2 in [Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(-1, 1)]:
				stroke += 1
				var to := from + way
				if to.x < 0 or to.x >= columns or to.y >= RUNE_POINTS.y:
					continue
				var rate := lerpf(RUNE_CHANGES.x, RUNE_CHANGES.y, _noise(stroke * 1.7))
				var share := RUNE_STROKES if way.x == 0 or way.y == 0 else RUNE_SLANTS
				if _noise(stroke * 7.3 + floorf(_clock * rate)) < share:
					strokes.append_array([(corner + from * step).round(), (corner + to * step).round()])


func _draw_mech(now: Dictionary) -> void:
	_text("FRAME  " + now.frame, Vector2(PANEL_X, 136), 4, SMALL)
	var fitted: Array = PARTS.filter(func(part): return now.parts.get(part, Part.NONE) != Part.NONE)
	var up := fitted.filter(func(part): return now.parts[part] == Part.UP).size()
	_text("%d / %d UP" % [up, fitted.size()], Vector2(PANEL_END, 136), 6 if up == fitted.size() else 4, SMALL, true)
	for piece in (LEGS if now.legs else HULL) + BODY:
		var part_state: Part = now.parts.get(piece[3], Part.NONE)
		if part_state != Part.NONE:
			_draw_piece(piece, part_state)


func _draw_piece(piece: Array, part_state: Part) -> void:
	var points := PackedVector2Array()
	for point in OUTLINES.get_outline(piece[0]):
		var side := Vector2(-point.x, point.y) if piece[2] else point
		points.append(FRAME_CENTRE + (piece[1] + side) * FRAME_ZOOM)
	draw_colored_polygon(points, _grey(2) if part_state == Part.UP else Color.BLACK)
	var outline := points.duplicate()
	outline.append(points[0])
	match part_state:
		Part.UP:
			draw_polyline(outline, _grey(5), 2.0)
		Part.DAMAGED:
			var box := Rect2(points[0], Vector2.ZERO)
			for point in points:
				box = box.expand(point)
			for x in range(int(box.position.x - box.size.y), int(box.end.x), 12):
				var stripe := PackedVector2Array([Vector2(x, box.position.y), Vector2(x + box.size.y, box.end.y)])
				for cut in Geometry2D.intersect_polyline_with_polygon(stripe, points):
					draw_polyline(cut, _grey(3), 1.0)
			draw_polyline(outline, _grey(4), 1.0)
		Part.DOWN:
			for i in points.size():
				draw_dashed_line(outline[i], outline[i + 1], _grey(3), 1.0, 6.0)


func _draw_pilot(now: Dictionary) -> void:
	_line(Vector2(PANEL_LEFT, 520), FRAME.end.x - PANEL_LEFT, true, 3)
	_text("PILOT VITALS", Vector2(PANEL_X, 550), 4, SMALL)
	_text("%d BPM" % now.bpm if now.bpm > 0 else "NO SIGNAL", Vector2(PANEL_END, 550), 5 if now.bpm == CLIBoots.HEARTBEAT else 6, SMALL, true)
	_trace(562, 64, 5 if now.bpm > 0 else 4, func(t): return _heartbeat(t, now.bpm) * 0.9)
	_text("NEURAL LINK", Vector2(PANEL_X, 656), 4, SMALL)
	if now.link:
		_text("ACTIVE", Vector2(PANEL_END, 656), 5, SMALL, true)
		var jump := 1.0 + get_glitch() * 1.5
		_trace(668, 72, 6, func(t): return clampf(_strange(t) * jump, -1.0, 1.0) if now.wild_link else 0.28 * sin(t * 9.0) + 0.2 * sin(t * 23.0))
	else:
		draw_dashed_line(Vector2(PANEL_X, 704), Vector2(PANEL_END, 704), _grey(3), 1.0, 6.0)


func _draw_bus(now: Dictionary) -> void:
	_line(Vector2(PANEL_LEFT, 756), FRAME.end.x - PANEL_LEFT, true, 3)
	var volt: float = now.volt + (0.3 * (_noise(floorf(time * 9.0)) - 0.5) if now.volt > 0.0 else 0.0)
	var width := PANEL_END - PANEL_X
	_text("BUS C", Vector2(PANEL_X, 786), 4, SMALL)
	_text("%.1f V" % volt, Vector2(PANEL_END, 786), 5, SMALL, true)
	draw_rect(Rect2(PANEL_X + 0.5, 798.5, width - 1, 11), _grey(3), false, 1.0)
	draw_rect(Rect2(PANEL_X + 2, 800, (width - 4) * clampf(volt / FULL_VOLTAGE, 0.0, 1.0), 8), _grey(5))
	draw_rect(Rect2(PANEL_X + width * RUN_VOLTAGE / FULL_VOLTAGE, 794, 2, 20), _grey(6))


func _draw_memory() -> void:
	for line in 6:
		var address := floori(time * 3.0) + line
		var y := 846.0 + line * 18.0
		_text("0x%x" % (0x400c4000 + address * 16), Vector2(PANEL_X, y), 4, SMALL)
		for i in 8:
			_text("%02X" % floori(_noise(address * 17.0 + i) * 256.0), Vector2(1440 + i * 49, y), 3, SMALL)


func _draw_sign_off(since: float) -> void:
	var line: String = _boot.sign_off
	var typed := line.left(clampi(floori((since - SIGN_OFF_DELAY) * SIGN_OFF_SPEED), 0, line.length()))
	_text(typed, Vector2(130, 560), 6, SIGN_OFF)
	if typed.length() < line.length() or fposmod(time * 2.2, 2.0) < 1.0:
		var x := 130.0 + _text_font.get_string_size(typed, HORIZONTAL_ALIGNMENT_LEFT, -1, SIGN_OFF).x
		draw_rect(Rect2(x + 6, 528, 20, 34), _grey(6))


func _trace(top: float, height: float, grey: int, wave: Callable) -> void:
	var points := PackedVector2Array()
	var width := PANEL_END - PANEL_X
	for x in range(0, int(width) + 1, 3):
		points.append(Vector2(PANEL_X + x, top + height * (0.5 - 0.5 * float(wave.call(time - (width - x) / TRACE_SPEED)))))
	draw_polyline(points, _grey(grey), 2.0)


static func _heartbeat(at: float, bpm: int) -> float:
	if bpm <= 0:
		return 0.0
	var beat := 60.0 / bpm
	var since := fposmod(at, beat)
	if since < 0.05:
		return since * -6.0
	if since < 0.1:
		return (since - 0.05) * 22.0 - 0.3
	if since < 0.16:
		return 0.8 - (since - 0.1) * 20.0
	return -0.4 + (since - 0.16) * 10.0 if since < 0.2 else 0.0


static func _strange(at: float) -> float:
	return 0.42 * sin(at * 3.1 + 1.7 * sin(at * 0.73)) + 0.3 * sin(at * 7.7 + 2.0 * sin(at * 2.2)) \
			+ 0.22 * sin(at * 19.3) * (1.0 if sin(at * 1.1) > 0.2 else 0.15)


static func _noise(at: float) -> float:
	var value := sin(at * 127.1) * 43758.5453
	return value - floorf(value)


func _grey(step: int) -> Color:
	return get_theme_color("g%d" % step, "MechTokens")


func _width(text: String) -> float:
	return _text_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x


func _text(text: String, at: Vector2, grey: int, font_size := TEXT, to_left := false, light := 1.0) -> void:
	if to_left:
		at.x -= _text_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(_text_font, at.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(_grey(grey), light))


func _line(from: Vector2, length: float, across: bool, grey: int) -> void:
	draw_rect(Rect2(from, Vector2(length, 1) if across else Vector2(1, length)), _grey(grey))


func _shader_rect(shader: Shader) -> ColorRect:
	var rect := ColorRect.new()
	rect.size = SCREEN
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = ShaderMaterial.new()
	rect.material.shader = shader
	rect.visible = false
	add_child(rect)
	return rect
