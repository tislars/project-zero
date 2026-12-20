class_name Ai
extends RefCounted
## The computer's countries (ADR-021): they defend. Every few hours each idle division goes where it is
## needed most: a front province's need is its threat (enemy ground and enemy strength next door)
## shared by the divisions already there. The capital always keeps one division. Before that, divisions
## next to their own soil held or entered by the enemy counterattack it when the odds are good; they never
## invade enemy soil. Once a day, after income, each country orders new divisions from its factories,
## nearest the front first, up to an army size set by the length of its front or the enemy divisions at it.

const EVERY_HOURS := 6
## A division moves only if the best province needs it clearly more than where it stands.
const STAY_RATIO := 0.8
const FRONT_THREAT := 1.0
## One full-strength infantry division of attack 4 adds 1 to a neighbour's threat.
const ATTACK_PER_THREAT := 4.0
## Attack only with this much more attack × strength than the enemy's defence × strength, dug in (ADR-018).
const ATTACK_ODDS := 1.5
## Army size each country builds up to: this many divisions per front province, plus one for the capital.
const DIVISIONS_PER_FRONT := 1.5
## …or half the enemy divisions on or next to its front, if that is more, so a short front isn't outbuilt.
const ENEMY_SHARE := 0.5
## Stock the AI never spends.
const RESERVE: Dictionary = {"manpower": 10.0, "steel": 5.0, "oil": 0.0}
## About one division in this many is armour, when there is oil for it.
const ARMOUR_SHARE := 4
## Attackers already fighting pull back when their odds drop below this.
const BREAK_OFF_ODDS := 1.0


static func run(state: GameState) -> void:
	for country: String in state.country_tags():
		if country != state.player and not state.is_defeated(country) and _at_war(state, country):
			_defend(state, country)
			if state.hour % 24 == 0:
				_produce(state, country)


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
	# Only divisions standing in the capital guard it; one on its way does not.
	var in_capital: int = state.units.values().filter(func(u: Dictionary) -> bool: return u["owner"] == country and u["province"] == capital and u["route"].is_empty()).size()
	for target: int in targets:
		var enemy: float = guard.get(target, 0.0)
		_break_off_if_outmatched(state, country, target, enemy)
		var nearby: Array = free.filter(func(id: int) -> bool: return state.neighbours(state.units[id]["province"]).has(target))
		nearby.sort_custom(func(a: int, b: int) -> bool: return _power(state, a) > _power(state, b) or (_power(state, a) == _power(state, b) and a < b))
		var group: Array[int] = []
		var power := 0.0
		var from_capital := 0
		for id: int in nearby:
			if power >= ATTACK_ODDS * enemy and not group.is_empty():
				break
			if state.units[id]["province"] == capital:
				if in_capital - from_capital <= 1:
					continue
				from_capital += 1
			group.append(id)
			power += _power(state, id)
		if group.is_empty() or power < ATTACK_ODDS * enemy:
			continue
		in_capital -= from_capital
		for id: int in group:
			defenders[state.units[id]["province"]] -= 1
			state.set_route(id, PackedInt32Array([state.units[id]["province"], target]))
			free.erase(id)
	return free


## Divisions fighting at the border of a target pull back when the enemy has grown stronger than them.
static func _break_off_if_outmatched(state: GameState, country: String, target: int, enemy: float) -> void:
	var attackers: Array = state.units.keys().filter(func(id: int) -> bool:
		var u: Dictionary = state.units[id]
		return u["owner"] == country and state.attacking(id) and u["route"][0] == target)
	if attackers.is_empty():
		return
	var power: float = attackers.reduce(func(sum: float, id: int) -> float: return sum + _power(state, id), 0.0)
	if power >= BREAK_OFF_ODDS * enemy:
		return
	attackers.sort()
	for id: int in attackers:
		state.set_route(id, PackedInt32Array([state.units[id]["province"]]))


static func _produce(state: GameState, country: String) -> void:
	var front: Array[int] = state.provinces_controlled_by(country).filter(func(p: int) -> bool:
		return state.neighbours(p).any(func(n: int) -> bool: return state.at_war(country, state.controller_of(n))))
	var factories: Array[int] = state.provinces_owned_by(country).filter(func(p: int) -> bool:
		return state.is_factory(p) and state.controller_of(p) == country)
	if factories.is_empty():
		return
	var near: Dictionary = {}
	for factory: int in factories:
		near[factory] = front.has(factory) or state.neighbours(factory).any(func(n: int) -> bool: return front.has(n))
	var army := 0
	var armour := 0
	var border: Dictionary = {}
	for province: int in front:
		border[province] = true
		for n: int in state.neighbours(province):
			border[n] = true
	var enemies := 0
	for data: Dictionary in state.units.values():
		if data["owner"] == country:
			army += 1
			armour += 1 if data["type"] == "armour" else 0
		elif border.has(data["province"]) and state.at_war(country, data["owner"]):
			enemies += 1
	var target: int = maxi(floori(DIVISIONS_PER_FRONT * front.size()), ceili(ENEMY_SHARE * enemies)) + 1
	for factory: int in factories:
		for order: Dictionary in state.queue(factory):
			army += 1
			armour += 1 if order["type"] == "armour" else 0
	while army < target:
		var unit_type: String = "armour" if armour * ARMOUR_SHARE < army + 1 and _affordable(state, country, "armour") else "infantry"
		if not _affordable(state, country, unit_type):
			return
		factories.sort_custom(func(a: int, b: int) -> bool:
			if near[a] != near[b]:
				return near[a]
			if state.queue(a).size() != state.queue(b).size():
				return state.queue(a).size() < state.queue(b).size()
			return a < b)
		if not BuildUnitCommand.new(country, factories[0], unit_type).apply(state):
			return
		army += 1
		armour += 1 if unit_type == "armour" else 0


static func _affordable(state: GameState, country: String, unit_type: String) -> bool:
	var cost: Dictionary = state.unit_types[unit_type]["cost"]
	var stock: Dictionary = state.stockpile(country)
	return RESERVE.keys().all(func(r: String) -> bool: return stock[r] - cost.get(r, 0.0) >= RESERVE[r])


static func _power(state: GameState, unit: int) -> float:
	return state.unit_types[state.units[unit]["type"]]["attack"] * state.units[unit]["strength"] / 100.0


static func _need(threat: Dictionary, defenders: Dictionary, province: int, capital: int) -> float:
	if province == capital and defenders.get(province, 0) == 0:
		return INF
	return threat.get(province, 0.0) / (defenders.get(province, 0) + 1)
