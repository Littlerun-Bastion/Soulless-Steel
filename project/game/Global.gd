extends Node

const ANTI_ALIASING_OFF := 0
const ANTI_ALIASING_LOW := 1
const ANTI_ALIASING_HIGH := 2
const ANTI_ALIASING_NAMES := ["OFF", "LOW", "HIGH"]

var previous_windowed_pos = false
# Automated tests set this so loading a test profile doesn't resize the window.
var keep_window := false

## Off draws textures as the project always has (Nearest). Low smooths them,
## through their mipmaps as the camera pulls back; High also puts 4x MSAA on
## edges and lines. Only the game's own viewport: the HUD draws in a viewport
## of its own and is left as it is.
func apply_anti_aliasing() -> void:
	var level: int = Profile.get_option("anti_aliasing")
	var root := get_tree().root
	var smooth := level != ANTI_ALIASING_OFF
	root.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if smooth \
			else Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	root.msaa_2d = Viewport.MSAA_4X if level == ANTI_ALIASING_HIGH else Viewport.MSAA_DISABLED


func toggle_fullscreen():
	var window = get_window()
	if window.mode == Window.MODE_WINDOWED:
		previous_windowed_pos = window.position
	Profile.set_option("fullscreen", window.mode == Window.MODE_WINDOWED, true)
	apply_window_mode()


# Puts the window in the mode saved in the profile options (fullscreen, or a
# window of the chosen size). Called when the profile loads and on F11.
func apply_window_mode():
	if keep_window:
		return
	var window = get_window()
	var cur_screen = window.get_current_screen()
	var fullscreen: bool = Profile.get_option("fullscreen")
	window.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
	window.borderless = fullscreen
	if not fullscreen:
		var size = Profile.WINDOW_SIZES[int(Profile.get_option("window_size"))]
		window.size = size
		if previous_windowed_pos:
			window.position = previous_windowed_pos
		else:
			window.move_to_center()
		window.set_current_screen(cur_screen)
		fit_window_to_screen.call_deferred()


func _ready() -> void:
	# Run from the editor, the window opens at the project's 1920x1080 before
	# (or without) a profile choosing a mode.
	fit_window_to_screen.call_deferred()


## The largest size of the same shape as `size` that fits in `room`, or
## `size` itself when it already fits.
static func fit_size(size: Vector2i, room: Vector2i) -> Vector2i:
	if size.x <= room.x and size.y <= room.y:
		return size
	var scale := minf(float(room.x) / size.x, float(room.y) / size.y)
	return Vector2i(floori(size.x * scale), floori(size.y * scale))


## A window, title bar and all, has to fit in the part of the screen the
## taskbar leaves free: a 1920x1080 window on a 1080p screen would have its
## bottom under the taskbar. One that doesn't fit shrinks, keeping its shape
## (the game scales with it), and is centred in that part.
func fit_window_to_screen() -> void:
	if keep_window:
		return
	var window := get_window()
	if window.mode != Window.MODE_WINDOWED:
		return
	var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return  # no screen (headless)
	var outer_pos := DisplayServer.window_get_position_with_decorations(window.get_window_id())
	var frame := window.get_size_with_decorations() - window.size
	var fitted := fit_size(window.size, usable.size - frame)
	if fitted == window.size and usable.encloses(Rect2i(outer_pos, fitted + frame)):
		return
	var client_offset := window.position - outer_pos
	window.size = fitted
	window.position = usable.position + (usable.size - fitted - frame) / 2 + client_offset
