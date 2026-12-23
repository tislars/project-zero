class_name MapUnits
extends Control
## Unit counters, drawn in screen space on the province's city (or label point). Zoomed out they are cardboard counters
## in the owner's colour with the symbol of a staff map. Zoomed in, a painted miniature of the country's army stands on a
## round base in the owner's colour, turned to where it goes or fights, with a paper tag (ADR-053). Card and tag show the
## type, the strength and the number of divisions: units standing in the same province share one counter.
## A marching unit slides along its leg, interpolated between ticks. A small star marks each capital. Units attacking a
## province stand at the front line part way along their leg, and the province smokes and flashes, with crossed
## swords when zoomed out. Artillery fires from its own province: a thin arc shows where to, shells fly along it and
## burst among the enemy (ADR-035). A destroyed unit's counter fades out. Under the counters lie the attack plans of the
## player's armies: an arrow in the army's colour to each target; the target's number sits beside its counter.
## A front across the sea is a dashed line in the army's colour over the water. Of the divisions the player can't make out
## there is one paper counter per province, with a question mark and how many there may be; of those out of sight nothing (ADR-039).
## All but the numbers, swords, routes and plans comes from one atlas, so the renderer can batch it.

## A cardboard counter.
const COUNTER_SIZE := Vector2(42, 28)
## A counter of divisions the player can't make out is this much wider, for "1–2".
const ROUGH_EXTRA := 14.0
## A miniature's base at scale 1.
const BASE_SIZE := Vector2(58, 22)
const TAG_SIZE := Vector2(58, 19)
## From the bottom of the base to its tag.
const TAG_GAP := 4.0
const INK := Color("#1d1710")
const PAPER := Color("#cdbf9b")
const SHADOW := Color(0, 0, 0, 0.38)
const HIGHLIGHT := Color(1.0, 0.85, 0.4)
const FIRE := Color(0.78, 0.36, 0.14)
const DASH := 10.0
## From this zoom on, scaled by the screen's density, miniatures stand on the map. They grow with the zoom.
const FIGURE_ZOOM := 0.8
const FIGURE_SCALES := Vector2(1.0, 2.0)
const CAPITAL_RADIUS := 6.0
const NUMBER_FONT_SIZE := 14
## Sight's sizes as the numbers they stand for.
const SIZE_NUMBERS: Dictionary[int, String] = {2: "1–2", 5: "3–5", 8: "6+"}
## How far from the attacked province's point an attacking counter stands, in counter widths and heights.
const FRONT_GAP := Vector2(1.05, 1.4)
## A counter that would jump further than this glides there instead, most of the way in GLIDE_SECONDS.
const JUMP := 6.0
const GLIDE_SECONDS := 0.2
const FADE_SECONDS := 0.8
## Sprites by tools/build_unit_art.py, which describes them in the JSON next to it.
const ART := preload("res://data/unit_art.png")
const ART_PATH := "res://data/unit_art.json"
## Whose miniatures a country uses. Four armies have their own; the others borrow those with the closest helmet.
const MODELS: Dictionary[String, String] = {
	"DEU": "DEU", "POL": "POL", "FRA": "FRA", "GBR": "GBR", "BEL": "FRA", "PRT": "GBR", "IRL": "GBR", "DNK": "GBR",
}
const OTHER_MODEL := "POL"
static var CELL: Vector2
static var ART_SCALE: float
## The line in a cell that figures stand on.
static var GROUND: float
static var CELLS: Dictionary[String, Vector2] = {}
## Per figure that shoots: where the shot leaves the gun, from the middle of the ground line, facing right.
static var MUZZLES: Dictionary[String, Vector2] = {}
const FLASH_SIZES: Dictionary[String, float] = {"infantry": 14.0, "motorised": 12.0, "anti_tank": 20.0, "armour": 22.0, "artillery": 28.0, "armoured_car": 14.0}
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
const SMOKE_DARK := Color(0.16, 0.14, 0.12)
const SMOKE_LIGHT := Color(0.62, 0.58, 0.51)
const BURSTS := 3
const ARROW_WIDTH := 10.0
const TARGET_FONT_SIZE := 18
const TARGET_RADIUS := 13.0
## Between a target's number and the counter to the right of it.
const TARGET_GAP := 12.0
## Half the length of a front's line across the sea: map pixels, but at least this much of the screen, to show past
## the counters on the coast.
const SEA_FRONT_REACH := 40.0
const SEA_FRONT_MIN_REACH := 60.0
const SEA_FRONT_WIDTH := 5.0
const SEA_FRONT_DASH := 12.0
const UNSELECTED_PLAN_ALPHA := 0.6
const BAR_LOW := Color("#9c2a1e")
const BAR_HIGH := Color("#3f5a2c")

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
## Units whose counter would have jumped, such as when a battle on a short road ends -> how far on the map they still are
## from where they belong.
var _gliding: Dictionary[int, Vector2] = {}
var _last_zoom := 0.0
## Those that came into sight, keyed alike -> the seconds until they show fully.
var _appearing: Dictionary[int, float] = {}
## What the player saw at the last frame.
var _sight: Sight


static func _static_init() -> void:
	var facts: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ART_PATH))
	CELL = Vector2(facts["cell"][0], facts["cell"][1])
	ART_SCALE = facts["scale"]
	GROUND = facts["ground"]
	for cell: String in facts["cells"]:
		CELLS[cell] = Vector2(facts["cells"][cell][0], facts["cells"][cell][1])
	for figure: String in facts["muzzles"]:
		MUZZLES[figure] = Vector2(facts["muzzles"][figure][0], facts["muzzles"][figure][1])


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
	for id: int in _gliding.keys():
		_gliding[id] *= exp(-delta / GLIDE_SECONDS)
		if _gliding[id].length() * camera.zoom.x < 0.5 * ui_scale:
			_gliding.erase(id)
		_dirty = true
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
	var size: Vector2 = counter_size(cam_zoom)
	var screen := Rect2(Vector2.ZERO, view_size).grow(size.x * 2.0)
	var stacks: Dictionary = {}
	var counters: Array[Dictionary] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids.filter(state.scouting):  # last, so that they stand beside those that hold the province
		ids.erase(id)
		ids.append(id)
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
			var gap: float = front_gap(target - origin, cam_zoom, ui_scale)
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
		var shift: float = here.size() * (size.x + 8.0 * ui_scale)
		var counter := {"units": [id], "owner": unit["owner"], "map": at, "rect": Rect2(anchor + Vector2(shift - size.x / 2.0, -size.y / 2.0), size), "marching": false}
		here[unit["owner"]] = counter
		stacks[unit["province"]] = here
		counters.append(counter)
	for province: int in sight.rough_provinces():
		var anchor: Vector2 = (_points[province] - center) * cam_zoom + view_size / 2.0
		if screen.has_point(anchor):
			var rough: Vector2 = (COUNTER_SIZE + Vector2(ROUGH_EXTRA, 0)) * ui_scale
			var beside: int = stacks.get(province, {}).size()
			var shift: float = 0.0 if beside == 0 else beside * (size.x + 8.0 * ui_scale) + (rough.x - size.x) / 2.0
			counters.append({"units": [], "owner": "", "province": province, "size": sight.size(province), "map": _points[province], "rect": Rect2(anchor + Vector2(shift, 0) - rough / 2.0, rough), "marching": false})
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


## The counters of layout() in the order they are drawn: miniatures that stand nearer cover those behind them.
func back_to_front(counters: Array[Dictionary], figures: bool) -> Array[Dictionary]:
	if not figures:
		return counters
	var order: Array = range(counters.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var by: float = (counters[a]["rect"] as Rect2).end.y - (counters[b]["rect"] as Rect2).end.y
		return by < 0.0 if absf(by) > 0.01 else a < b)
	var sorted: Array[Dictionary] = []
	for i: int in order:
		sorted.append(counters[i])
	return sorted


## The topmost counter under a screen point, as in layout(); empty if none.
func counter_at(screen_point: Vector2) -> Dictionary:
	var counters: Array[Dictionary] = back_to_front(layout(camera.position, camera.zoom.x, size, clock.tick_fraction()), shows_figures(camera.zoom.x))
	var figures: bool = shows_figures(camera.zoom.x)
	counters.reverse()
	if figures:  # the tags lie on top of everything
		for counter: Dictionary in counters:
			if not counter.has("size") and _tag_rect(counter["rect"]).has_point(screen_point):
				return counter
	for counter: Dictionary in counters:
		if (counter["rect"] as Rect2).grow(6.0 * ui_scale).has_point(screen_point):
			return counter
		if figures and not counter.has("size") and _figure_rect(counter["rect"]).has_point(screen_point):
			return counter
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


## Whether miniatures stand on the map at this zoom, rather than cards.
static func figures_at(cam_zoom: float, density: float) -> bool:
	return cam_zoom >= minf(FIGURE_ZOOM * density, MapCamera.MAX_ZOOM / 2.0)


func shows_figures(cam_zoom: float) -> bool:
	return figures_at(cam_zoom, ui_scale)


## How much larger than in its cell a miniature is drawn, before the screen's density.
static func figure_scale(cam_zoom: float, density: float) -> float:
	return clampf(0.4 + 0.7 * cam_zoom / density, FIGURE_SCALES.x, FIGURE_SCALES.y)


## The room a counter takes on the screen: a card, or the base of a miniature.
static func size_at(cam_zoom: float, density: float) -> Vector2:
	return (BASE_SIZE * figure_scale(cam_zoom, density) if figures_at(cam_zoom, density) else COUNTER_SIZE) * density


## How far a counter reaches below its province's point: with its tag, for a miniature.
static func reach_below(cam_zoom: float, density: float) -> float:
	var tag: float = (TAG_GAP + TAG_SIZE.y) * density if figures_at(cam_zoom, density) else 0.0
	return size_at(cam_zoom, density).y / 2.0 + tag


## How far it reaches above that point: the head of a miniature.
static func reach_above(cam_zoom: float, density: float) -> float:
	var extent: Vector2 = size_at(cam_zoom, density)
	return extent.x / BASE_SIZE.x * 42.0 if figures_at(cam_zoom, density) else extent.y / 2.0


## How far apart on the map, in its pixels, counters along a direction stand clear of each other. They are wider than
## high, so one above the other they stand closer.
static func front_gap(direction: Vector2, cam_zoom: float, density: float) -> float:
	var room: Vector2 = size_at(cam_zoom, density) * FRONT_GAP / cam_zoom
	var way: Vector2 = direction.normalized().abs()
	return minf(room.x / maxf(way.x, 0.001), room.y / maxf(way.y, 0.001))


## Whether a miniature the player sees stands on a province's point.
static func miniature_in(game: GameState, province: int, cam_zoom: float, density: float) -> bool:
	return figures_at(cam_zoom, density) and occupied(game).has(province)


## The provinces on whose point a division the player sees stands, as keys.
static func occupied(game: GameState) -> Dictionary[int, bool]:
	var sight: Sight = game.sight(game.player)
	var provinces: Dictionary[int, bool] = {}
	for id: int in game.units:
		if game.units[id]["progress_km"] == 0.0 and sight.sees(id):
			provinces[game.units[id]["province"]] = true
	return provinces


func counter_size(cam_zoom: float) -> Vector2:
	return size_at(cam_zoom, ui_scale)


## Where the miniature on a base stands: above it, a little narrower.
func _figure_rect(base: Rect2) -> Rect2:
	var s: float = base.size.x / BASE_SIZE.x
	return Rect2(base.get_center() + Vector2(-24, -42) * s, Vector2(48, 42) * s)


## Where a target's number stands from its province's point: left of a counter there.
func target_offset(cam_zoom: float) -> Vector2:
	return Vector2(-counter_size(cam_zoom).x / 2.0 - (TARGET_RADIUS + TARGET_GAP) * ui_scale, 5.0 * ui_scale)


## The figure of a unit type in a country's army, as named in CELLS.
static func figure(country: String, type: String) -> String:
	return "%s_%s" % [MODELS.get(country, OTHER_MODEL), type]


func _draw() -> void:
	if state == null:
		return
	_watch_sight()  # an event may ask for a drawing before the next _process
	var fraction: float = clock.tick_fraction()
	var figures: bool = shows_figures(camera.zoom.x)
	var effects: float = ui_scale * (figure_scale(camera.zoom.x, ui_scale) * 0.85 if figures else 0.6)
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
			_draw_smoke(province, at, effects)
			_draw_bursts(province, at, effects)
	var counters: Array[Dictionary] = back_to_front(layout(camera.position, camera.zoom.x, size, fraction), figures)
	_glide(counters, camera.zoom.x)
	for id: int in _fading:
		var anchor: Vector2 = _on_screen(_fading[id]["map"])
		var extent: Vector2 = (COUNTER_SIZE + Vector2(ROUGH_EXTRA, 0)) * ui_scale if _fading[id].has("size") else counter_size(camera.zoom.x)
		var rect := Rect2(anchor - extent / 2.0, extent)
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
		counter["alpha"] = 1.0 - fresh.min() / FADE_SECONDS
		_draw_counter(counter, figures, counter["alpha"])
	if figures:  # after all figures, so that none covers a tag
		for counter: Dictionary in counters:
			if not counter.has("size"):
				_draw_tag(counter, counter["alpha"])
	for counter: Dictionary in counters:
		_draw_shells(counter["arcs"], effects)
	if not figures:
		for province: int in battles:
			_draw_swords(_on_screen(_points[province]) - Vector2(0, COUNTER_SIZE.y * 1.3 * ui_scale))
	_draw_targets()


## Lets counters that would jump glide to their new place.
func _glide(counters: Array[Dictionary], cam_zoom: float) -> void:
	for counter: Dictionary in counters:
		if counter.has("size"):
			continue
		var id: int = counter["units"][0]
		if _last_seen.has(id) and cam_zoom == _last_zoom:
			var jump: Vector2 = _last_seen[id]["map"] - counter["map"]
			var pixels: float = jump.length() * cam_zoom
			if pixels > JUMP * ui_scale and pixels < counter["rect"].size.x * 2.0:
				_gliding[id] = _gliding.get(id, Vector2.ZERO) + jump
		if _gliding.has(id):
			counter["rect"].position += _gliding[id] * cam_zoom
	_last_zoom = cam_zoom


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
			var from: Vector2 = _muzzle(rect, figure(counter["owner"], "artillery"), counter["left_facing"]) if figures else rect.get_center()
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
	var standing: Dictionary[int, bool] = {}
	if shows_figures(camera.zoom.x) and not _planning().is_empty():
		standing = occupied(state)
	for army: int in _planning():
		var plan: Array = state.armies[army]["plan"]
		var origins: Array[int] = plan_origins(army)
		for i: int in plan.size():
			if origins[i] != 0:
				_draw_arrow(origins[i], plan[i], army, standing)


func _draw_targets() -> void:
	var radius: float = TARGET_RADIUS * ui_scale
	for army: int in _planning():
		var plan: Array = state.armies[army]["plan"]
		for i: int in plan.size():
			var at: Vector2 = _on_screen(_points[plan[i]]) + target_offset(camera.zoom.x)
			draw_circle(at, radius + 2.5 * ui_scale, _plan_outline(army))
			draw_circle(at, radius, _plan_colour(army))
			_draw_centred(str(i + 1), at, TARGET_FONT_SIZE, _plan_outline(army))


## How far from a province's point, in a direction, a line on the screen is clear of a card there, or of a miniature.
func edge(direction: Vector2, miniature: bool) -> float:
	var zoom: float = camera.zoom.x
	var room: Vector2 = COUNTER_SIZE / 2.0 * ui_scale
	if miniature:
		room = Vector2(size_at(zoom, ui_scale).x / 2.0, reach_below(zoom, ui_scale) if direction.y > 0.0 else reach_above(zoom, ui_scale))
	var edges: Vector2 = (room + Vector2(7, 9) * ui_scale) / direction.abs().max(Vector2(0.001, 0.001))
	return minf(edges.x, edges.y)


## A tapered arrow between two provinces' points, clear of the counters there and the target's number.
## On a short road it starts under a miniature, or else ends under one, rather than not showing.
func _draw_arrow(origin: int, target: int, army: int, standing: Dictionary[int, bool]) -> void:
	for clear: Array in [[true, true], [false, true], [false, false]]:
		if _draw_arrow_between(_on_screen(_points[origin]), _on_screen(_points[target]), army, clear[0] and standing.has(origin), clear[1] and standing.has(target)):
			return


## False if there is no room for it. The last two say whether miniatures stand at its ends.
func _draw_arrow_between(from: Vector2, to: Vector2, army: int, at_origin: bool, at_target: bool) -> bool:
	var along: Vector2 = from.direction_to(to)
	var tip: Vector2 = to - along * edge(-along, at_target)
	while tip.distance_to(to + target_offset(camera.zoom.x)) < (TARGET_RADIUS + 5.0) * ui_scale:
		tip -= along
	from += along * edge(along, at_origin)
	var length: float = (tip - from).dot(along)
	var width: float = ARROW_WIDTH * ui_scale * (1.0 if army == selected_army else 0.7)
	if length < width:
		return false
	var neck: Vector2 = tip - along * minf(width * 1.8, length * 0.8)
	var side: Vector2 = along.orthogonal() * width
	var shape := PackedVector2Array([
		from + side * 0.25, neck + side * 0.5, neck + side * 1.2, tip, neck - side * 1.2, neck - side * 0.5, from - side * 0.25,
	])
	draw_colored_polygon(shape, _plan_colour(army))
	shape.append(shape[0])
	draw_polyline(shape, _plan_outline(army), 2.0 * ui_scale, true)
	return true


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
	var units: Array = counter["units"]
	var selected: bool = units.any(func(id: int) -> bool: return selected_units.has(id))
	if figures and not counter.has("size"):
		_draw_miniature(counter, selected, alpha)
	else:
		_draw_card(counter, selected, alpha)
	if units.is_empty():
		return
	var back := Vector2(rect.end.x if counter["left_facing"] else rect.position.x, rect.position.y)
	if state.scouting(units[0]):
		var sign_size: Vector2 = CELL * 22.0 * ui_scale / 52.0
		_draw_cell("eye", Rect2(back - sign_size / 2.0, sign_size), Color(1, 1, 1, alpha))
	if units.any(func(id: int) -> bool: return state.units[id]["cut_off"] > 0):
		_draw_cut_off(Vector2(rect.position.x + rect.end.x - back.x, rect.position.y), alpha)


## A cardboard counter, washed in its owner's colour; plain paper for divisions the player can't make out.
func _draw_card(counter: Dictionary, selected: bool, alpha: float) -> void:
	var u: float = ui_scale
	var card: Rect2 = counter["rect"]
	var rough: bool = counter.has("size")
	var ink := Color(INK, alpha)
	if selected:
		_draw_box(card.grow(4.0 * u), Color(HIGHLIGHT, alpha))
	_draw_box(Rect2(card.position + Vector2(2.5, 3.0) * u, card.size), Color(SHADOW, SHADOW.a * alpha))
	_draw_box(card.grow(1.2 * u), ink)
	_draw_box(card, Color(PAPER if rough else PAPER.lerp(_colours.get(counter["owner"], Color.GRAY), 0.6), alpha))
	_draw_box(Rect2(card.position, Vector2(card.size.x, 1.2 * u)), Color(1, 1, 1, 0.25 * alpha))  # light on the upper edge
	var inside := Rect2(card.position + Vector2(4, 3.5) * u, card.size - Vector2(8, 7) * u)
	if rough:
		_draw_symbol("unknown", inside.position, 21.0 * u, alpha)
		_draw_centred(SIZE_NUMBERS[counter["size"]], Vector2(inside.end.x - 11.0 * u, card.get_center().y), NUMBER_FONT_SIZE, ink)
		return
	_draw_symbol(counter["type"], inside.position, 23.0 * u, alpha)
	if counter["units"].is_empty():
		return
	_draw_centred(str(counter["units"].size()), Vector2(inside.end.x - 4.5 * u, inside.position.y + 7.5 * u), NUMBER_FONT_SIZE, ink)
	_draw_strength(counter["units"], Rect2(inside.position.x, inside.end.y - 2.5 * u, inside.size.x, 3.5 * u), alpha)


## A miniature on its base.
func _draw_miniature(counter: Dictionary, selected: bool, alpha: float) -> void:
	var rect: Rect2 = counter["rect"]
	var s: float = rect.size.x / BASE_SIZE.x
	var cell := Rect2(rect.get_center() - CELL * s / 2.0, CELL * s)
	_draw_cell("shadow", Rect2(cell.position + Vector2(-2, 1.5) * s, cell.size * 1.12), Color(1, 1, 1, 0.45 * alpha))
	if selected:
		_draw_cell("ring", cell.grow_individual(3.0 * s, 1.5 * s, 3.0 * s, 4.0 * s), Color(HIGHLIGHT, alpha))
	_draw_cell("base", cell, Color((_colours.get(counter["owner"], Color.GRAY) as Color).lightened(0.12), alpha))
	_draw_figure(counter, alpha)


func _tag_rect(base: Rect2) -> Rect2:
	return Rect2(Vector2(base.get_center().x - TAG_SIZE.x * ui_scale / 2.0, base.end.y + TAG_GAP * ui_scale), TAG_SIZE * ui_scale)


## The paper tag of a miniature: type, strength and number of divisions.
func _draw_tag(counter: Dictionary, alpha: float) -> void:
	var u: float = ui_scale
	var units: Array = counter["units"]
	var selected: bool = units.any(func(id: int) -> bool: return selected_units.has(id))
	var tag: Rect2 = _tag_rect(counter["rect"])
	_draw_box(Rect2(tag.position + Vector2(1.5, 2.0) * u, tag.size), Color(SHADOW, SHADOW.a * alpha))
	_draw_box(tag.grow(u), Color(HIGHLIGHT if selected else INK, alpha))
	_draw_box(tag, Color(PAPER, alpha))
	_draw_symbol(counter["type"], tag.position + Vector2(3.0, 2.5) * u, 21.0 * u, alpha)
	_draw_strength(units, Rect2(tag.position + Vector2(27.0, 7.5) * u, Vector2(16, 4) * u), alpha)
	_draw_centred(str(units.size()), Vector2(tag.end.x - 7.5 * u, tag.get_center().y), NUMBER_FONT_SIZE, Color(INK, alpha))


## The sign for a unit type on staff maps, with its corner at a point.
func _draw_symbol(type: String, corner: Vector2, width: float, alpha: float) -> void:
	# The frame starts at (3, 8) in the cell and is 58 wide.
	var s: float = width / 58.0
	_draw_cell(type + "_symbol", Rect2(corner - Vector2(3, 8) * s, CELL * s), Color(INK, alpha))


func _draw_strength(units: Array, bar: Rect2, alpha: float) -> void:
	var strength := 0.0
	for id: int in units:
		strength += state.units[id]["strength"] / (units.size() * 100.0)
	_draw_box(bar, Color(INK, 0.3 * alpha))
	_draw_box(Rect2(bar.position, Vector2(bar.size.x * strength, bar.size.y)), Color(BAR_LOW.lerp(BAR_HIGH, strength), alpha))


## A red sign with an exclamation mark at a corner of a counter: divisions here get no supplies (ADR-046).
func _draw_cut_off(at: Vector2, alpha: float) -> void:
	var size: float = 11.0 * ui_scale
	var corners := PackedVector2Array([at + Vector2(0.0, -size), at + Vector2(size, size * 0.8), at + Vector2(-size, size * 0.8)])
	draw_colored_polygon(corners, Color(BAR_LOW, alpha))
	corners.append(corners[0])
	draw_polyline(corners, Color(PAPER, alpha), 2.0 * ui_scale, true)
	_draw_centred("!", at + Vector2(0.0, size * 0.2), 15, Color(PAPER, alpha))


## The point on a base that a figure's ground line lies over: its feet are in front of the middle.
func _ground(base: Rect2) -> Vector2:
	return base.get_center() + Vector2(0, 6.0) * base.size.x / BASE_SIZE.x


## Where the shot leaves the gun of a figure on a base.
func _muzzle(base: Rect2, name: String, left: bool) -> Vector2:
	return _ground(base) + MUZZLES[name] * Vector2(-1.0 if left else 1.0, 1.0) * base.size.x / BASE_SIZE.x


## The figure of a counter; in battle, or when it shells, it fires, with a flash at the muzzle.
func _draw_figure(counter: Dictionary, alpha: float) -> void:
	var rect: Rect2 = counter["rect"]
	var type: String = counter["type"]
	var left: bool = counter["left_facing"]
	var s: float = rect.size.x / BASE_SIZE.x
	var cell: String = figure(counter["owner"], type)
	var kick := 0.0
	var units: Array = counter["units"]
	if not units.is_empty() and state.in_battle(units[0]):
		if CELLS.has(cell + "_fire"):
			cell += "_fire"
		if fposmod(_battle_time / SHOT_EVERY + _noise(units[0], 1, 0), 1.0) * SHOT_EVERY < SHOT_SECONDS:
			kick = 1.2
	elif type == "artillery":
		if units.any(func(id: int) -> bool: return _fires_at(id) != 0 and fposmod(_salvo(id), 1.0) * SALVO_EVERY < SHOT_SECONDS):
			kick = 2.0
	var ground: Vector2 = _ground(rect) + Vector2(kick * s * (1.0 if left else -1.0), 0)
	_draw_cell(cell, Rect2(ground - Vector2(CELL.x / 2.0, GROUND) * s, CELL * s), Color(1, 1, 1, alpha), left)
	if kick > 0.0:
		var flash: Vector2 = CELL / CELL.x * FLASH_SIZES[type] * s
		_draw_cell("burst", Rect2(_muzzle(rect, cell, left) - flash / 2.0, flash), Color(1, 1, 1, alpha))
