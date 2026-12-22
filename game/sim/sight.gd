class_name Sight
extends RefCounted
## What one country sees of the divisions of others (ADR-039): all of them on ground it or an ally controls or fights
## over and those that fire at it, roughly how many next to that, and nothing further away. Allies share what they see. The map, the panels, the
## odds, the plans and the computer all ask here. Get it from GameState.sight, which keeps it until something moves.

enum {NONE, ROUGH, FULL}

## The sizes a country can tell apart next door, each as the most divisions it may be: a few (1 or 2), several (3 to 5)
## and many, of which there is no most.
const SIZES: Array[int] = [0, 2, 5, 8]

var _levels: Dictionary[int, int] = {}
## The divisions of others that it sees.
var _seen: Dictionary[int, bool] = {}
## Province -> the known divisions counted there.
var _divisions: Dictionary[int, Array] = {}
## Province -> how many it can't make out.
var _unknown: Dictionary[int, int] = {}
var _everything: bool


## Without a country, everything.
func _init(state: GameState, country: String) -> void:
	_everything = country.is_empty()
	var friends: Dictionary[String, bool] = {country: true}
	for tag: String in state.country_tags():
		if state.allied(country, tag):
			friends[tag] = true
	if not _everything:
		_look(state, friends)
	var fire: Dictionary[int, int] = state.gunfire()
	var ids: Array[int] = state.units.keys()
	ids.sort()
	for id: int in ids:
		var province: int = state.units[id]["province"]
		if _everything or friends.has(state.units[id]["owner"]) or level(state.ground_under(id)) == FULL or level(province) == FULL or level(fire.get(id, 0)) == FULL:
			_seen[id] = true
			_divisions.get_or_add(province, []).append(id)
		elif _levels.has(province):
			_unknown[province] = _unknown.get(province, 0) + 1
	for province: int in _unknown:
		for i: int in size(province):
			_divisions.get_or_add(province, []).append(-(province * SIZES[-1] + i))


## How well it sees each province.
func _look(state: GameState, friends: Dictionary[String, bool]) -> void:
	for province: int in state.battle_provinces():
		if friends.keys().any(state.fights.bind(province)):
			_levels[province] = FULL
	var ground: Dictionary[int, bool] = {}
	for tag: String in friends:
		for province: int in state.provinces_controlled_by(tag):
			ground[province] = true
	for data: Dictionary in state.units.values():
		if friends.has(data["owner"]):
			ground[data["province"]] = true
	for province: int in ground:
		_levels[province] = FULL
		for other: int in state.neighbours(province):
			_levels[other] = maxi(level(other), ROUGH)


func level(province: int) -> int:
	return FULL if _everything else _levels.get(province, NONE)


func sees(unit: int) -> bool:
	return _seen.has(unit)


## The divisions it knows to count in a province: those it sees in ID order, then one estimated division for each that
## there may be besides them (GameState.unit).
func divisions(province: int) -> Array:
	return _divisions.get(province, [])


## How many divisions there may be in a province besides those it sees, one of SIZES.
func size(province: int) -> int:
	for most: int in SIZES:
		if _unknown.get(province, 0) <= most:
			return most
	return SIZES[-1]


## The provinces with divisions it can't make out.
func rough_provinces() -> Array[int]:
	return _unknown.keys()


## An estimated division: full-strength infantry of whoever holds the province.
static func estimated(state: GameState, id: int) -> Dictionary:
	return {"id": id, "owner": state.controller_of(-id / SIZES[-1]), "type": GameState.UNKNOWN_TYPE, "strength": 100.0, "province": -id / SIZES[-1], "route": [], "by_plan": false, "shelling": 0}
