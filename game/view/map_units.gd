class_name MapUnits
extends Control
## Unit counters, drawn in screen space like the labels: a box in the owner's colour with the NATO
## infantry cross and a paper ring, standing on the province's city (or label point). Units standing in the same province
## share one counter with a number. A marching unit slides along its leg, interpolated between ticks.
## Labels give way to standing counters. A strength bar sits under each counter; units attacking a
## province stand at the front line part way along their leg, and crossed swords mark the province.
## A destroyed unit's counter fades out.

const COUNTER_SIZE := Vector2(34, 24)
const INK := Color(0.09, 0.07, 0.05)
const PAPER := Color(0.95, 0.92, 0.84)
const SHADOW := Color(0, 0, 0, 0.35)
const HIGHLIGHT := Color(1.0, 0.85, 0.2)
const DASH := 10.0
const BADGE_FONT_SIZE := 15
## How far from the attacked province's point an attacking counter stands, in counter diagonals.
const FRONT_GAP := 1.3
const FADE_SECONDS := 0.8
const BAR_LOW := Color(0.8, 0.15, 0.1)
const BAR_HIGH := Color(0.25, 0.7, 0.2)

var state: GameState
var clock: GameClock
var camera: MapCamera
var labels: MapLabels
## The units given orders; their counters light up and show their routes. Assign a new array to change it.
var selected_units: Array[int] = []:
	set(value):
		selected_units = value
		queue_redraw()
var ui_scale: float = maxf(1.0, DisplayServer.screen_get_dpi() / 160.0)
var _provinces: ProvinceIndex
var _colours: Dictionary[String, Color] = {}
var _points: Dictionary[int, Vector2] = {}
var _last_view := Vector3.INF
var _dirty := true
## Where each drawn unit last stood and who owned it, so a destroyed unit can fade out where it was.
var _last_seen: Dictionary[int, Dictionary] = {}
## Destroyed units still fading: unit ID -> {map, owner, left (seconds)}.
var _fading: Dictionary[int, Dictionary] = {}


func setup(provinces: ProvinceIndex, colours: Dictionary[String, Color]) -> void:
	_provinces = provinces
	_colours = colours
	for id: int in provinces.ids():
		_points[id] = map_point(provinces.get_province(id))
	state.events.connect(_on_events)


func _on_events(list: Array[Dictionary]) -> void:
	_dirty = true
	for event: Dictionary in list:
		if event["type"] == "unit_destroyed" and _last_seen.has(event["unit"]):
			_fading[event["unit"]] = _last_seen[event["unit"]].merged({"left": FADE_SECONDS})


## Where a province's units stand on the map, in map pixels: its city, else its label point (as position_km).
static func map_point(province: Dictionary) -> Vector2:
	var city: Variant = province["city"]
	var at: Array = city["position"] if city is Dictionary else province["centroid"]
	return Vector2(at[0], at[1]) + Vector2(0.5, 0.5)


func _process(delta: float) -> void:
	for id: int in _fading.keys():
		_fading[id]["left"] -= delta
		if _fading[id]["left"] <= 0.0:
			_fading.erase(id)
	var view := Vector3(camera.position.x, camera.position.y, camera.zoom.x)
	var marching: bool = clock.speed > 0 and state.units.values().any(func(u: Dictionary) -> bool: return not u["route"].is_empty() or u["progress_km"] < 0.0)
	if view != _last_view or marching or _dirty or not _fading.is_empty():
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
	var gap: float = size.length() * FRONT_GAP / cam_zoom
	var fronts: Dictionary = {}
	for id: int in ids:
		var unit: Dictionary = state.units[id]
		var at: Vector2 = unit_point(id, tick_fraction)
		var front: String = ""
		if unit["progress_km"] > 0.0:
			# Attackers stop at the front, just short of the defenders' counter, whatever the zoom.
			var target: Vector2 = _points[unit["route"][0]]
			var origin: Vector2 = _points[unit["province"]]
			var stop: float = minf(gap, origin.distance_to(target))
			if at.distance_to(target) < stop and state.enemies_in(unit["owner"], unit["route"][0]):
				at = target + (origin - target).normalized() * stop
				front = "%d>%d>%s" % [unit["province"], unit["route"][0], unit["owner"]]
		var anchor: Vector2 = (at - center) * cam_zoom + view_size / 2.0
		if not screen.has_point(anchor):
			continue
		if not front.is_empty():
			# Divisions attacking from the same province along the same leg share one counter.
			if fronts.has(front):
				fronts[front]["units"].append(id)
				continue
			fronts[front] = {"units": [id], "owner": unit["owner"], "map": at, "rect": Rect2(anchor - size / 2.0, size), "marching": true}
			counters.append(fronts[front])
			continue
		if unit["progress_km"] != 0.0:
			# Divisions marching side by side share one counter too.
			var march: String = "%d>%d>%s>%s" % [unit["province"], unit["back_from"] if unit["route"].is_empty() else unit["route"][0], unit["owner"], unit["progress_km"]]
			if fronts.has(march):
				fronts[march]["units"].append(id)
				continue
			fronts[march] = {"units": [id], "owner": unit["owner"], "map": at, "rect": Rect2(anchor - size / 2.0, size), "marching": true}
			counters.append(fronts[march])
			continue
		# One stack per owner in a province; each further owner stands beside the first.
		var here: Dictionary = stacks.get(unit["province"], {})
		if here.has(unit["owner"]):
			here[unit["owner"]]["units"].append(id)
			continue
		var shift: float = here.size() * (size.x + 8.0 * ui_scale)
		var counter := {"units": [id], "owner": unit["owner"], "map": at, "rect": Rect2(anchor + Vector2(shift - size.x / 2.0, -size.y / 2.0), size), "marching": false}
		here[unit["owner"]] = counter
		stacks[unit["province"]] = here
		counters.append(counter)
	return counters


## Where a unit is on the map now, in map pixels: its province's point, or part way along its leg.
func unit_point(unit: int, tick_fraction: float) -> Vector2:
	var data: Dictionary = state.units[unit]
	if data["route"].is_empty() and data["progress_km"] >= 0.0:
		return _points[data["province"]]
	var leg: Dictionary = state.unit_leg(unit, tick_fraction)
	return _points[leg["from"]].lerp(_points[leg["to"]], leg["fraction"])

## The route still ahead of a unit, in map pixels, starting where its counter is.
func route_points(unit: int, tick_fraction: float) -> PackedVector2Array:
	var points := PackedVector2Array([unit_point(unit, tick_fraction)])
	for province: int in state.units[unit]["route"]:
		points.append(_points[province])
	return points


## The topmost counter under a screen point, as in layout(); empty if none.
func counter_at(screen_point: Vector2) -> Dictionary:
	var counters: Array[Dictionary] = layout(camera.position, camera.zoom.x, size, clock.tick_fraction())
	for i: int in range(counters.size() - 1, -1, -1):
		if (counters[i]["rect"] as Rect2).grow(6.0 * ui_scale).has_point(screen_point):
			return counters[i]
	return {}


func _draw() -> void:
	if state == null:
		return
	var fraction: float = clock.tick_fraction()
	var drawn: Dictionary = {}
	for id: int in selected_units:
		if state.units.has(id):
			# A group on the same march needs its route drawn only once.
			var march: Array = [state.units[id]["province"], state.units[id]["route"], state.units[id]["progress_km"]]
			if not drawn.has(march):
				drawn[march] = true
				_draw_route(id, fraction)
	var counters: Array[Dictionary] = layout(camera.position, camera.zoom.x, size, fraction)
	for id: int in _fading:
		var anchor: Vector2 = (_fading[id]["map"] - camera.position) * camera.zoom.x + size / 2.0
		var rect := Rect2(anchor - COUNTER_SIZE * ui_scale / 2.0, COUNTER_SIZE * ui_scale)
		_draw_counter({"units": [], "owner": _fading[id]["owner"], "rect": rect}, _fading[id]["left"] / FADE_SECONDS)
	_last_seen.clear()
	var rects: Array[Rect2] = []
	for counter: Dictionary in counters:
		for id: int in counter["units"]:
			_last_seen[id] = {"map": counter["map"], "owner": counter["owner"]}
		# Only standing counters push labels aside, so names don't pop in and out as a unit walks by.
		if not counter["marching"]:
			rects.append(counter["rect"])
		_draw_counter(counter)
	for province: int in state.battle_provinces():
		_draw_swords((_points[province] - camera.position) * camera.zoom.x + size / 2.0 - Vector2(0, COUNTER_SIZE.y * 1.3 * ui_scale))
	labels.blocked = rects


func _draw_swords(at: Vector2) -> void:
	var r: float = 13.0 * ui_scale
	draw_circle(at, r + 2.0 * ui_scale, INK)
	draw_circle(at, r + 0.5 * ui_scale, PAPER)
	for side: float in [-1.0, 1.0]:
		var tip := at + Vector2(side * -0.65, -0.65) * r
		var hilt := at + Vector2(side * 0.6, 0.6) * r
		draw_line(tip, hilt, INK, 2.5 * ui_scale, true)
		var guard: Vector2 = at.lerp(hilt, 0.55)
		draw_line(guard + Vector2(side * 0.25, -0.25) * r, guard - Vector2(side * 0.25, -0.25) * r, INK, 2.0 * ui_scale, true)


func _draw_route(unit: int, fraction: float) -> void:
	var points: PackedVector2Array = route_points(unit, fraction)
	var colour: Color = _colours.get(state.units[unit]["owner"], Color.GRAY)
	for i: int in points.size():
		points[i] = (points[i] - camera.position) * camera.zoom.x + size / 2.0
	for i: int in points.size() - 1:
		draw_dashed_line(points[i], points[i + 1], INK, 5.0 * ui_scale, DASH * ui_scale, true, true)
		draw_dashed_line(points[i], points[i + 1], colour, 3.0 * ui_scale, DASH * ui_scale, true, true)
	draw_circle(points[points.size() - 1], 6.0 * ui_scale, INK)
	draw_circle(points[points.size() - 1], 4.0 * ui_scale, colour)


func _draw_counter(counter: Dictionary, alpha: float = 1.0) -> void:
	var rect: Rect2 = counter["rect"]
	var line: float = 2.0 * ui_scale
	var ink := Color(INK, alpha)
	if counter["units"].any(selected_units.has):
		draw_rect(rect.grow(line * 4.0), HIGHLIGHT)
	draw_rect(Rect2(rect.position + Vector2(line, line) * 1.5, rect.size).grow(line * 2.0), Color(SHADOW, SHADOW.a * alpha))
	draw_rect(rect.grow(line * 2.0), ink)
	draw_rect(rect.grow(line), Color(PAPER, alpha))  # keeps a counter visible on its own country's colour
	draw_rect(rect, Color(_colours.get(counter["owner"], Color.GRAY), alpha))
	draw_rect(rect, ink, false, line * 0.6)
	draw_line(rect.position, rect.end, ink, line * 0.75, true)
	draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y), ink, line * 0.75, true)
	if counter["units"].is_empty():
		return
	var strength: float = counter["units"].reduce(func(sum: float, id: int) -> float: return sum + state.units[id]["strength"], 0.0) / counter["units"].size() / 100.0
	var bar := Rect2(rect.position.x - line, rect.end.y + line * 2.0, rect.size.x + line * 2.0, line * 2.5)
	draw_rect(bar.grow(line * 0.5), INK)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * strength, bar.size.y)), BAR_LOW.lerp(BAR_HIGH, strength))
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
