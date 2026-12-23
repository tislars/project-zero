class_name Objectives
extends RefCounted
## What a player can win with besides beating every enemy (ADR-052): objectives from the scenario, for the countries that
## have them. Each is "open", "done" or "failed"; the last two are for good.
## Those with a date are judged on it, so what is lost can be taken back until then. "take" is done once it has happened.

## So many of them win the game.
const TO_WIN := 2


## A country's objectives from the scenario, as the state keeps them.
static func from_scenario(goals: Array) -> Array:
	return goals.map(func(goal: Dictionary) -> Dictionary:
		var result: Dictionary = goal.merged({"state": "open"})
		if goal.has("date"):
			result["hour"] = GameState.hour_of(Time.get_datetime_dict_from_datetime_string(goal["date"], false))
			result.erase("date")
		if goal["kind"] == "take_from_attacker":
			result["attackers"] = []
		return typed(result))


## JSON turns ints into floats; this turns them back.
static func typed(goal: Dictionary) -> Dictionary:
	for key: String in ["hour", "count"]:
		if goal.has(key):
			goal[key] = int(goal[key])
	if goal.has("places"):
		goal["places"] = goal["places"].map(func(id: Variant) -> int: return int(id))
	return goal


static func won(state: GameState, country: String) -> bool:
	return state.objectives.get(country, []).filter(func(goal: Dictionary) -> bool: return goal["state"] == "done").size() >= TO_WIN


## How far an objective is now: the places held or taken, the provinces owned or lost; for "stands" 1 while the country does.
static func count(state: GameState, country: String, goal: Dictionary) -> int:
	match goal["kind"]:
		"take", "hold":
			return goal["places"].filter(func(p: int) -> bool: return state.controller_of(p) == country).size()
		"own":
			return state.provinces_controlled_by(country).size()
		"lose":
			return state.homeland(country).filter(func(p: int) -> bool: return state.controller_of(p) != country).size()
		"stands":
			return int(not state.is_defeated(goal["country"]))
		_:
			var ground: Array = state.provinces_controlled_by(country).filter(func(p: int) -> bool: return goal["attackers"].has(state.owner_of(p)))
			for attacker: String in goal["attackers"]:
				for province: int in state.homeland(attacker):
					if state.controller_of(province) == country and not ground.has(province):
						ground.append(province)
			return ground.size()


## "open", "done" or "failed", as things stand.
static func verdict(state: GameState, country: String, goal: Dictionary) -> String:
	if goal["kind"] != "stands" and state.hour < goal.get("hour", 0):
		return "open"
	var now: int = count(state, country, goal)
	if not goal.has("hour"):
		return "done" if now > 0 else "open"
	if goal["kind"] == "stands" and now > 0 and state.hour < goal["hour"]:
		return "open"  # but a capitulation is judged at once: nobody comes back from it
	var reached: bool
	match goal["kind"]:
		"hold":
			reached = now == goal["places"].size()
		"own":
			reached = now >= goal["count"]
		"lose":
			reached = now <= goal["count"]
		_:
			reached = now > 0
	return "done" if reached else "failed"
