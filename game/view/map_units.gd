class_name MapUnits
extends Control
## Unit counters, drawn in screen space: a plate in the owner's colour with a paper ring,
## standing on the province's city (or label point). Zoomed in, a soldier, gun, howitzer, truck or tank stands on the plate, turned to
## where it goes or fights; zoomed out it fits inside. Units standing in the same
## province share one counter with a number. A marching unit slides along its leg, interpolated between ticks.
## A small star marks each capital. A strength bar sits under each counter; units attacking a
## province stand at the front line part way along their leg, and the province smokes and flashes, with crossed
## swords when zoomed out. Artillery fires from its own province: a thin arc shows where to, shells fly along it and
## burst among the enemy (ADR-035). A destroyed unit's counter fades out. Under the counters lie the attack plans of the
## player's armies: an arrow in the army's colour to each target; the target's number sits beside its counter.
## A front across the sea is a dashed line in the army's colour over the water. Of the divisions the player can't make out
## there is one grey counter per province, with a question mark and how many there may be; of those out of sight nothing (ADR-039).
## All but the numbers, swords, routes and plans comes from one atlas, so the renderer can batch it.

const COUNTER_SIZE := Vector2(34, 24)
const INK := Color(0.09, 0.07, 0.05)
const PAPER := Color(0.95, 0.92, 0.84)
const SHADOW := Color(0, 0, 0, 0.35)
const HIGHLIGHT := Color(1.0, 0.85, 0.2)
const FIRE := Color(1.0, 0.6, 0.15)
const DASH := 10.0
## From this zoom on, scaled by the screen's density, figures stand on the plates.
const FIGURE_ZOOM := 0.45
const CAPITAL_RADIUS := 6.0
const BADGE_FONT_SIZE := 15
## Sight's sizes as the numbers they stand for.
const SIZE_NUMBERS: Dictionary[int, String] = {2: "1–2", 5: "3–5", 8: "6+"}
## How far from the attacked province's point an attacking counter stands, in counter diagonals.
const FRONT_GAP := 1.3
const FADE_SECONDS := 0.8
## Sprites by tools/build_unit_art.py, which sets the cell size, the scale, the ground line and the order of the cells.
const ART := preload("res://data/unit_art.png")
const CELL := Vector2(64, 56)
const ART_SCALE := 3.0
const GROUND := 51.0
const CELLS: Dictionary[String, Vector2] = {
	"infantry": Vector2(0, 0), "infantry_fire": Vector2(1, 0), "armour": Vector2(2, 0), "infantry_small": Vector2(3, 0),
	"infantry_paint": Vector2(0, 1), "infantry_fire_paint": Vector2(1, 1), "armour_paint": Vector2(2, 1), "smoke": Vector2(3, 1),
	"burst": Vector2(0, 2), "badge": Vector2(1, 2), "white": Vector2(2, 2), "motorised_small": Vector2(3, 2),
	"motorised": Vector2(0, 3), "motorised_fire": Vector2(1, 3), "anti_tank": Vector2(2, 3), "anti_tank_small": Vector2(3, 3),
	"motorised_paint": Vector2(0, 4), "motorised_fire_paint": Vector2(1, 4), "anti_tank_paint": Vector2(2, 4), "artillery_small": Vector2(3, 4),
	"artillery": Vector2(0, 5), "artillery_paint": Vector2(1, 5), "eye": Vector2(2, 5), "armoured_car_small": Vector2(3, 5),
	"armoured_car": Vector2(0, 6), "armoured_car_paint": Vector2(1, 6),
}
const FIGURE_SCALE := 0.9
## How far a figure's cloth or hull takes on the owner's colour.
const PAINT := 0.62
## Where the shot leaves the gun, from the middle of the ground line, facing right, and the flash's size.
const MUZZLES: Dictionary[String, Vector2] = {
	"infantry": Vector2(31, -31), "motorised": Vector2(27, -36), "anti_tank": Vector2(30, -21.5), "armour": Vector2(30, -23.5),
	"artillery": Vector2(27, -42.5), "armoured_car": Vector2(23, -28.5),
}
const FLASH_SIZES: Dictionary[String, float] = {"infantry": 22.0, "motorised": 22.0, "anti_tank": 28.0, "armour": 34.0, "artillery": 38.0, "armoured_car": 18.0}
const SHOT_EVERY := 0.9  # seconds
const SHOT_SECONDS := 0.18
## Artillery fires more slowly, and its shells are this long in the air.
const SALVO_EVERY := 1.5
const FLIGHT_SECONDS := 0.7
const BURST_SECONDS := 0.45
## How high the arc of a shell rises, as a share of its length.
const ARC := 0.22
const SMOKE_PUFFS := 10
const SMOKE_SECONDS := 2.6
const SMOKE_DARK := Color(0.3, 0.27, 0.24)
const SMOKE_LIGHT := Color(0.93, 0.89, 0.82)
const BURSTS := 3
const ARROW_WIDTH := 10.0
const TARGET_FONT_SIZE := 18
const TARGET_RADIUS := 13.0
## Where a target's number stands from the province's point: left of a counter there, clear of its badge.
const TARGET_OFFSET := Vector2(-38, 5)
## Half the length of a front's line across the sea: map pixels, but at least this much of the screen, to show past
## the counters on the coast.
const SEA_FRONT_REACH := 40.0
const SEA_FRONT_MIN_REACH := 60.0
const SEA_FRONT_WIDTH := 5.0
const SEA_FRONT_DASH := 12.0
const UNSELECTED_PLAN_ALPHA := 0.6
const BAR_LOW := Color(0.8, 0.15, 0.1)
const BAR_HIGH := Color(0.25, 0.7, 0.2)

var state: GameState
var clock: GameClock
var camera: MapCamera
## The units given orders; their counters light up and show their routes. Assign a new array to change it.
var selected_units: Array[int] = []:
	set(value):
		selected_units = value
		queue_redraw()
## The army whose plan stands out; 0 for none.
var selected_army: int = 0:
	set(value):
		if value != selected_army:
			selected_army = value
			queue_redraw()
## The crossings where a front of the player faces an enemy over water, as {from, to, at, colour}: both provinces,
## the map point halfway over the water and the army's colour.
var sea_fronts: Array[Dictionary] = []:
	set(value):
		sea_fronts = value
		queue_redraw()
var ui_scale: float = maxf(1.0, DisplayServer.screen_get_dpi() / 160.0)
var _provinces: ProvinceIndex
var _colours: Dictionary[String, Color] = {}
var _points: Dictionary[int, Vector2] = {}
var _last_view := Vector3.INF
var _dirty := true
## Which artillery fires where, as GameState.gunfire(); worked out again only after something changed.
var _gunfire: Dictionary[int, int] = {}
var _gunfire_stale := true
## Seconds of battle shown so far; stands still while the game is paused.
var _battle_time := 0.0
## Where each drawn unit last stood, its counter's owner, type and side, so a destroyed unit can fade out where it was.
var _last_seen: Dictionary[int, Dictionary] = {}
## Units that were destroyed or went out of sight, still fading: unit ID, or minus the province of a grey counter -> {map, owner,
## type, left_facing, size, left (seconds)}.
var _fading: Dictionary[int, Dictionary] = {}
## Those that came into sight, keyed alike -> the seconds until they show fully.
var _appearing: Dictionary[int, float] = {}
## What the player saw at the last frame.
var _sight: Sight


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func setup(provinces: ProvinceIndex, colours: Dictionary[String, Color]) -> void:
	_provinces = provinces
	_colours = colours
	for id: int in provinces.ids():
		_points[id] = map_point(provinces.get_province(id))
	state.events.connect(_on_events)


func _on_events(list: Array[Dictionary]) -> void:
	_dirty = true
	_gunfire_stale = true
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
	for id: int in _appearing.keys():
		_appearing[id] -= delta
		if _appearing[id] <= 0.0:
			_appearing.erase(id)
	_watch_sight()
	if clock.speed > 0:
		_battle_time += delta
	var view := Vector3(camera.position.x, camera.position.y, camera.zoom.x)
	var marching: bool = clock.speed > 0 and state.units.values().any(func(u: Dictionary) -> bool: return not u["route"].is_empty() or u["progress_km"] < 0.0 or u["shelling"] != 0)
	if view != _last_view or marching or _dirty or not _fading.is_empty() or not _appearing.is_empty():
		_last_view = view
		_dirty = false
		queue_redraw()


## Fades counters out and in as they leave and enter the player's sight.
func _watch_sight() -> void:
	var now: Sight = state.sight(state.player)
	if now == _sight:
		return
	# Before a country is picked everything shows; fading that out would tell where the enemy stands.
	if _sight != null and not _sight.friends.is_empty():
		for id: int in _last_seen:
			if now.size(-id) == 0 if id < 0 else state.units.has(id) and not now.sees(id):
				_fading[id] = _last_seen[id].merged({"left": FADE_SECONDS})
		for id: int in state.units:
			if now.sees(id) and not _sight.sees(id):
				_appearing[id] = FADE_SECONDS
		for province: int in now.rough_provinces():
			if _sight.size(province) == 0:
				_appearing[-province] = FADE_SECONDS
	_sight = now
	_dirty = true


## The counters at this view: map point, screen rect, owner, unit IDs; a grey one has no owner or units but a province and
## a size. tick_fraction is how far the clock is
## into the next tick, so marching counters move smoothly between ticks.
func layout(center: Vector2, cam_zoom: float, view_size: Vector2, tick_fraction: float) -> Array[Dictionary]:
	var size: Vector2 = COUNTER_SIZE * ui_scale
	var screen := Rect2(Vector2.ZERO, view_size).grow(size.x)
	var stacks: Dictionary = {}
	var counters: Array[Dictionary] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids.filter(state.scouting):  # last, so that they stand beside those that hold the province
		ids.erase(id)
		ids.append(id)
	var gap: float = size.length() * FRONT_GAP / cam_zoom
	var fronts: Dictionary = {}
	var abreast: Dictionary = {}  # point on the map -> the countries' counters on the road there
	var on_the_road: Callable = func(id: int, at: Vector2, anchor: Vector2) -> Dictionary:
		# Allies that attack over the same leg stand next to each other.
		var shift: float = abreast.get(at, 0) * (size.x + 8.0 * ui_scale)
		abreast[at] = abreast.get(at, 0) + 1
		return {"units": [id], "owner": state.units[id]["owner"], "map": at, "rect": Rect2(anchor + Vector2(shift, 0) - size / 2.0, size), "marching": true}
	var sight: Sight = state.sight(state.player)
	for id: int in ids:
		if not sight.sees(id):
			continue
		var unit: Dictionary = state.units[id]
		var at: Vector2 = unit_point(id, tick_fraction)
		var front: String = ""
		var beyond: int = unit["route"][0] if unit["progress_km"] > 0.0 else unit["back_from"] if unit["progress_km"] < 0.0 else 0
		if beyond != 0 and absf(unit["progress_km"]) <= state.distance_km(unit["province"], beyond):  # not still on a road past it
			# Zoomed out, the border may be so close to the defenders' counter that attackers would cover it.
			var target: Vector2 = _points[beyond]
			var origin: Vector2 = _points[unit["province"]]
			at = _clear_of_border(at, id, beyond, gap / 2.0)
			var stop: float = minf(gap, origin.distance_to(target))
			if at.distance_to(target) < stop and state.is_stopped(id, beyond):
				at = target + (origin - target).normalized() * stop
				front = "%d>%d>%s%s" % [unit["province"], beyond, unit["owner"], "" if unit["progress_km"] > 0.0 else " back"]
		var anchor: Vector2 = (at - center) * cam_zoom + view_size / 2.0
		if not screen.has_point(anchor):
			continue
		if not front.is_empty():
			# Divisions attacking from the same province along the same leg share one counter.
			if fronts.has(front):
				fronts[front]["units"].append(id)
				continue
			fronts[front] = on_the_road.call(id, at, anchor)
			counters.append(fronts[front])
			continue
		if unit["progress_km"] != 0.0:
			# Divisions marching side by side share one counter too.
			var march: String = "%d>%d>%s>%s" % [unit["province"], unit["back_from"] if unit["route"].is_empty() else unit["route"][0], unit["owner"], unit["progress_km"]]
			if fronts.has(march):
				fronts[march]["units"].append(id)
				continue
			fronts[march] = on_the_road.call(id, at, anchor)
			counters.append(fronts[march])
			continue
		# One stack per owner in a province; each further owner stands beside the first.
		var here: Dictionary = stacks.get(unit["province"], {})
		if here.has(unit["owner"]):
			here[unit["owner"]]["units"].append(id)
			continue
		var shift: float = here.size() * (size.x + (22.0 if state.scouting(id) else 8.0) * ui_scale)  # clear of the figure that holds the province
		var counter := {"units": [id], "owner": unit["owner"], "map": at, "rect": Rect2(anchor + Vector2(shift - size.x / 2.0, -size.y / 2.0), size), "marching": false}
		here[unit["owner"]] = counter
		stacks[unit["province"]] = here
		counters.append(counter)
	for province: int in sight.rough_provinces():
		var anchor: Vector2 = (_points[province] - center) * cam_zoom + view_size / 2.0
		if screen.has_point(anchor):
			var shift: float = stacks.get(province, {}).size() * (size.x + 8.0 * ui_scale)
			counters.append({"units": [], "owner": "", "province": province, "size": sight.size(province), "map": _points[province], "rect": Rect2(anchor + Vector2(shift - size.x / 2.0, -size.y / 2.0), size), "marching": false})
	return counters


## Where a counter on the leg to beyond is drawn: at the border it stands this far back on its own side, so that divisions
## attacking each other both show. The shift fades out on both sides of the border, so that no counter jumps.
func _clear_of_border(at: Vector2, unit: int, beyond: int, back: float) -> Vector2:
	var from: int = state.units[unit]["province"]
	var leg: Vector2 = _points[beyond] - _points[from]
	var border: float = leg.length() * state.border_km(from, beyond) / state.distance_km(from, beyond)
	var reach: float = minf(back * 2.0, minf(border, leg.length() - border))
	var past: float = absf(at.distance_to(_points[from]) - border)
	return at if past >= reach else at - leg.normalized() * (reach - past) / 2.0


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
	if shows_figures(camera.zoom.x):  # a figure rises above its plate
		for i: int in range(counters.size() - 1, -1, -1):
			var rect: Rect2 = counters[i]["rect"]
			if Rect2(rect.position - Vector2(0, rect.size.y * 0.8), rect.size).has_point(screen_point):
				return counters[i]
	return {}


## The type a counter shows: artillery that is firing, else the one with the most attack in the stack, against those it
## fights or else infantry.
func shown_type(ids: Array) -> String:
	if ids.all(func(id: int) -> bool: return state.units[id]["type"] == state.units[ids[0]]["type"]):
		return state.units[ids[0]]["type"]
	for id: int in ids:
		if _fires_at(id) != 0:
			return state.units[id]["type"]
	var targets: Dictionary = state.opposition(state.opponents(ids[0]))["targets"]
	var power: Dictionary[String, float] = {}
	var best := ""
	for id: int in ids:
		var type: String = state.units[id]["type"]
		power[type] = power.get(type, 0.0) + state.attack_against(type, targets)
		if best.is_empty() or power[type] > power[best]:
			best = type
	return best


## Whether a counter looks left: to where it marches or attacks, or to the attackers of its province, given as
## attacked province -> map point they come from.
func faces_left(counter: Dictionary, attackers: Dictionary[int, Vector2]) -> bool:
	var unit: Dictionary = state.units[counter["units"][0]]
	var goal: Vector2 = counter["map"]
	if unit["progress_km"] < 0.0:
		goal = _points[unit["province"]]
	elif not unit["route"].is_empty():
		goal = _points[unit["route"][0]]
	elif _aim(counter["units"]) != 0:
		goal = _points[_aim(counter["units"])]
	elif attackers.has(unit["province"]):
		goal = attackers[unit["province"]]
	return goal.x < counter["map"].x


## The province the artillery in a counter fires at; 0 if it has none that fires.
func _aim(ids: Array) -> int:
	for id: int in ids:
		if _fires_at(id) != 0:
			return _fires_at(id)
	return 0


func _fires_at(unit: int) -> int:
	if _gunfire_stale:
		_gunfire = state.gunfire()
		_gunfire_stale = false
	return _gunfire.get(unit, 0)


## Whether figures stand on the plates at this zoom.
func shows_figures(cam_zoom: float) -> bool:
	return cam_zoom >= minf(FIGURE_ZOOM * ui_scale, MapCamera.MAX_ZOOM / 2.0)


func _draw() -> void:
	if state == null:
		return
	_watch_sight()  # an event may ask for a drawing before the next _process
	var fraction: float = clock.tick_fraction()
	var figures: bool = shows_figures(camera.zoom.x)
	for id: int in state.capitals.values():
		_draw_capital(_on_screen(_points[id]))
	for front: Dictionary in sea_fronts:
		_draw_sea_front(front)
	_draw_plans()
	var drawn: Dictionary = {}
	for id: int in selected_units:
		if state.units.has(id):
			# A group on the same march needs its route drawn only once.
			var march: Array = [state.units[id]["province"], state.units[id]["route"], state.units[id]["progress_km"]]
			if not drawn.has(march):
				drawn[march] = true
				_draw_route(id, fraction)
	var battles: Array[int] = state.battle_provinces().filter(func(p: int) -> bool: return state.sight(state.player).level(p) != Sight.NONE)
	for province: int in battles:
		var at: Vector2 = _on_screen(_points[province])
		if Rect2(Vector2.ZERO, size).grow(80.0 * ui_scale).has_point(at):
			_draw_smoke(province, at, ui_scale * (1.0 if figures else 0.6))
			_draw_bursts(province, at, ui_scale * (1.0 if figures else 0.6))
	var counters: Array[Dictionary] = layout(camera.position, camera.zoom.x, size, fraction)
	for id: int in _fading:
		var anchor: Vector2 = _on_screen(_fading[id]["map"])
		var rect := Rect2(anchor - COUNTER_SIZE * ui_scale / 2.0, COUNTER_SIZE * ui_scale)
		_draw_counter(_fading[id].merged({"units": [], "rect": rect}), figures, _fading[id]["left"] / FADE_SECONDS)
	_last_seen.clear()
	var attackers: Dictionary[int, Vector2] = {}
	for id: int in state.units:
		if state.attacking(id):
			attackers[state.units[id]["route"][0]] = _points[state.units[id]["province"]]
	for counter: Dictionary in counters:
		counter["type"] = "" if counter.has("size") else shown_type(counter["units"])
		counter["left_facing"] = not counter.has("size") and faces_left(counter, attackers)
		counter["arcs"] = _fire_arcs(counter, figures)
		_draw_arcs(counter["arcs"])
	for counter: Dictionary in counters:
		var seen := {"map": counter["map"], "owner": counter["owner"], "type": counter["type"], "left_facing": counter["left_facing"]}
		for id: int in counter["units"]:
			_last_seen[id] = seen
		if counter.has("size"):
			_last_seen[-counter["province"]] = seen.merged({"size": counter["size"]})
		var fresh: Array = counter["units"].map(func(id: int) -> float: return _appearing.get(id, 0.0)) if not counter.has("size") else [_appearing.get(-counter["province"], 0.0)]
		_draw_counter(counter, figures, 1.0 - fresh.min() / FADE_SECONDS)
	for counter: Dictionary in counters:
		_draw_shells(counter["arcs"], ui_scale * (1.0 if figures else 0.6))
	if not figures:
		for province: int in battles:
			_draw_swords(_on_screen(_points[province]) - Vector2(0, COUNTER_SIZE.y * 1.3 * ui_scale))
	_draw_targets()


func _on_screen(map: Vector2) -> Vector2:
	return (map - camera.position) * camera.zoom.x + size / 2.0


func _draw_cell(cell: String, rect: Rect2, colour: Color = Color.WHITE, flipped: bool = false) -> void:
	if flipped:
		rect.size.x = -rect.size.x
	draw_texture_rect_region(ART, rect, Rect2(CELLS[cell] * CELL * ART_SCALE, CELL * ART_SCALE), colour)


func _draw_box(rect: Rect2, colour: Color) -> void:
	draw_texture_rect_region(ART, rect, Rect2((CELLS["white"] + Vector2(0.5, 0.5)) * CELL * ART_SCALE, Vector2.ONE), colour)


## A repeatable pseudo-random number from 0 to 1, so battle effects need no state of their own.
static func _noise(a: int, b: int, c: int) -> float:
	return fposmod(sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453, 1.0)


## Puffs that rise, grow and thin out over a province under attack, each starting again somewhere else.
func _draw_smoke(province: int, at: Vector2, s: float) -> void:
	for i: int in SMOKE_PUFFS:
		var life: float = _battle_time / SMOKE_SECONDS + float(i) / SMOKE_PUFFS + _noise(province, 0, 0)
		var round_nr: int = floori(life)
		var age: float = life - round_nr
		var centre: Vector2 = at + Vector2(lerpf(-34.0, 34.0, _noise(province, i, round_nr)) + age * 10.0, -4.0 - age * 46.0) * s
		var extent: Vector2 = CELL * lerpf(0.45, 1.0, age) * s
		_draw_cell("smoke", Rect2(centre - extent / 2.0, extent), Color(SMOKE_DARK.lerp(SMOKE_LIGHT, age), minf(age * 8.0, 1.0) * minf((1.0 - age) * 1.6, 0.92)))


## Whether scouts are drawn to the right of the counter that holds a province, where no shells should seem to land.
func _scouts_beside(province: int) -> bool:
	return state.units.keys().any(func(id: int) -> bool:
		return state.units[id]["province"] == province and state.scouting(id) and state.sight(state.player).sees(id))


## Shells that burst around the defenders.
func _draw_bursts(province: int, at: Vector2, s: float) -> void:
	var left_only: bool = _scouts_beside(province)
	for i: int in BURSTS:
		var life: float = _battle_time / SHOT_EVERY + float(i) / BURSTS + _noise(province, i, 0)
		var round_nr: int = floori(life)
		var age: float = (life - round_nr) * SHOT_EVERY / (SHOT_SECONDS * 2.0)
		if age > 1.0:
			continue
		var side: float = -1.0 if left_only or _noise(province, i, round_nr) < 0.5 else 1.0
		var centre: Vector2 = at + Vector2(side * lerpf(24.0, 40.0, _noise(province, round_nr, i)), lerpf(-26.0, 12.0, _noise(round_nr, province, i))) * s
		var extent: Vector2 = CELL * lerpf(0.3, 0.65, sin(age * PI)) * s
		_draw_cell("burst", Rect2(centre - extent / 2.0, extent))


## The ways the shells of a counter's artillery take over the screen: province they land in -> {unit, arc}.
func _fire_arcs(counter: Dictionary, figures: bool) -> Dictionary:
	var result: Dictionary = {}
	for id: int in counter["units"]:
		var province: int = _fires_at(id)
		if province != 0 and not result.has(province):
			var rect: Rect2 = counter["rect"]
			var from: Vector2 = rect.get_center()
			if figures:
				from = Vector2(from.x, rect.end.y - 3.0 * ui_scale) + MUZZLES["artillery"] * Vector2(-1.0 if counter["left_facing"] else 1.0, 1.0) * FIGURE_SCALE * ui_scale
			result[province] = {"unit": id, "arc": fire_arc(from, _on_screen(_points[province]))}
	return result


func _draw_arcs(arcs: Dictionary) -> void:
	for province: int in arcs:
		var arc: PackedVector2Array = arcs[province]["arc"]
		for i: int in range(1, arc.size() - 1, 2):
			draw_line(arc[i], arc[i + 1], INK, 5.0 * ui_scale, true)
			draw_line(arc[i], arc[i + 1], FIRE, 3.0 * ui_scale, true)


## Of each arc a shell in flight, or its bursts where it lands.
func _draw_shells(arcs: Dictionary, s: float) -> void:
	for province: int in arcs:
		var arc: PackedVector2Array = arcs[province]["arc"]
		var salvo: float = _salvo(arcs[province]["unit"])
		var time: float = fposmod(salvo, 1.0) * SALVO_EVERY
		if time < FLIGHT_SECONDS:
			var at: float = time / FLIGHT_SECONDS * (arc.size() - 1)
			var shell: Vector2 = arc[floori(at)].lerp(arc[mini(floori(at) + 1, arc.size() - 1)], fposmod(at, 1.0))
			draw_circle(shell, 4.5 * ui_scale, PAPER)
			draw_circle(shell, 3.2 * ui_scale, INK)
		elif time < FLIGHT_SECONDS + BURST_SECONDS:
			var age: float = (time - FLIGHT_SECONDS) / BURST_SECONDS
			var right: float = 8.0 if _scouts_beside(province) else 34.0
			for i: int in BURSTS:
				var spread := Vector2(lerpf(-34.0, right, _noise(province, floori(salvo), i)), lerpf(-22.0, 14.0, _noise(i, province, floori(salvo))))
				var extent: Vector2 = CELL * lerpf(0.4, 0.8, sin(age * PI)) * s
				_draw_cell("burst", Rect2(arc[-1] + spread * s - extent / 2.0, extent))


## How many times a gun has fired by now, the part after the point being the time since its last shot.
func _salvo(unit: int) -> float:
	return _battle_time / SALVO_EVERY + _noise(unit, 1, 0)


## A shell's way over the screen, rising above the straight line, in an even number of steps.
static func fire_arc(from: Vector2, to: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	var steps: int = maxi(8, floori(from.distance_to(to) / 14.0) * 2)
	for i: int in steps + 1:
		var f: float = float(i) / steps
		points.append(from.lerp(to, f) - Vector2(0, from.distance_to(to) * ARC * 4.0 * f * (1.0 - f)))
	return points


## Where the attack on each target of a plan comes from: the last earlier target next to it, else the
## nearest friendly province next to it, else 0.
func plan_origins(army: int) -> Array[int]:
	var plan: Array = state.armies[army]["plan"]
	var result: Array[int] = []
	for i: int in plan.size():
		var next_to: Array = state.neighbours(plan[i])
		var earlier: Array = plan.slice(0, i).filter(next_to.has)
		var own: Array = next_to.filter(state.is_behind_front.bind(state.armies[army]))
		own.sort_custom(func(a: int, b: int) -> bool: return state.distance_km(a, plan[i]) < state.distance_km(b, plan[i]))
		result.append(earlier.back() if not earlier.is_empty() else own[0] if not own.is_empty() else 0)
	return result


## The armies whose plans show, the selected one on top.
func _planning() -> Array:
	var armies: Array = state.armies.keys().filter(func(a: int) -> bool: return a != selected_army and state.armies[a]["owner"] == state.player)
	return armies + ([selected_army] if state.armies.has(selected_army) else [])


func _plan_colour(army: int) -> Color:
	return Color(ArmyBar.colour(army), 1.0 if army == selected_army else UNSELECTED_PLAN_ALPHA)


func _plan_outline(army: int) -> Color:
	var colour: Color = _plan_colour(army)
	return Color(INK if colour.get_luminance() > 0.3 else PAPER, colour.a)


## The ends of a sea front's line on the screen: halfway over the water, square to the march across.
func sea_front_line(front: Dictionary) -> PackedVector2Array:
	var middle: Vector2 = _on_screen(front["at"])
	var reach: float = maxf(SEA_FRONT_REACH * camera.zoom.x, SEA_FRONT_MIN_REACH * ui_scale)
	var side: Vector2 = _points[front["from"]].direction_to(_points[front["to"]]).orthogonal() * reach
	return PackedVector2Array([middle - side, middle + side])


func _draw_sea_front(front: Dictionary) -> void:
	var line: PackedVector2Array = sea_front_line(front)
	var along: Vector2 = line[0].direction_to(line[1])
	var length: float = line[0].distance_to(line[1])
	var dash: float = SEA_FRONT_DASH * ui_scale
	var count: int = ceili(length / dash / 1.6)
	var step: float = (length - dash) / (count - 1)
	for i: int in count:
		var start: Vector2 = line[0] + along * step * i
		var rim: Vector2 = along * 1.5 * ui_scale
		draw_line(start - rim, start + along * dash + rim, INK, (SEA_FRONT_WIDTH + 3.0) * ui_scale, true)
		draw_line(start, start + along * dash, front["colour"], SEA_FRONT_WIDTH * ui_scale, true)


func _draw_plans() -> void:
	for army: int in _planning():
		var plan: Array = state.armies[army]["plan"]
		var origins: Array[int] = plan_origins(army)
		for i: int in plan.size():
			if origins[i] != 0:
				_draw_arrow(_on_screen(_points[origins[i]]), _on_screen(_points[plan[i]]), army)


func _draw_targets() -> void:
	var radius: float = TARGET_RADIUS * ui_scale
	for army: int in _planning():
		var plan: Array = state.armies[army]["plan"]
		for i: int in plan.size():
			var at: Vector2 = _on_screen(_points[plan[i]]) + TARGET_OFFSET * ui_scale
			draw_circle(at, radius + 2.5 * ui_scale, _plan_outline(army))
			draw_circle(at, radius, _plan_colour(army))
			_draw_centred(str(i + 1), at, TARGET_FONT_SIZE, _plan_outline(army))


## A tapered arrow between two provinces' points, clear of the counters there and the target's number.
func _draw_arrow(from: Vector2, to: Vector2, army: int) -> void:
	var along: Vector2 = from.direction_to(to)
	var edge: Vector2 = (COUNTER_SIZE / 2.0 + Vector2(7, 9)) * ui_scale / along.abs().max(Vector2(0.001, 0.001))
	var gap: float = minf(edge.x, edge.y)
	var tip: Vector2 = to - along * gap
	while tip.distance_to(to + TARGET_OFFSET * ui_scale) < (TARGET_RADIUS + 5.0) * ui_scale:
		tip -= along
	from += along * gap
	var length: float = (tip - from).dot(along)
	var width: float = ARROW_WIDTH * ui_scale * (1.0 if army == selected_army else 0.7)
	if length < width:
		return  # zoomed out too far for an arrow
	var neck: Vector2 = tip - along * minf(width * 1.8, length * 0.8)
	var side: Vector2 = along.orthogonal() * width
	var shape := PackedVector2Array([
		from + side * 0.25, neck + side * 0.5, neck + side * 1.2, tip, neck - side * 1.2, neck - side * 0.5, from - side * 0.25,
	])
	draw_colored_polygon(shape, _plan_colour(army))
	shape.append(shape[0])
	draw_polyline(shape, _plan_outline(army), 2.0 * ui_scale, true)


func _draw_centred(text: String, at: Vector2, font_size: int, colour: Color) -> void:
	var font: Font = get_theme_default_font()
	font_size = roundi(font_size * ui_scale)
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, at + Vector2(-width / 2.0, (font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, colour)


func _draw_capital(at: Vector2) -> void:
	var radius: float = CAPITAL_RADIUS * ui_scale
	var star := PackedVector2Array()
	for i: int in 10:
		star.append(at + Vector2.UP.rotated(i * PI / 5.0) * radius * (0.9 if i % 2 == 0 else 0.4))
	draw_circle(at, radius + 1.5 * ui_scale, INK, true, -1.0, true)
	draw_circle(at, radius, PAPER, true, -1.0, true)
	draw_colored_polygon(star, INK)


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


func _draw_counter(counter: Dictionary, figures: bool, alpha: float = 1.0) -> void:
	var rect: Rect2 = counter["rect"]
	var line: float = 2.0 * ui_scale
	var ink := Color(INK, alpha)
	var strength := 0.0
	var selected := false
	for id: int in counter["units"]:
		strength += state.units[id]["strength"]
		selected = selected or selected_units.has(id)
	if selected:
		_draw_box(rect.grow(line * 4.0), HIGHLIGHT)
	_draw_box(Rect2(rect.position + Vector2(line, line) * 1.5, rect.size).grow(line * 2.0), Color(SHADOW, SHADOW.a * alpha))
	_draw_box(rect.grow(line * 2.0), ink)
	_draw_box(rect.grow(line), Color(PAPER, alpha))  # keeps a counter visible on its own country's colour
	_draw_box(rect.grow(line * 0.3), ink)
	_draw_box(rect.grow(line * -0.3), Color(_colours.get(counter["owner"], Color.GRAY), alpha))
	if counter.has("size"):
		_draw_size(counter, alpha)
		return
	_draw_figure(counter, figures, alpha)
	var count: int = counter["units"].size()
	if count == 0:
		return
	strength /= count * 100.0
	var bar := Rect2(rect.position.x - line, rect.end.y + line * 2.0, rect.size.x + line * 2.0, line * 2.5)
	_draw_box(bar.grow(line * 0.5), ink)
	_draw_box(Rect2(bar.position, Vector2(bar.size.x * strength, bar.size.y)), Color(BAR_LOW.lerp(BAR_HIGH, strength), alpha))
	if state.scouting(counter["units"][0]):
		var sign_size: Vector2 = CELL * 22.0 * ui_scale / 52.0
		_draw_cell("eye", Rect2(Vector2(rect.position.x if counter["left_facing"] else rect.end.x, rect.position.y) - sign_size / 2.0, sign_size), Color(1, 1, 1, alpha))
	if counter["units"].any(func(id: int) -> bool: return state.units[id]["cut_off"] > 0):
		# On the other side than the number of divisions, and below the gun.
		_draw_cut_off(Vector2(rect.end.x if figures and not counter["left_facing"] else rect.position.x, rect.end.y - 6.0 * ui_scale), alpha)
	if count > 1:
		var font: Font = get_theme_default_font()
		var font_size: int = roundi(BADGE_FONT_SIZE * ui_scale)
		var text := str(count)
		# At the figure's back, clear of the gun.
		var badge := Vector2(rect.position.x if figures and not counter["left_facing"] else rect.end.x, rect.position.y)
		# The disc is 52 of the cell's 64 wide.
		var extent: Vector2 = CELL * (font_size * 1.4 + line) / 52.0
		_draw_cell("badge", Rect2(badge - extent / 2.0, extent), Color(1, 1, 1, alpha))
		var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, badge + Vector2(-width / 2.0, (font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)


## A red sign with an exclamation mark at a corner of a counter: divisions here get no supplies (ADR-046).
func _draw_cut_off(at: Vector2, alpha: float) -> void:
	var size: float = 11.0 * ui_scale
	var corners := PackedVector2Array([at + Vector2(0.0, -size), at + Vector2(size, size * 0.8), at + Vector2(-size, size * 0.8)])
	draw_colored_polygon(corners, Color(BAR_LOW, alpha))
	corners.append(corners[0])
	draw_polyline(corners, Color(PAPER, alpha), 2.0 * ui_scale, true)
	_draw_centred("!", at + Vector2(0.0, size * 0.2), 15, Color(PAPER, alpha))


## On a grey counter: a question mark, and how many divisions there may be on a label at its corner.
func _draw_size(counter: Dictionary, alpha: float) -> void:
	var rect: Rect2 = counter["rect"]
	_draw_centred("?", rect.get_center(), 20, Color(INK, alpha))
	var text: String = SIZE_NUMBERS[counter["size"]]
	var width: float = get_theme_default_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(BADGE_FONT_SIZE * ui_scale)).x
	var label := Rect2(Vector2(rect.end.x, rect.position.y), Vector2.ZERO).grow_individual(width / 2.0 + 4.0 * ui_scale, 9.0 * ui_scale, width / 2.0 + 4.0 * ui_scale, 9.0 * ui_scale)
	_draw_box(label.grow(1.5 * ui_scale), Color(INK, alpha))
	_draw_box(label, Color(PAPER, alpha))
	_draw_centred(text, label.get_center(), BADGE_FONT_SIZE, Color(INK, alpha))


## The figure of a counter; in battle, or when it shells, it fires, with a flash at the muzzle.
func _draw_figure(counter: Dictionary, figures: bool, alpha: float) -> void:
	var rect: Rect2 = counter["rect"]
	var type: String = counter["type"]
	var left: bool = counter["left_facing"]
	var tint := Color(1, 1, 1, alpha)
	if not figures:
		var fit: Vector2 = CELL * rect.size.y / CELL.y * 1.1
		_draw_cell(type + "_small" if CELLS.has(type + "_small") else type, Rect2(rect.get_center() - fit / 2.0, fit), tint, left)
		return
	var s: float = FIGURE_SCALE * ui_scale
	var ground := Vector2(rect.get_center().x, rect.end.y - 3.0 * ui_scale)
	var box := Rect2(ground - Vector2(CELL.x / 2.0, GROUND) * s, CELL * s)
	var cell: String = type
	var side: float = -1.0 if left else 1.0
	var firing := false
	var units: Array = counter["units"]
	if not units.is_empty() and state.in_battle(units[0]):
		firing = fposmod(_battle_time / SHOT_EVERY + _noise(units[0], 1, 0), 1.0) * SHOT_EVERY < SHOT_SECONDS
		if firing:
			box.position.x -= side * 1.5 * s
		if CELLS.has(type + "_fire"):
			cell = type + "_fire"
	elif type == "artillery":
		for id: int in units:
			firing = firing or _fires_at(id) != 0 and fposmod(_salvo(id), 1.0) * SALVO_EVERY < SHOT_SECONDS
		if firing:
			box.position.x -= side * 2.5 * s
	_draw_cell(cell, box, tint, left)
	_draw_cell(cell + "_paint", box, Color(_colours.get(counter["owner"], Color.GRAY), PAINT * alpha), left)
	if firing:
		var flash: Vector2 = CELL / CELL.x * FLASH_SIZES[type] * s
		var muzzle: Vector2 = ground + MUZZLES[type] * Vector2(side, 1) * s
		_draw_cell("burst", Rect2(muzzle - flash / 2.0, flash), tint)
