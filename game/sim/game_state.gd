class_name GameState
extends RefCounted
## The whole game that changes while playing: who owns and controls each province, the countries, the
## units, the time and the RNG seed. Map data (provinces.json) stays outside and is passed in on load.
## Every change goes out as one `events` signal with a list of event dictionaries (ADR-016).

signal events(list: Array[Dictionary])

const SAVE_VERSION := 1
## 1939-09-01 00:00 UTC; game hour 0.
const START_UNIX := -957312000

var hour: int = 0
var rng_seed: int = 0
var next_unit_id: int = 1
var units: Dictionary[int, Dictionary] = {}
var _countries: Array[String] = []
var _owner: Dictionary[int, String] = {}
var _controller: Dictionary[int, String] = {}
## While a tick runs, changes collect here and go out as one list at its end.
var _tick_events: Array[Dictionary] = []
var _ticking := false


static func create(provinces: ProvinceIndex, country_tags: Array[String], p_seed: int = 0) -> GameState:
	var state := GameState.new()
	state._countries = country_tags.duplicate()
	state.rng_seed = p_seed
	for id: int in provinces.ids():
		var tag: String = provinces.get_province(id)["country_1939"]
		state._owner[id] = tag
		state._controller[id] = tag
	return state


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
	# The rules that act on a tick (units marching, #59) run here and report through _report().
	_ticking = false
	var happened: Array[Dictionary] = _tick_events
	_tick_events = []
	events.emit(happened)
	return happened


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
	state.hour = int(data["hour"])
	state.rng_seed = int(data["rng_seed"])
	state.next_unit_id = int(data["next_unit_id"])
	state._countries.assign(data["countries"])
	for key: Variant in data["owner"]:
		state._owner[int(key)] = data["owner"][key]
	for key: Variant in data["controller"]:
		state._controller[int(key)] = data["controller"][key]
	for key: Variant in data["units"]:
		state.units[int(key)] = data["units"][key]
	assert(state._owner.size() == provinces.size(), "save does not match the map")
	return state
