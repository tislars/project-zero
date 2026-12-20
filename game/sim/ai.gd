class_name Ai
extends RefCounted
## The computer's countries (ADR-021): they defend. Every few hours each idle division goes where it is
## needed most: a front province's need is its threat (enemy ground and enemy strength next door)
## shared by the divisions already there. The capital always keeps one division.

const EVERY_HOURS := 6
## A division moves only if the best province needs it clearly more than where it stands.
const STAY_RATIO := 0.8
const FRONT_THREAT := 1.0
## One full-strength infantry division of attack 4 adds 1 to a neighbour's threat.
const ATTACK_PER_THREAT := 4.0


static func run(state: GameState) -> void:
	for country: String in state.country_tags():
		if country != state.player and not state.is_defeated(country) and _at_war(state, country):
			_defend(state, country)


static func _at_war(state: GameState, country: String) -> bool:
	return state.country_tags().any(func(other: String) -> bool: return state.at_war(country, other))


static func _defend(state: GameState, country: String) -> void:
	var power: Dictionary = {}
	for data: Dictionary in state.units.values():
		if state.at_war(country, data["owner"]):
			power[data["province"]] = power.get(data["province"], 0.0) + state.unit_types[data["type"]]["attack"] * data["strength"] / 100.0 / ATTACK_PER_THREAT
	var threat: Dictionary = {}
	for province: int in state.provinces_controlled_by(country):
		var value := 0.0
		var front := false
		for other: int in state.neighbours(province):
			if state.at_war(country, state.controller_of(other)):
				front = true
				value += power.get(other, 0.0)
		threat[province] = value + (FRONT_THREAT if front else 0.0)
	var defenders: Dictionary = {}
	var idle: Array[int] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		var data: Dictionary = state.units[id]
		if data["owner"] != country:
			continue
		if data["route"].is_empty() and data["progress_km"] == 0.0 and not state.in_battle(id):
			idle.append(id)
		var heading: int = data["route"].back() if not data["route"].is_empty() else data["province"]
		defenders[heading] = defenders.get(heading, 0) + 1
	var capital: int = state.capitals.get(country, 0)
	var provinces: Array = threat.keys().filter(func(p: int) -> bool: return threat[p] > 0.0 or p == capital)
	provinces.sort()
	for id: int in idle:
		var here: int = state.units[id]["province"]
		defenders[here] -= 1  # weigh where it stands without itself
		var best: int = here
		var best_need: float = _need(threat, defenders, here, capital)
		for province: int in provinces:
			if _need(threat, defenders, province, capital) > best_need:
				best = province
				best_need = _need(threat, defenders, province, capital)
		if best != here and _need(threat, defenders, here, capital) < STAY_RATIO * best_need:
			# Defending only: no route through ground the country doesn't hold.
			var route: PackedInt32Array = state.route_for(id, best)
			if route.is_empty() or Array(route).any(func(p: int) -> bool: return state.controller_of(p) != country):
				best = here
			else:
				state.set_route(id, route)  # what MoveUnitCommand does, without routing twice
		else:
			best = here
		defenders[best] = defenders.get(best, 0) + 1


static func _need(threat: Dictionary, defenders: Dictionary, province: int, capital: int) -> float:
	if province == capital and defenders.get(province, 0) == 0:
		return INF
	return threat.get(province, 0.0) / (defenders.get(province, 0) + 1)
