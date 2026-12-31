extends Node
## Keep the native game window usable without changing the logical canvas.

const PREFERRED_MINIMUM := Vector2i(1248, 768)


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_fit_window.call_deferred()

	# Window has no screen-changed signal. Also recheck when a desktop
	# work area changes without a resize, for example when moving a panel.
	var work_area_check := Timer.new()
	work_area_check.wait_time = 0.5
	work_area_check.process_mode = Node.PROCESS_MODE_ALWAYS
	work_area_check.timeout.connect(_fit_window)
	add_child(work_area_check)
	work_area_check.start()


func _fit_window() -> void:
	var window := get_window()
	if window.mode != Window.MODE_WINDOWED:
		return
	var screen := window.current_screen
	var work_area := DisplayServer.screen_get_usable_rect(screen)
	if not work_area.has_area():
		return

	var decorations := (window.get_size_with_decorations()
			- DisplayServer.window_get_size()).max(Vector2i.ZERO)
	var wayland := DisplayServer.get_name() == "Wayland"
	if wayland:
		# Wayland exposes neither the reserved desktop area nor server-side
		# decorations. Leave room for panels and title bars on small outputs.
		decorations = Vector2i(Vector2(48, 72) * DisplayServer.screen_get_scale(screen))
	var available := (work_area.size - decorations).max(Vector2i.ONE)
	var minimum := fit_minimum(available)
	var previous_size := window.size
	if window.min_size != minimum:
		window.min_size = minimum

	var fitted_size := previous_size.max(minimum)
	if minimum != PREFERRED_MINIMUM:
		fitted_size = fitted_size.min(available)
	if previous_size != fitted_size:
		window.size = fitted_size
		if not wayland:
			var frame_offset := window.position - window.get_position_with_decorations()
			window.position = work_area.position + (available - fitted_size) / 2 + frame_offset


static func fit_minimum(available: Vector2i) -> Vector2i:
	# Keep both axes in proportion so a narrow or short display doesn't
	# force a large letterboxed window with the same tiny game content.
	var scale := minf(1.0, minf(float(available.x) / PREFERRED_MINIMUM.x,
			float(available.y) / PREFERRED_MINIMUM.y))
	return Vector2i((Vector2(PREFERRED_MINIMUM) * scale).round()).max(Vector2i.ONE)
