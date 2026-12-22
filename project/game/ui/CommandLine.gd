extends Label

## One line of the MechOS command line: a command typed out after its prompt,
## or a "! ..." error as it is. Gone after `lifespan` s. With `shows_work` the
## command then moves up and what it is doing prints under it (CLIBoots.WORK),
## which takes `work_time` s more.

signal finished

const PROMPT := "> "
const CURSOR := "█"
const ROW := MechCLI.ROW
const PROMPT_GAP := 8.0

@export var lifespan := 1.0
@export var shows_work := false
@export var work_time := 0.3

var lifetime = 0.0
var is_active = false
var sound_tick_rate = 0.1
var sound_tick = 0.0
var keystrike = false
var _line := ""
var _work: Array = []

func _process(dt):
	if is_active:
		lifetime += dt
		var typed := mini(ceili(_line.length() * lifetime / lifespan * 1.5), _line.length())
		text = "" if _line == "" else _line.left(typed) + CURSOR
		if not _work.is_empty() and lifetime > lifespan:
			text = PROMPT + CURSOR
			queue_redraw()
		if sound_tick >= sound_tick_rate and lifetime <= lifespan / 1.5:
			if _line != "":
				AudioManager.play_sfx("rapid_beep")
			sound_tick = 0.0
			keystrike = false
		elif lifetime > lifespan / 1.5 and keystrike == false:
			if _line != "":
				AudioManager.play_sfx("keystrike")
			keystrike = true
		else:
			sound_tick += dt
	if lifetime >= lifespan + (work_time if not _work.is_empty() else 0.0):
		reset()


# The command and its work so far, stacked up from the line being typed.
func _draw() -> void:
	if _work.is_empty() or lifetime <= lifespan:
		return
	var done := mini(ceili(_work.size() * (lifetime - lifespan) / work_time * 1.2), _work.size())
	var font := get_theme_font("font")
	var font_size := get_theme_font_size("font_size")
	var base := font.get_ascent(font_size) - ROW * (done + 1) - PROMPT_GAP
	draw_string(font, Vector2(0, base), _line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, get_theme_color("g6", "MechTokens"))
	for i in done:
		draw_string(font, Vector2(MechCLI.WORK_X - MechCLI.LOG_X, base + ROW * (i + 1)), _work[i], HORIZONTAL_ALIGNMENT_LEFT, -1,
				font_size, Color(get_theme_color("g4", "MechTokens"), MechCLI.WORK_LIGHT))

func reset():
	is_active = false
	lifetime = 0.0
	self.visible = false
	self.text = ""
	_line = ""
	_work = []
	queue_redraw()
	emit_signal("finished")

func display(command: String):
	reset()
	self.visible = true
	_line = command if command == "" or command.begins_with("!") else PROMPT + command
	_work = CLIBoots.get_work(command) if shows_work else []
	is_active = true
	
