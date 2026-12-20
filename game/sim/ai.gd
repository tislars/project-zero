class_name Ai
extends RefCounted
## The computer's countries (ADR-021): they defend. Every few hours each idle division goes where it is
## needed most: a front province's need is its threat (enemy ground and enemy strength next door)
## shared by the divisions already there. The capital always keeps one division. Before that, divisions
## next to their own soil held or entered by the enemy counterattack it when the odds are good; they never
## invade enemy soil.

const EVERY_HOURS := 6
## A division moves only if the best province needs it clearly more than where it stands.
const STAY_RATIO := 0.8
const FRONT_THREAT := 1.0
## One full-strength infantry division of attack 4 adds 1 to a neighbour's threat.
const ATTACK_PER_THREAT := 4.0
## Attack only with this much more attack × strength than the enemy's defence × strength, dug in (ADR-018).
const ATTACK_ODDS := 1.5


static func run(state: GameState) -> void:
	for country: String in state.country_tags():
		if country != state.player and not state.is_defeated(country) and _at_war(state, country):
			_defend(state, country)


static func _at_war(state: GameState, country: String) -> bool:
	return state.country_tags().any(func(other: String) -> bool: return state.at_war(country, other))


static func _defend(state: GameState, country: String) -> void:
	var power: Dictionary = {}
	var guard: Dictionary = {}
	for data: Dictionary in state.units.values():
		if state.at_war(country, data["owner"]):
			var stats: Dictionary = state.unit_types[data["type"]]
			power[data["province"]] = power.get(data["province"], 0.0) + stats["attack"] * data["strength"] / 100.0 / ATTACK_PER_THREAT
			guard[data["province"]] = guard.get(data["province"], 0.0) + stats["defence"] * data["strength"] / 100.0 * GameState.DEFENDER_BONUS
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
	idle = _counterattack(state, country, idle, defenders, capital, guard)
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


## Sends idle divisions against enemies on the country's own soil, occupied provinces first, and returns
## the divisions still idle. guard is the enemy's dug-in defence × strength per province.
static func _counterattack(state: GameState, country: String, idle: Array[int], defenders: Dictionary, capital: int, guard: Dictionary) -> Array[int]:
	var targets: Array[int] = []
	for province: int in state.provinces_owned_by(country):
		if guard.has(province) or state.at_war(country, state.controller_of(province)):
			targets.append(province)
	targets.sort_custom(func(a: int, b: int) -> bool:
		var a_held: bool = state.controller_of(a) != country
		var b_held: bool = state.controller_of(b) != country
		return a_held and not b_held or (a_held == b_held and a < b))
	var free: Array[int] = idle.duplicate()
	for target: int in targets:
		var enemy: float = guard.get(target, 0.0)
		var nearby: Array = free.filter(func(id: int) -> bool:
			var here: int = state.units[id]["province"]
			return state.neighbours(here).has(target) and not (here == capital and defenders.get(here, 0) <= 1))
		nearby.sort_custom(func(a: int, b: int) -> bool: return _power(state, a) > _power(state, b) or (_power(state, a) == _power(state, b) and a < b))
		var group: Array[int] = []
		var power := 0.0
		for id: int in nearby:
			if power >= ATTACK_ODDS * enemy and not group.is_empty():
				break
			if state.units[id]["province"] == capital and defenders.get(capital, 0) - group.filter(func(g: int) -> bool: return state.units[g]["province"] == capital).size() <= 1:
				continue
			group.append(id)
			power += _power(state, id)
		if group.is_empty() or power < ATTACK_ODDS * enemy:
			continue
		for id: int in group:
			defenders[state.units[id]["province"]] -= 1
			state.set_route(id, PackedInt32Array([state.units[id]["province"], target]))
			free.erase(id)
	return free


static func _power(state: GameState, unit: int) -> float:
	return state.unit_types[state.units[unit]["type"]]["attack"] * state.units[unit]["strength"] / 100.0


static func _need(threat: Dictionary, defenders: Dictionary, province: int, capital: int) -> float:
	if province == capital and defenders.get(province, 0) == 0:
		return INF
	return threat.get(province, 0.0) / (defenders.get(province, 0) + 1)
