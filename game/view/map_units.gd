class_name MapUnits
extends Control
## Unit counters, drawn in screen space like the labels: a box in the owner's colour with the NATO
## infantry cross and a paper ring, standing on the province's city (or label point). Units standing in the same province
## share one counter with a number. A marching unit slides along its leg, interpolated between ticks.
## Labels give way to counters.

const COUNTER_SIZE := Vector2(34, 24)
const INK := Color(0.09, 0.07, 0.05)
const PAPER := Color(0.95, 0.92, 0.84)
const SHADOW := Color(0, 0, 0, 0.35)
const BADGE_FONT_SIZE := 15

var state: GameState
var clock: GameClock
var camera: MapCamera
var labels: MapLabels
var ui_scale: float = maxf(1.0, DisplayServer.screen_get_dpi() / 160.0)
var _provinces: ProvinceIndex
var _colours: Dictionary[String, Color] = {}
var _points: Dictionary[int, Vector2] = {}
var _last_view := Vector3.INF
var _dirty := true


func setup(provinces: ProvinceIndex, colours: Dictionary[String, Color]) -> void:
	_provinces = provinces
	_colours = colours
	for id: int in provinces.ids():
		_points[id] = map_point(provinces.get_province(id))
	state.events.connect(func(_list: Array[Dictionary]) -> void: _dirty = true)


## Where a province's units stand on the map, in map pixels: its city, else its label point (as position_km).
static func map_point(province: Dictionary) -> Vector2:
	var city: Variant = province["city"]
	var at: Array = city["position"] if city is Dictionary else province["centroid"]
	return Vector2(at[0], at[1]) + Vector2(0.5, 0.5)


func _process(_delta: float) -> void:
	var view := Vector3(camera.position.x, camera.position.y, camera.zoom.x)
	var marching: bool = clock.speed > 0 and state.units.values().any(func(u: Dictionary) -> bool: return not u["route"].is_empty())
	if view != _last_view or marching or _dirty:
		_last_view = view
		_dirty = false
		queue_redraw()


## The counters at this view: map point, screen rect, owner, unit IDs. tick_fraction is how far the clock is
## into the next tick, so marching counters move smoothly between ticks.
func layout(center: Vector2, cam_zoom: float, view_size: Vector2, tick_fraction: float) -> Array[Dictionary]:
	var size: Vector2 = COUNTER_SIZE * ui_scale
	var screen := Rect2(Vector2.ZERO, view_size).grow(size.x)
	var stacks: Dictionary = {}
	var counters: Array[Dictionary] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit: Dictionary = state.units[id]
		var at: Vector2 = _points[unit["province"]]
		if not unit["route"].is_empty():
			var next: int = unit["route"][0]
			var leg: float = (_provinces.get_province(unit["province"])["position_km"] as Vector2).distance_to(_provinces.get_province(next)["position_km"])
			var km: float = unit["progress_km"] + GameState.INFANTRY_KM_PER_HOUR * tick_fraction
			at = at.lerp(_points[next], clampf(km / leg, 0.0, 1.0)) if leg > 0.0 else at
		var key: Variant = unit["province"] if unit["route"].is_empty() else -id
		var anchor: Vector2 = (at - center) * cam_zoom + view_size / 2.0
		if not screen.has_point(anchor):
			continue
		if stacks.has(key) and stacks[key]["owner"] == unit["owner"]:
			stacks[key]["units"].append(id)
			continue
		var counter := {"units": [id], "owner": unit["owner"], "map": at, "rect": Rect2(anchor - size / 2.0, size)}
		stacks[key] = counter
		counters.append(counter)
	return counters


func _draw() -> void:
	if state == null:
		return
	var counters: Array[Dictionary] = layout(camera.position, camera.zoom.x, size, clock.tick_fraction())
	var rects: Array[Rect2] = []
	for counter: Dictionary in counters:
		rects.append(counter["rect"])
		_draw_counter(counter)
	labels.blocked = rects


func _draw_counter(counter: Dictionary) -> void:
	var rect: Rect2 = counter["rect"]
	var line: float = 2.0 * ui_scale
	draw_rect(Rect2(rect.position + Vector2(line, line) * 1.5, rect.size).grow(line * 2.0), SHADOW)
	draw_rect(rect.grow(line * 2.0), INK)
	draw_rect(rect.grow(line), PAPER)  # keeps a counter visible on its own country's colour
	draw_rect(rect, _colours.get(counter["owner"], Color.GRAY))
	draw_rect(rect, INK, false, line * 0.6)
	draw_line(rect.position, rect.end, INK, line * 0.75, true)
	draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y), INK, line * 0.75, true)
	var count: int = counter["units"].size()
	if count > 1:
		var font: Font = get_theme_default_font()
		var font_size: int = roundi(BADGE_FONT_SIZE * ui_scale)
		var text := str(count)
		var badge := Vector2(rect.end.x, rect.position.y)
		var radius: float = font_size * 0.7
		draw_circle(badge, radius + line * 0.5, INK)
		draw_circle(badge, radius, PAPER)
		var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, badge + Vector2(-width / 2.0, (font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, INK)
