extends Label

## One line of the MechOS command line: a command typed out after its prompt,
## or a "! ..." error as it is. Gone after `lifespan` s.

signal finished

const PROMPT := "> "
const CURSOR := "█"

@export var lifespan := 1.0

var lifetime = 0.0
var is_active = false
var sound_tick_rate = 0.1
var sound_tick = 0.0
var keystrike = false
var _line := ""

func _process(dt):
	if is_active:
		lifetime += dt
		var typed := mini(ceili(_line.length() * lifetime / lifespan * 1.5), _line.length())
		text = "" if _line == "" else _line.left(typed) + CURSOR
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
	if lifetime >= lifespan:
		reset()

func reset():
	is_active = false
	lifetime = 0.0
	self.visible = false
	self.text = ""
	_line = ""
	emit_signal("finished")

func display(command: String):
	reset()
	self.visible = true
	_line = command if command == "" or command.begins_with("!") else PROMPT + command
	is_active = true
	
