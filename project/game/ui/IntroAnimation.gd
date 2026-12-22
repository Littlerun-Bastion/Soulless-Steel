extends Node2D

## The boot over a combat scene as it starts (MechCLI plays it). It can't be
## skipped. The scene calls release() once it is ready to be played; until
## then the boot waits on its last check.

## The boot is over: the picture opens, and the scene may start.
signal animation_ending

@onready var cli: MechCLI = $CLI


func _ready() -> void:
	cli.opening.connect(animation_ending.emit)


## `boot` comes from CLIBoots.
func play_boot(boot: Dictionary) -> void:
	cli.play(boot)


func release() -> void:
	cli.release()


func is_booting() -> bool:
	return cli.is_covering()


func set_paused(value: bool) -> void:
	cli.process_mode = Node.PROCESS_MODE_DISABLED if value else Node.PROCESS_MODE_INHERIT


## No boot at all: for the scenes that open without one, and for the
## skip_intro debug setting.
func stop_animation() -> void:
	if cli.is_playing():
		cli.stop()
	else:
		animation_ending.emit()
