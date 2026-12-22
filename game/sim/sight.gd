class_name Sight
extends RefCounted
## What one country sees of the divisions of others (ADR-039): all of them on ground it controls, fights over or has
## shelled this hour, and those that shell it; roughly how many next to that, and nothing further away. Allies share what
## they see. The map, the panels, the odds, the plans and the computer all ask here. Get it from GameState.sight, which
## keeps it until something moves.

enum {NONE, ROUGH, FULL}

## The sizes a country can tell apart next door, each as the most divisions it may be: a few (1 or 2), several (3 to 5)
## and many, of which there is no most.
const SIZES: Array[int] = [0, 2, 5, 8]

## The country and its allies; empty for a view of everything.
var friends: Array
var _levels: Dictionary[int, int] = {}
## The divisions of others that it sees.
var _seen: Dictionary[int, bool] = {}
## Province -> the known divisions counted there.
var _divisions: Dictionary[int, Array] = {}
## Province -> how many it can't make out.
var _unknown: Dictionary[int, int] = {}
var _everything: bool


func _init(state: GameState, p_friends: Array) -> void:
	friends = p_friends
	_everything = friends.is_empty()
	if not _everything:
		_look(state)
	var ids: Array[int] = state.units.keys()
	ids.sort()
	for id: int in ids:
		var data: Dictionary = state.units[id]
		var province: int = data["province"]
		if state.scouting(id):
			if level(province) == FULL or friends.has(data["owner"]):
				_seen[id] = true
			continue
		if level(province) == FULL or friends.has(data["owner"]) or data["progress_km"] != 0.0 and level(state.ground_under(id)) == FULL \
				or data["shelling"] != 0 and level(state.shells(id)) == FULL:
			_seen[id] = true
			_divisions.get_or_add(province, []).append(id)
		elif _levels.has(province):
			_unknown[province] = _unknown.get(province, 0) + 1
	for province: int in _unknown:
		for i: int in size(province):
			_divisions.get_or_add(province, []).append(-(province * SIZES[-1] + i))


## How well it sees each province.
func _look(state: GameState) -> void:
	for province: int in state.battle_provinces():
		if friends.any(state.fights.bind(province)):
			_levels[province] = FULL
	var ground: Dictionary[int, bool] = {}
	for province: int in state.provinces_controlled_by_any(friends):
		ground[province] = true
	for id: int in state.units:
		var data: Dictionary = state.units[id]
		if friends.has(data["owner"]):
			ground[data["province"]] = true
			if data["fired_at"] != 0 and data["fired_at"] == state.shells(id):
				_levels[state.shells(id)] = FULL
	for province: int in ground:
		_levels[province] = FULL
	for province: int in ground:
		for other: int in state.neighbours(province):
			if not _levels.has(other):
				_levels[other] = ROUGH


func level(province: int) -> int:
	return FULL if _everything else _levels.get(province, NONE)


func sees(unit: int) -> bool:
	return _seen.has(unit)


## The divisions it knows to count in a province, without scouts on enemy ground (ADR-041): those it sees in ID order, then one estimated division for each that
## there may be besides them (GameState.unit).
func divisions(province: int) -> Array:
	return _divisions.get(province, [])


## The provinces with divisions it knows of.
func provinces() -> Array[int]:
	return _divisions.keys()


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
