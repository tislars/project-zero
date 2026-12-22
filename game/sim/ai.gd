class_name Ai
extends RefCounted
## The computer's countries (ADR-021): they defend. Every few hours each idle division goes where it is
## needed most: a front province's need is its threat (enemy ground and enemy strength next door)
## shared by the divisions already there. The capital always keeps one division. Before that, divisions
## next to their own soil held or entered by the enemy counterattack it when the odds are strong; they never
## invade enemy soil. Once a day, after income, each country orders new divisions from its factories,
## nearest the front first, up to an army size set by the length of its front or the enemy divisions at it.

const EVERY_HOURS := 6
## A division moves only if the best province needs it clearly more than where it stands.
const STAY_RATIO := 0.8
const FRONT_THREAT := 1.0
## One full-strength infantry division of attack 4 adds 1 to a neighbour's threat.
const ATTACK_PER_THREAT := 4.0
## Army size each country builds up to: this many divisions per front province, plus one for the capital.
const DIVISIONS_PER_FRONT := 1.5
## …or half the enemy divisions on or next to its front, if that is more, so a short front isn't outbuilt.
const ENEMY_SHARE := 0.5
## Stock the AI never spends.
const RESERVE: Dictionary = {"manpower": 10.0, "steel": 5.0, "oil": 0.0}
## About one division in this many is armour, when there is oil for it.
const ARMOUR_SHARE := 4


static func run(state: GameState) -> void:
	for country: String in state.country_tags():
		if country != state.player and not state.is_defeated(country) and _at_war(state, country):
			_defend(state, country)
			if state.hour % 24 == 0:
				_produce(state, country)


static func _at_war(state: GameState, country: String) -> bool:
	return state.country_tags().any(func(other: String) -> bool: return state.at_war(country, other))


static func _defend(state: GameState, country: String) -> void:
	var enemies: Array = state.country_tags().filter(func(other: String) -> bool: return state.at_war(country, other))
	var standing: Dictionary = {}
	var mine: Array[int] = []
	var idle: Array[int] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		var data: Dictionary = state.units[id]
		if data["owner"] == country:
			mine.append(id)
			if state.is_idle(id):
				idle.append(id)
		elif enemies.has(data["owner"]):
			if not standing.has(data["province"]):
				standing[data["province"]] = []
			standing[data["province"]].append(id)
	var capital: int = state.capitals.get(country, 0)
	var defenders: Dictionary = headings(state, country)
	idle = _counterattack(state, country, idle, defenders, capital, standing)
	spread(state, country, idle, threat(state, country, enemies, mine), defenders, capital)


## How threatened each of these provinces, or all a country controls, is by these countries, at war or not: 0 away from their
## ground, else FRONT_THREAT plus the strength they have next door, against the divisions that hold the front.
static func threat(state: GameState, country: String, enemies: Array, holding: Array, provinces: Array = state.provinces_controlled_by(country)) -> Dictionary:
	var targets: Dictionary = state.opposition(holding)["targets"]
	var power: Dictionary = {}
	for data: Dictionary in state.units.values():
		if enemies.has(data["owner"]):
			power[data["province"]] = power.get(data["province"], 0.0) + state.attack_against(data["type"], targets) * data["strength"] / 100.0 / ATTACK_PER_THREAT
	var result: Dictionary = {}
	for province: int in provinces:
		var value := 0.0
		var front := false
		for other: int in state.neighbours(province):
			if enemies.has(state.controller_of(other)):
				front = true
				value += power.get(other, 0.0)
		result[province] = value + (FRONT_THREAT if front else 0.0)
	return result


## How many of a country's divisions stand in, or are on their way to, each province.
static func headings(state: GameState, country: String) -> Dictionary:
	var result: Dictionary = {}
	for data: Dictionary in state.units.values():
		if data["owner"] == country:
			var heading: int = data["route"].back() if not data["route"].is_empty() else data["province"]
			result[heading] = result.get(heading, 0) + 1
	return result


## Sends each idle division to the threatened province that needs it most, the nearest one if several do.
## A division that can't reach that province stays, which also keeps the border from moving about. Only the fronts of a
## country with allies skip it instead, as much of their stretch may be out of reach (ADR-037).
## With a capital, that province always keeps a division. Updates defenders, as from headings().
static func spread(state: GameState, country: String, idle: Array[int], threats: Dictionary, defenders: Dictionary, capital: int = 0, ground: GameState.Ground = GameState.Ground.OWN) -> void:
	var provinces: Array = threats.keys().filter(func(p: int) -> bool: return threats[p] > 0.0 or p == capital)
	provinces.sort()
	var cut_off: Dictionary = {}  # province -> those without a route from there
	for id: int in idle:
		var here: int = state.units[id]["province"]
		defenders[here] -= 1  # weigh where it stands without itself
		var unreachable: Array = cut_off.get_or_add(here, [])
		var best: int = _neediest(state, here, provinces, unreachable, threats, defenders, capital)
		while best != here:
			# Defending only: no route through enemy ground, and for the computer none abroad (ADR-037).
			var route: PackedInt32Array = state.route_for(id, best, ground)
			if not route.is_empty():
				state.set_route(id, route)  # what MoveUnitCommand does, but an order by hand leaves the front
				break
			if ground == GameState.Ground.OWN or not state.has_allies(country):
				best = here
			else:
				unreachable.append(best)
				best = _neediest(state, here, provinces, unreachable, threats, defenders, capital)
		defenders[best] = defenders.get(best, 0) + 1


## The province that needs a division from here most, the nearest one if several do; here unless another needs it clearly more.
static func _neediest(state: GameState, here: int, provinces: Array, unreachable: Array, threats: Dictionary, defenders: Dictionary, capital: int) -> int:
	var best: int = here
	var best_need: float = _need(threats, defenders, here, capital)
	for province: int in provinces:
		var need: float = _need(threats, defenders, province, capital)
		if not unreachable.has(province) and (need > best_need or (need == best_need and best != here and state.distance_km(here, province) < state.distance_km(here, best))):
			best = province
			best_need = need
	return best if _need(threats, defenders, here, capital) < STAY_RATIO * best_need else here


## Sends idle divisions against enemies on the country's own soil, occupied provinces first, and returns
## the divisions still idle. standing holds the enemy divisions per province.
static func _counterattack(state: GameState, country: String, idle: Array[int], defenders: Dictionary, capital: int, standing: Dictionary) -> Array[int]:
	var targets: Array[int] = []
	for province: int in state.provinces_owned_by(country):
		if standing.has(province) or state.at_war(country, state.controller_of(province)):
			targets.append(province)
	targets.sort_custom(func(a: int, b: int) -> bool:
		var a_held: bool = state.controller_of(a) != country
		var b_held: bool = state.controller_of(b) != country
		return a_held and not b_held or (a_held == b_held and a < b))
	var free: Array[int] = idle.duplicate()
	# Only divisions standing in the capital guard it; one on its way does not.
	var in_capital: int = state.units.values().filter(func(u: Dictionary) -> bool: return u["owner"] == country and u["province"] == capital and u["route"].is_empty()).size()
	for target: int in targets:
		_break_off_if_outmatched(state, country, target)
		var nearby: Array = free.filter(func(id: int) -> bool: return not state.is_artillery(id) and state.neighbours(state.units[id]["province"]).has(target))
		if nearby.is_empty():
			continue
		var against: Dictionary = state.opposition(standing.get(target, []))
		var powers: Dictionary = {}
		for id: int in nearby:
			powers[id] = state.attack_power(id, target, against)
		nearby.sort_custom(func(a: int, b: int) -> bool: return powers[a] > powers[b] or (powers[a] == powers[b] and a < b))
		var defending: Dictionary = Odds.standing(state, target, country)
		var attacking: Dictionary = Odds.allies(state, target, country)
		var group: Array[int] = []
		var from_capital := 0
		var strong := false
		for id: int in nearby:
			if state.units[id]["province"] == capital:
				if in_capital - from_capital <= 1:
					continue
				from_capital += 1
			group.append(id)
			attacking[id] = state.hours_to(id, target)
			strong = Odds.is_strong(Odds.forecast(state, target, attacking, defending))
			if strong:
				break
		if not strong:
			continue
		in_capital -= from_capital
		for id: int in group:
			defenders[state.units[id]["province"]] -= 1
			state.set_route(id, PackedInt32Array([state.units[id]["province"], target]))
			free.erase(id)
	return free


## Divisions fighting at the border of a target pull back when their odds have become poor.
static func _break_off_if_outmatched(state: GameState, country: String, target: int) -> void:
	var attackers: Array = state.units.keys().filter(func(id: int) -> bool:
		var u: Dictionary = state.units[id]
		return u["owner"] == country and state.attacking(id) and u["route"][0] == target)
	if attackers.is_empty() or not Odds.is_hopeless(state, target, country):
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


static func _need(threat: Dictionary, defenders: Dictionary, province: int, capital: int) -> float:
	if province == capital and defenders.get(province, 0) == 0:
		return INF
	return threat.get(province, 0.0) / (defenders.get(province, 0) + 1)
