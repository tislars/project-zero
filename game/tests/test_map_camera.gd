extends GutTest

const VIEW := Vector2(1280, 800)
const MAP := Vector2(4000, 2000)


func test_min_zoom_fits_whole_map() -> void:
	assert_almost_eq(MapCamera.min_zoom(VIEW, MAP), 0.32, 0.0001)


func test_zoom_about_point_keeps_that_point_still() -> void:
	var center := Vector2(2000, 1000)
	var point := Vector2(1000, 200)
	var world_before: Vector2 = MapCamera.screen_to_world(point, center, 0.5, VIEW)
	var new_center: Vector2 = MapCamera.zoom_about(center, 0.5, 2.0, point, VIEW)
	var world_after: Vector2 = MapCamera.screen_to_world(point, new_center, 2.0, VIEW)
	assert_almost_eq(world_after.x, world_before.x, 0.001)
	assert_almost_eq(world_after.y, world_before.y, 0.001)


func test_zoom_about_view_centre_keeps_centre() -> void:
	var center := Vector2(1500, 700)
	assert_eq(MapCamera.zoom_about(center, 1.0, 3.0, VIEW / 2.0, VIEW), center)


func test_clamp_keeps_view_inside_map() -> void:
	# At zoom 1 the view is 1280x800, so the centre must stay 640/400 from the edges.
	assert_eq(MapCamera.clamp_center(Vector2(-500, -500), 1.0, VIEW, MAP), Vector2(640, 400))
	assert_eq(MapCamera.clamp_center(Vector2(9000, 9000), 1.0, VIEW, MAP), Vector2(3360, 1600))
	assert_eq(MapCamera.clamp_center(Vector2(2000, 1000), 1.0, VIEW, MAP), Vector2(2000, 1000))


func test_clamp_centres_an_axis_smaller_than_the_view() -> void:
	# At zoom 0.35 the view is about 3657x2286: taller than the map, so y is centred; x can move.
	var clamped: Vector2 = MapCamera.clamp_center(Vector2(0, 0), 0.35, VIEW, MAP)
	assert_almost_eq(clamped.x, 640.0 / 0.35, 0.001)
	assert_almost_eq(clamped.y, 1000.0, 0.001)


func _camera() -> MapCamera:
	var view: MapView = add_child_autofree(load("res://view/map_view.tscn").instantiate())
	var camera: MapCamera = view.get_node("Camera")
	camera._apply(Vector2(2000, 1800), 1.0)
	return camera


func _touch(index: int, at: Vector2, pressed: bool = true) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	return event


func _drag(index: int, from: Vector2, to: Vector2) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = to
	event.relative = to - from
	return event


func test_one_finger_drag_pans_the_other_way() -> void:
	var camera: MapCamera = _camera()
	camera._unhandled_input(_touch(0, Vector2(600, 400)))
	camera._unhandled_input(_drag(0, Vector2(600, 400), Vector2(500, 350)))
	assert_eq(camera.position, Vector2(2100, 1850))


func test_pinch_apart_zooms_in() -> void:
	var camera: MapCamera = _camera()
	camera._unhandled_input(_touch(0, Vector2(500, 400)))
	camera._unhandled_input(_touch(1, Vector2(700, 400)))
	camera._unhandled_input(_drag(1, Vector2(700, 400), Vector2(900, 400)))
	assert_almost_eq(camera.zoom.x, 2.0, 0.0001)


func test_released_finger_no_longer_pinches() -> void:
	var camera: MapCamera = _camera()
	camera._unhandled_input(_touch(0, Vector2(500, 400)))
	camera._unhandled_input(_touch(1, Vector2(700, 400)))
	camera._unhandled_input(_touch(1, Vector2(700, 400), false))
	camera._unhandled_input(_drag(0, Vector2(500, 400), Vector2(400, 400)))
	assert_eq(camera.zoom.x, 1.0)
	assert_eq(camera.position, Vector2(2100, 1800))


func test_mouse_events_emulated_from_touch_are_ignored() -> void:
	var camera: MapCamera = _camera()
	var motion := InputEventMouseMotion.new()
	motion.device = InputEvent.DEVICE_ID_EMULATION
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.relative = Vector2(100, 0)
	camera._unhandled_input(motion)
	assert_eq(camera.position, Vector2(2000, 1800))


func test_wheel_zoom_is_clamped_to_max() -> void:
	var camera: MapCamera = _camera()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(640, 400)
	for i in 30:
		camera._unhandled_input(wheel)
	assert_eq(camera.zoom.x, MapCamera.MAX_ZOOM)


func test_pinch_keeps_the_map_under_the_fingers() -> void:
	var camera: MapCamera = _camera()
	var view: Vector2 = camera.get_viewport_rect().size
	var start_mid := Vector2(600, 400)
	var world_under: Vector2 = MapCamera.screen_to_world(start_mid, camera.position, camera.zoom.x, view)
	camera._unhandled_input(_touch(0, Vector2(500, 400)))
	camera._unhandled_input(_touch(1, Vector2(700, 400)))
	camera._unhandled_input(_drag(1, Vector2(700, 400), Vector2(900, 400)))
	var end_mid := Vector2(700, 400)
	var world_now: Vector2 = MapCamera.screen_to_world(end_mid, camera.position, camera.zoom.x, view)
	assert_almost_eq(world_now.x, world_under.x, 0.001)
	assert_almost_eq(world_now.y, world_under.y, 0.001)


func test_growing_window_raises_zoom_to_the_new_minimum() -> void:
	var camera: MapCamera = _camera()
	var fit: float = MapCamera.min_zoom(camera.get_viewport_rect().size, camera.map_size)
	camera.zoom = Vector2(fit / 2.0, fit / 2.0)
	camera._on_viewport_resized()
	assert_almost_eq(camera.zoom.x, fit, 0.000001)


func test_losing_focus_forgets_fingers() -> void:
	var camera: MapCamera = _camera()
	camera._unhandled_input(_touch(0, Vector2(500, 400)))
	camera._unhandled_input(_touch(1, Vector2(700, 400)))
	camera._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	camera._unhandled_input(_drag(0, Vector2(500, 400), Vector2(400, 400)))
	assert_eq(camera.position, Vector2(2000, 1800), "first drag of an untracked finger only starts tracking")
	camera._unhandled_input(_drag(0, Vector2(400, 400), Vector2(300, 400)))
	assert_eq(camera.zoom.x, 1.0)
	assert_eq(camera.position, Vector2(2100, 1800))


func test_pinch_uses_tracked_positions_not_the_events_relative() -> void:
	var camera: MapCamera = _camera()
	var view: Vector2 = camera.get_viewport_rect().size
	var world_under: Vector2 = MapCamera.screen_to_world(Vector2(600, 400), camera.position, camera.zoom.x, view)
	camera._unhandled_input(_touch(0, Vector2(500, 400)))
	camera._unhandled_input(_touch(1, Vector2(700, 400)))
	# The web export can measure relative from the other finger: here 900 - 500 instead of 900 - 700.
	camera._unhandled_input(_drag(1, Vector2(500, 400), Vector2(900, 400)))
	var world_now: Vector2 = MapCamera.screen_to_world(Vector2(700, 400), camera.position, camera.zoom.x, view)
	assert_almost_eq(world_now.x, world_under.x, 0.001)
	assert_almost_eq(world_now.y, world_under.y, 0.001)


func test_one_finger_pan_uses_tracked_position() -> void:
	var camera: MapCamera = _camera()
	camera._unhandled_input(_touch(0, Vector2(600, 400)))
	camera._unhandled_input(_drag(0, Vector2(0, 0), Vector2(500, 350)))
	assert_eq(camera.position, Vector2(2100, 1850))


func _mouse_button(at: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.pressed = pressed
	return event


func _mouse_motion(at: Vector2, relative: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.relative = relative
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	return event


func test_touch_down_and_up_in_place_is_a_tap() -> void:
	var camera: MapCamera = _camera()
	watch_signals(camera)
	camera._unhandled_input(_touch(0, Vector2(600, 400)))
	camera._unhandled_input(_drag(0, Vector2(600, 400), Vector2(605, 403)))
	camera._unhandled_input(_touch(0, Vector2(605, 403), false))
	assert_signal_emitted_with_parameters(camera, "tapped", [Vector2(605, 403)])


func test_touch_drag_is_not_a_tap() -> void:
	var camera: MapCamera = _camera()
	watch_signals(camera)
	camera._unhandled_input(_touch(0, Vector2(600, 400)))
	camera._unhandled_input(_drag(0, Vector2(600, 400), Vector2(640, 400)))
	camera._unhandled_input(_drag(0, Vector2(640, 400), Vector2(600, 400)))
	camera._unhandled_input(_touch(0, Vector2(600, 400), false))
	assert_signal_not_emitted(camera, "tapped")


func test_pinch_is_not_a_tap() -> void:
	var camera: MapCamera = _camera()
	watch_signals(camera)
	camera._unhandled_input(_touch(0, Vector2(600, 400)))
	camera._unhandled_input(_touch(1, Vector2(700, 400)))
	camera._unhandled_input(_touch(1, Vector2(700, 400), false))
	camera._unhandled_input(_touch(0, Vector2(600, 400), false))
	assert_signal_not_emitted(camera, "tapped")


func test_mouse_click_is_a_tap_and_mouse_drag_is_not() -> void:
	var camera: MapCamera = _camera()
	watch_signals(camera)
	camera._unhandled_input(_mouse_button(Vector2(300, 300), true))
	camera._unhandled_input(_mouse_button(Vector2(300, 300), false))
	assert_signal_emit_count(camera, "tapped", 1)
	camera._unhandled_input(_mouse_button(Vector2(300, 300), true))
	camera._unhandled_input(_mouse_motion(Vector2(350, 300), Vector2(50, 0)))
	camera._unhandled_input(_mouse_button(Vector2(350, 300), false))
	assert_signal_emit_count(camera, "tapped", 1)


func test_a_tap_counts_after_a_popup_swallowed_the_last_release() -> void:
	var camera: MapCamera = _camera()
	watch_signals(camera)
	camera._unhandled_input(_touch(0, Vector2(600, 400)))  # closes a popup, which takes the release
	camera._unhandled_input(_touch(0, Vector2(300, 300)))
	camera._unhandled_input(_touch(0, Vector2(300, 300), false))
	assert_signal_emitted_with_parameters(camera, "tapped", [Vector2(300, 300)])
