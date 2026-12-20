class_name MapCamera
extends Camera2D
## One-finger drag and two-finger pinch on touch; drag and wheel with a mouse.
## The map spans (0, 0) to map_size in world space.

const MAX_ZOOM := 4.0
const WHEEL_STEP := 1.15
const PAN_BUTTONS := MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_MIDDLE

var map_size: Vector2 = Vector2.ZERO
var _touches: Dictionary[int, Vector2] = {}


func _ready() -> void:
	get_viewport().size_changed.connect(_on_viewport_resized)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touches.clear()  # release events can get lost while the app is in the background


func _on_viewport_resized() -> void:
	_apply(position, maxf(zoom.x, min_zoom(_view_size(), map_size)))


func reset_view() -> void:
	_apply(map_size / 2.0, min_zoom(_view_size(), map_size))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_touches[touch.index] = touch.position
		else:
			_touches.erase(touch.index)
	elif event is InputEventScreenDrag:
		_on_screen_drag(event as InputEventScreenDrag)
	elif event.device == InputEvent.DEVICE_ID_EMULATION:
		return  # mouse events emulated from touch; the touch events already moved the map
	elif event is InputEventMouseButton and event.pressed:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(button.position, zoom.x * WHEEL_STEP)
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(button.position, zoom.x / WHEEL_STEP)
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & PAN_BUTTONS:
		_pan((event as InputEventMouseMotion).relative)


func _on_screen_drag(drag: InputEventScreenDrag) -> void:
	# drag.relative is unreliable on the web export (measured per changedTouches slot, not per finger).
	# An untracked finger starts here: its first drag moves nothing.
	var previous: Vector2 = _touches.get(drag.index, drag.position)
	var moved: Vector2 = drag.position - previous
	_touches[drag.index] = drag.position
	if _touches.size() == 1:
		_pan(moved)
	elif _touches.size() == 2:
		var other: Vector2 = _other_touch(drag.index)
		var before: float = previous.distance_to(other)
		if before > 0.0:
			_zoom_at((previous + other) / 2.0, zoom.x * drag.position.distance_to(other) / before)
		_pan(moved / 2.0)


func _other_touch(index: int) -> Vector2:
	for key: int in _touches:
		if key != index:
			return _touches[key]
	return Vector2.ZERO


func _pan(screen_delta: Vector2) -> void:
	_apply(position - screen_delta / zoom.x, zoom.x)


func _zoom_at(screen_point: Vector2, target_zoom: float) -> void:
	var new_zoom: float = clampf(target_zoom, min_zoom(_view_size(), map_size), MAX_ZOOM)
	_apply(zoom_about(position, zoom.x, new_zoom, screen_point, _view_size()), new_zoom)


func _apply(center: Vector2, new_zoom: float) -> void:
	zoom = Vector2(new_zoom, new_zoom)
	position = clamp_center(center, new_zoom, _view_size(), map_size)


func _view_size() -> Vector2:
	return get_viewport_rect().size


static func min_zoom(view_size: Vector2, map: Vector2) -> float:
	return minf(view_size.x / map.x, view_size.y / map.y)


static func screen_to_world(screen_point: Vector2, center: Vector2, cam_zoom: float, view_size: Vector2) -> Vector2:
	return center + (screen_point - view_size / 2.0) / cam_zoom


## The camera centre that keeps the world point under screen_point in place after zooming.
static func zoom_about(center: Vector2, old_zoom: float, new_zoom: float, screen_point: Vector2, view_size: Vector2) -> Vector2:
	var offset: Vector2 = screen_point - view_size / 2.0
	return center + offset / old_zoom - offset / new_zoom


## Keeps the view inside the map; an axis where the map is smaller than the view is centred.
static func clamp_center(center: Vector2, cam_zoom: float, view_size: Vector2, map: Vector2) -> Vector2:
	var half: Vector2 = view_size / (2.0 * cam_zoom)
	var x: float = map.x / 2.0 if half.x * 2.0 >= map.x else clampf(center.x, half.x, map.x - half.x)
	var y: float = map.y / 2.0 if half.y * 2.0 >= map.y else clampf(center.y, half.y, map.y - half.y)
	return Vector2(x, y)
