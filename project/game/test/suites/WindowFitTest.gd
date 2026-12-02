extends TestSuite

# WindowFitTest: a window that is bigger than the part of the screen the
# taskbar leaves free (1920x1080 on a 1080p screen) shrinks to fit, keeping
# its shape. The sizing is checked on its own; the window itself only where
# there is a screen (not headless).


func run_tests() -> void:
	await case("a window too big for the free screen shrinks to fit, keeping its shape", _test_fit_size)
	await case("fitting the window is safe without a screen and while tests hold it", _test_fit_window)


func _test_fit_size() -> void:
	check_eq(Global.fit_size(Vector2i(1280, 720), Vector2i(1920, 1009)), Vector2i(1280, 720),
			"one that fits is left as it is")
	check_eq(Global.fit_size(Vector2i(1920, 1080), Vector2i(1920, 1080)), Vector2i(1920, 1080),
			"one exactly the size of the room fits")
	var fitted: Vector2i = Global.fit_size(Vector2i(1920, 1080), Vector2i(1918, 978))
	check(fitted.x <= 1918 and fitted.y <= 978, "1920x1080 above a taskbar fits in the room (%s)" % fitted)
	check_eq(fitted.y, 978, "as tall as the room lets it be")
	check(absf(float(fitted.x) / fitted.y - 16.0 / 9.0) < 0.01, "and still 16:9 (%s)" % fitted)
	var wide: Vector2i = Global.fit_size(Vector2i(3840, 2160), Vector2i(1200, 1900))
	check_eq(wide.x, 1200, "a tall, narrow room limits the width instead (%s)" % wide)


func _test_fit_window() -> void:
	var window := get_window()
	var size := window.size
	var mode := window.mode
	Global.fit_window_to_screen()
	check_eq(window.size, size, "the test run's window is left alone")
	check_eq(window.mode, mode, "and so is its mode")
