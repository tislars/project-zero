class_name GameState
extends RefCounted
## The whole game that changes while playing: who owns and controls each province, the countries, the
## units, the time and the RNG seed. Map data (provinces.json) stays outside and is passed in on load.
## Every change goes out as one `events` signal with a list of event dictionaries (ADR-016).

signal events(list: Array[Dictionary])

const SAVE_VERSION := 4
const UNITS_PATH := "res://data/units.json"
## ADR-018: a unit recovers 1 strength per 6 hours on ground its country controls.
const RECOVERY_PER_HOUR := 1.0 / 6.0

static var _type_cache: Dictionary = {}
## 1939-09-01 00:00 UTC; game hour 0.
const START_UNIX := -957312000

var hour: int = 0
var rng_seed: int = 0
var next_unit_id: int = 1
## The country the player commands (ADR-020); empty before one is chosen.
var player: String = ""
## Unit ID -> {id, owner, type, strength (0–100), province, route (provinces still to enter),
## progress_km along the leg to route[0]}.
var units: Dictionary[int, Dictionary] = {}
var router: Router
## Unit type -> speed_km_day, attack, defence, cost, build_days (data/units.yaml).
var unit_types: Dictionary = {}
var _km_per_hour: Dictionary[String, float] = {}
var _provinces: ProvinceIndex
var _countries: Array[String] = []
var _owner: Dictionary[int, String] = {}
var _controller: Dictionary[int, String] = {}
## Pairs of countries at war, keyed by _war_key.
var _wars: Dictionary[String, bool] = {}
## While a tick runs, changes collect here and go out as one list at its end.
var _tick_events: Array[Dictionary] = []
var _ticking := false


static func create(provinces: ProvinceIndex, country_tags: Array[String], p_seed: int = 0) -> GameState:
	var state := GameState.new()
	state._use_map(provinces)
	state._countries = country_tags.duplicate()
	state.rng_seed = p_seed
	for id: int in provinces.ids():
		var tag: String = provinces.get_province(id)["country_1939"]
		state._owner[id] = tag
		state._controller[id] = tag
	return state


func _use_map(provinces: ProvinceIndex) -> void:
	_provinces = provinces
	router = Router.new(provinces)
	if _type_cache.is_empty():
		_type_cache = JSON.parse_string(FileAccess.get_file_as_string(UNITS_PATH))
	unit_types = _type_cache
	for unit_type: String in unit_types:
		_km_per_hour[unit_type] = unit_types[unit_type]["speed_km_day"] / 24.0


func has_province(province: int) -> bool:
	return _owner.has(province)


func has_country(tag: String) -> bool:
	return tag in _countries


func owner_of(province: int) -> String:
	return _owner.get(province, "")


func controller_of(province: int) -> String:
	return _controller.get(province, "")


func set_owner(province: int, tag: String) -> void:
	if _owner.get(province) != tag:
		_owner[province] = tag
		_report({"type": "owner_changed", "province": province})


func set_controller(province: int, tag: String) -> void:
	if _controller.get(province) != tag:
		_controller[province] = tag
		_report({"type": "controller_changed", "province": province})


## Advances one game hour and returns (and emits) what changed.
func tick() -> Array[Dictionary]:
	_ticking = true
	hour += 1
	_tick_events = [{"type": "time_changed", "hour": hour}]
	_march()
	_recover()
	_ticking = false
	var happened: Array[Dictionary] = _tick_events
	_tick_events = []
	events.emit(happened)
	return happened


## A country's units may enter provinces it controls and provinces of countries it is at war with.
func can_enter(country: String, province: int) -> bool:
	var controller: String = _controller[province]
	return controller == country or at_war(country, controller)


## The route a unit would take to a province, around ground it may not enter; empty if there is none.
func route_for(unit: int, destination: int) -> PackedInt32Array:
	var start: int = route_start(unit)
	var country: String = units[unit]["owner"]
	if not has_province(destination) or not can_enter(country, destination):
		return PackedInt32Array()
	var closed := PackedInt32Array()
	for province: int in _controller:
		if province != start and not can_enter(country, province):
			closed.append(province)
	return router.route(start, destination, closed)


func at_war(a: String, b: String) -> bool:
	return _wars.has(_war_key(a, b))


func declare_war(attacker: String, target: String) -> void:
	_wars[_war_key(attacker, target)] = true
	_report({"type": "war_declared", "attacker": attacker, "target": target})


static func _war_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


func add_unit(owner_tag: String, province: int, unit_type: String = "infantry") -> int:
	var id: int = next_unit_id
	next_unit_id += 1
	units[id] = {"id": id, "owner": owner_tag, "type": unit_type, "strength": 100.0, "province": province, "route": [], "progress_km": 0.0}
	_report({"type": "unit_spawned", "unit": id})
	return id


## Where a new order starts from: the province a marching unit is heading to (it finishes the leg it is
## on, ADR-017), else the province it stands in.
func route_start(unit: int) -> int:
	var data: Dictionary = units[unit]
	return data["route"][0] if data["progress_km"] > 0.0 else data["province"]


## Sends a unit along a route that starts at route_start(unit).
func set_route(unit: int, route: PackedInt32Array) -> void:
	var data: Dictionary = units[unit]
	var legs: Array = Array(route)
	if data["progress_km"] == 0.0:
		legs = legs.slice(1)
	data["route"] = legs
	_report({"type": "unit_ordered", "unit": unit})


func km_per_hour(unit: int) -> float:
	return _km_per_hour[units[unit]["type"]]


## How far a marching unit is along its current leg, 0 to 1, extra_hours from now; 0 for a unit that stands.
func leg_fraction(unit: int, extra_hours: float = 0.0) -> float:
	var data: Dictionary = units[unit]
	if data["route"].is_empty():
		return 0.0
	var leg: float = _leg_km(data["province"], data["route"][0])
	return clampf((data["progress_km"] + km_per_hour(unit) * extra_hours) / leg, 0.0, 1.0) if leg > 0.0 else 1.0


func eta_hours(unit: int) -> int:
	var data: Dictionary = units[unit]
	if data["route"].is_empty():
		return 0
	var path := PackedInt32Array([data["province"]] + data["route"])
	return ceili((router.route_km(path) - data["progress_km"]) / km_per_hour(unit) - 0.000001)


func _leg_km(from: int, to: int) -> float:
	return (_provinces.get_province(from)["position_km"] as Vector2).distance_to(_provinces.get_province(to)["position_km"])


func _march() -> void:
	var ids: Array[int] = units.keys()
	ids.sort()
	for id: int in ids:
		var data: Dictionary = units[id]
		if data["route"].is_empty():
			continue
		data["progress_km"] += km_per_hour(id)
		while not data["route"].is_empty() and data["progress_km"] >= _leg_km(data["province"], data["route"][0]):
			data["progress_km"] -= _leg_km(data["province"], data["route"][0])
			data["province"] = data["route"].pop_front()
			_report({"type": "unit_moved", "unit": id, "province": data["province"]})
		if data["route"].is_empty():
			data["progress_km"] = 0.0
			_report({"type": "unit_arrived", "unit": id})


func _recover() -> void:
	for data: Dictionary in units.values():
		if data["strength"] < 100.0 and _controller[data["province"]] == data["owner"]:
			data["strength"] = minf(100.0, data["strength"] + RECOVERY_PER_HOUR)


func _report(event: Dictionary) -> void:
	if _ticking:
		_tick_events.append(event)
	else:
		events.emit([event] as Array[Dictionary])


## Calendar date of a game hour: year, month, day and hour.
static func date_of(game_hour: int) -> Dictionary:
	var date: Dictionary = Time.get_datetime_dict_from_unix_time(START_UNIX + game_hour * 3600)
	return {"year": date["year"], "month": date["month"], "day": date["day"], "hour": date["hour"]}


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"hour": hour,
		"rng_seed": rng_seed,
		"next_unit_id": next_unit_id,
		"countries": _countries.duplicate(),
		"owner": _owner.duplicate(),
		"controller": _controller.duplicate(),
		"units": units.duplicate(true),
		"wars": _wars.keys(),
		"player": player,
	}


## Full precision, so floats such as march progress come back exactly.
func to_json() -> String:
	return JSON.stringify(to_dict(), "", true, true)


static func from_json(text: String, provinces: ProvinceIndex) -> GameState:
	return from_dict(JSON.parse_string(text), provinces)


## JSON turns ints into floats and int keys into strings; this turns them back.
static func from_dict(data: Dictionary, provinces: ProvinceIndex) -> GameState:
	assert(int(data["version"]) == SAVE_VERSION, "unknown save version")
	var state := GameState.new()
	state._use_map(provinces)
	state.hour = int(data["hour"])
	state.rng_seed = int(data["rng_seed"])
	state.next_unit_id = int(data["next_unit_id"])
	state._countries.assign(data["countries"])
	for key: Variant in data["owner"]:
		state._owner[int(key)] = data["owner"][key]
	for key: Variant in data["controller"]:
		state._controller[int(key)] = data["controller"][key]
	for key: Variant in data["units"]:
		var unit: Dictionary = data["units"][key]
		unit["id"] = int(unit["id"])
		unit["province"] = int(unit["province"])
		unit["route"] = unit["route"].map(func(p: float) -> int: return int(p))
		unit["progress_km"] = float(unit["progress_km"])
		unit["strength"] = float(unit["strength"])
		state.units[int(key)] = unit
	state.player = data["player"]
	for key: Variant in data["wars"]:
		state._wars[key] = true
	assert(state._owner.size() == provinces.size(), "save does not match the map")
	return state
