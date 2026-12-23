class_name Goals
extends RefCounted
## Puts objectives (ADR-049) into words: what to reach, and how it stands.

var _state: GameState
var _provinces: ProvinceIndex
## Gives a country's name for its tag.
var _country_name: Callable


func _init(state: GameState, provinces: ProvinceIndex, country_name: Callable) -> void:
	_state = state
	_provinces = provinces
	_country_name = country_name


## The player's objectives as {text, status, state}; empty when only beating every enemy wins.
func lines() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for goal: Dictionary in _state.objectives.get(_state.player, []):
		result.append({"text": text(goal), "status": status(goal), "state": goal["state"]})
	return result


func text(goal: Dictionary) -> String:
	var day: String = Hud.format_day(goal["hour"]) if goal.has("hour") else ""
	match goal["kind"]:
		"take":
			return "Take %s" % _list(goal, " or ")
		"hold":
			return "Hold %s on %s" % [_list(goal, " and "), day]
		"own":
			return "Hold at least %d provinces on %s" % [goal["count"], day]
		"lose":
			return ("Have no province in enemy hands on %s" % day) if goal["count"] == 0 else "Have no more than %d provinces in enemy hands on %s" % [goal["count"], day]
		"stands":
			return "Be independent on %s" % day if goal["country"] == _state.player else "Keep %s independent until %s" % [_country_name.call(goal["country"]), day]
		_:
			return "Take a province from a country that attacked you"


func status(goal: Dictionary) -> String:
	if goal["state"] != "open":
		return goal["state"].capitalize()
	var now: int = Objectives.count(_state, _state.player, goal)
	match goal["kind"]:
		"hold":
			return "%d of %d held" % [now, goal["places"].size()]
		"own":
			return "%d now" % now
		"lose":
			return "%d lost now" % now
		"stands":
			return "So far"
		_:
			return "Open"


func _list(goal: Dictionary, last: String) -> String:
	if goal.has("called"):
		return goal["called"]
	var names: Array = goal["places"].map(func(id: int) -> String: return _provinces.get_province(id)["name"])
	return names[0] if names.size() == 1 else ", ".join(names.slice(0, -1)) + last + names[-1]
