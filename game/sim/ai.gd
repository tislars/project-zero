class_name Ai
extends RefCounted
## The computer's countries (ADR-021): they defend. Every few hours each idle division goes where it is
## needed most: a front province's need is its threat (enemy ground and enemy strength next door)
## shared by the divisions already there. The capital always keeps one division. Before that, divisions
## next to their own soil held or entered by the enemy counterattack it when the odds are strong. Of enemy soil a country
## takes one province at most, a weak spot at its border (ADR-050); more is for the armies of one with a war aim (Offensive). Once a day, after income, each
## country orders new divisions from its factories, nearest the front first, up to an army size set by the length of its front or the enemy divisions at it.
## Anti-tank guns go where the enemy's armour is, and artillery shells the enemy from a front province that another
## division holds (ADR-038). Its armoured cars hunt enemy ones and look for armour (ADR-041).

const EVERY_HOURS := 6
## A division moves only if the best province needs it clearly more than where it stands.
const STAY_RATIO := 0.8
const FRONT_THREAT := 1.0
## The hour of the day in which a country looks for a weak spot: not that of the building, so no run gets both.
const WEAK_SPOT_HOUR := 12
## One full-strength infantry division of attack 4 adds 1 to a neighbour's threat.
const ATTACK_PER_THREAT := 4.0
## Army size each country builds up to: this many divisions per front province, plus one for the capital.
const DIVISIONS_PER_FRONT := 1.5
## …or half the enemy divisions on or next to its front, if that is more, so a short front isn't outbuilt.
const ENEMY_SHARE := 0.5
## In peace, a country that expects war builds up to this share of what it can keep (ADR-048).
const PEACE_SHARE := 0.5
## Stock the AI never spends.
const RESERVE: Dictionary = {"manpower": 10.0, "steel": 5.0, "oil": 0.0}
## One division in this many is anti-tank, if at least one in this many of the enemies it sees at the front is armoured, and one
## of SPECIAL.
const MIX := 4
const SPECIAL: Array[String] = ["armour", "motorised", "artillery"]
## The AI saves up for a type only if it earns the price within this many days.
const SAVING_DAYS := 10
## Guns that shell another target turn to guns that shell them only when those are this far above the limit. A gun recovers
## 1 strength between two runs, so that is once in 30 hours at most.
const FIRE_BACK_MARGIN := 5.0


static func run(state: GameState) -> void:
	for country: String in state.country_tags():
		if country == state.player or state.is_defeated(country):
			continue
		var at_war: bool = _at_war(state, country)
		if at_war:
			_defend(state, country)
		if state.hour % 24 == 0 and (at_war or _expects_war(state, country)):
			_produce(state, country, at_war)


static func _at_war(state: GameState, country: String) -> bool:
	return state.country_tags().any(func(other: String) -> bool: return state.at_war(country, other))


## Whether a country has a war aim, or is one of a country that still stands (ADR-048).
static func _expects_war(state: GameState, country: String) -> bool:
	return state.aims.get(country, []).any(func(aim: Dictionary) -> bool: return not Offensive.left(state, country, aim).is_empty()) or state.aims.keys().any(func(tag: String) -> bool:
		return not state.is_defeated(tag) and state.aims[tag].any(func(aim: Dictionary) -> bool: return aim["against"].has(country)))


static func _enemies(state: GameState, country: String) -> Array:
	return state.country_tags().filter(func(other: String) -> bool: return state.at_war(country, other))


## Province -> the divisions of these enemies that a country knows of (Sight) in and next to some ground. All the AI knows
## of the enemy outside a battle comes from here.
static func seen(state: GameState, country: String, enemies: Array, ground: Array) -> Dictionary:
	var near: Dictionary = {}
	for province: int in ground:
		near[province] = true
		for other: int in state.neighbours(province):
			near[other] = true
	var result: Dictionary = {}
	var sight: Sight = state.sight(country)
	for province: int in sight.provinces():
		if near.has(province):
			var there: Array = sight.divisions(province).filter(func(id: int) -> bool: return enemies.has(state.unit(id)["owner"]))
			if not there.is_empty():
				result[province] = there
	return result


static func _defend(state: GameState, country: String) -> void:
	var mine: Array[int] = []
	var guns: Array[int] = []
	var others: Array[int] = []
	var scouts: Array[int] = []
	var in_army: Dictionary = {}  # those attack (Offensive), but hold the province where they are
	for army: int in Offensive.armies_of(state, country):
		for id: int in state.armies[army]["units"]:
			in_army[id] = true
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		if state.units[id]["owner"] == country:
			mine.append(id)
			if in_army.has(id) and not state.holds_ground(id):
				continue
			(guns if state.is_artillery(id) else others if state.holds_ground(id) else scouts).append(id)
	var enemies: Array = _enemies(state, country)
	var ground: Array[int] = state.provinces_controlled_by(country)
	var standing: Dictionary = seen(state, country, enemies, ground)
	var threats: Dictionary = threat(state, country, enemies, mine, ground, standing)
	var capital: int = state.capitals.get(country, 0)
	var idle: Array[int] = others.filter(func(id: int) -> bool: return state.is_idle(id) and not in_army.has(id))
	for province: int in headings(state, country, guns):
		var with_guns: Array = idle.filter(func(id: int) -> bool: return state.units[id]["province"] == province)
		if threats.get(province, 0.0) > 0.0 and not with_guns.is_empty():
			idle.erase(with_guns.back())  # guns are never alone at the front
	# One that is still on its way doesn't guard the capital.
	idle.erase(idle.reduce(func(guard: int, id: int) -> int: return id if state.units[id]["province"] == capital else guard, 0))
	var defenders: Dictionary = headings(state, country, others)
	idle = _counterattack(state, country, idle, defenders, capital, standing)
	if not state.is_attacker(country):
		idle = _take_weak_spot(state, country, idle, others, threats, defenders, enemies)
	idle = _stop_armour(state, country, idle, others, threats, defenders, standing)
	spread(state, country, idle, threats, defenders, capital)
	_scout(state, country, scouts)
	_place_guns(state, country, guns, others, threats, capital)
	_shell(state, country, guns, standing, state.opposition(mine)["targets"])


## Sends the idle anti-tank divisions to the front provinces with the most enemy armour next door, and returns the
## divisions still to be placed: all of them if there is no armour.
static func _stop_armour(state: GameState, country: String, idle: Array[int], others: Array[int], threats: Dictionary, defenders: Dictionary, standing: Dictionary) -> Array[int]:
	var tanks: Dictionary = {}
	for province: int in standing:
		tanks[province] = standing[province].filter(_is_armoured.bind(state)).size()
	if tanks.values().max() in [null, 0]:
		return idle
	var armour: Dictionary = {}
	for province: int in threats:
		for other: int in state.neighbours(province):
			if tanks.get(other, 0) > 0:
				armour[province] = armour.get(province, 0.0) + tanks[other]
	var is_anti_tank: Callable = func(id: int) -> bool: return state.units[id]["type"] == "anti_tank"
	var sent: Array[int] = []
	if not armour.is_empty():
		sent = idle.filter(is_anti_tank)
	for id: int in sent:
		defenders[state.units[id]["province"]] -= 1
	spread(state, country, sent, armour, headings(state, country, others.filter(is_anti_tank)))
	var placed: Dictionary = headings(state, country, sent)
	for province: int in placed:
		defenders[province] = defenders.get(province, 0) + placed[province]
	return idle.filter(func(id: int) -> bool: return not sent.has(id))


## Scouts are no reason to bring up guns: they never attack.
static func _is_armoured(unit: int, state: GameState) -> bool:
	var stats: Dictionary = state.unit_types[state.unit(unit)["type"]]
	return stats["target"] == "armoured" and not stats.get("scouts", false)


## Scouts go where enemy scouts are on the country's own ground, as they double the chance to catch those. Else they look
## for armour in the enemy province next door with the most divisions they can't make out, stay where they find it, and
## move on where they don't. They set out only when they can be caught twice, and go home before the catch that ends them.
static func _scout(state: GameState, country: String, scouts: Array[int]) -> void:
	if scouts.is_empty():
		return
	var sight: Sight = state.sight(country)
	var hunted: Array = state.units.keys().filter(func(id: int) -> bool: return state.scouting(id) and state.controller_of(state.units[id]["province"]) == country and state.at_war(country, state.units[id]["owner"])) \
		.map(func(id: int) -> int: return state.units[id]["province"])
	var unknown: Array = sight.rough_provinces().filter(func(p: int) -> bool: return state.at_war(country, state.controller_of(p)) and state.neighbours(p).any(func(n: int) -> bool: return state.controller_of(n) == country))
	for id: int in scouts.filter(state.is_idle):
		var here: int = state.units[id]["province"]
		var away: bool = state.scouting(id)
		var worn: bool = state.units[id]["strength"] <= GameState.CAUGHT_LOSS * (1.0 if away else 2.0)
		if hunted.has(here) or away and not worn and sight.divisions(here).any(_is_armoured.bind(state)):
			continue
		var targets: Array = hunted if not hunted.is_empty() else [] if worn else unknown
		if targets.is_empty() and worn and away:
			targets = [state.way_back(id)]
		var rank: Callable = func(p: int) -> Array: return [-sight.size(p), state.distance_km(here, p), p]
		targets.sort_custom(func(a: int, b: int) -> bool: return rank.call(a) < rank.call(b))
		for target: int in targets:
			if MoveUnitCommand.new(id, target).apply(state):
				break


## Artillery goes to the threatened provinces where another division stands, and stays while it has something to shell
## and isn't alone. Without such a province it goes to the capital.
static func _place_guns(state: GameState, country: String, guns: Array[int], others: Array[int], threats: Dictionary, capital: int) -> void:
	var held: Dictionary = {}
	for id: int in others:
		var here: int = state.units[id]["province"]
		if state.units[id]["route"].is_empty() and threats.get(here, 0.0) > 0.0:
			held[here] = threats[here]
	var free: Array[int] = guns.filter(func(id: int) -> bool:
		return state.is_idle(id) or state.shells(id) != 0 and not held.has(state.units[id]["province"]))
	spread(state, country, free, {capital: 1.0} if held.is_empty() else held, headings(state, country, guns))


## Artillery shells the strongest enemy next door, and changes its target only for one that is clearly stronger. When enemy
## guns shell it, it fires back at those (GameState.gunfire) until they are worn down.
static func _shell(state: GameState, country: String, guns: Array[int], standing: Dictionary, targets: Dictionary) -> void:
	for id: int in guns:
		var now: int = state.shells(id)
		if now == 0 and not state.is_idle(id):
			continue
		var here: int = state.units[id]["province"]
		var power: Dictionary = {}
		var worn_down: float = GameState.SHELLING_LIMIT + (1.0 if now == 0 else FIRE_BACK_MARGIN)
		for province: int in state.neighbours(here):
			if standing.has(province) and state.can_enter(country, province):
				power[province] = _power(state, standing[province], targets)
		# It would fire back at the province of the first of them only.
		var firing: Array = state.guns_on(here).filter(func(gun: int) -> bool: return state.at_war(country, state.units[gun]["owner"]))
		if firing.any(func(gun: int) -> bool: return state.units[gun]["province"] == state.units[firing[0]]["province"] and state.units[gun]["strength"] >= worn_down):
			if now != 0:
				state.set_route(id, PackedInt32Array([here]))
			continue
		var strongest: Array = power.keys()
		strongest.sort_custom(func(a: int, b: int) -> bool: return power[a] > power[b] or (power[a] == power[b] and a < b))
		if not strongest.is_empty() and (now == 0 or power.get(now, 0.0) < STAY_RATIO * power[strongest[0]]):
			MoveUnitCommand.new(id, strongest[0]).apply(state)


## How threatened each of these provinces, or all a country controls, is by these countries, at war or not: 0 away from their
## ground, else FRONT_THREAT plus the strength they have next door, against the divisions that hold the front.
static func threat(state: GameState, country: String, enemies: Array, holding: Array, provinces: Array = state.provinces_controlled_by(country), standing: Dictionary = seen(state, country, enemies, provinces)) -> Dictionary:
	var targets: Dictionary = state.opposition(holding)["targets"]
	var power: Dictionary = {}
	for province: int in standing:
		power[province] = _power(state, standing[province], targets) / ATTACK_PER_THREAT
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


## The attack of these divisions against a mix of targets, by their strength.
static func _power(state: GameState, ids: Array, targets: Dictionary) -> float:
	var result := 0.0
	for id: int in ids:
		var data: Dictionary = state.unit(id)
		result += state.attack_against(data["type"], targets) * data["strength"] / 100.0
	return result


## How many of a country's divisions, or of these, stand in, or are on their way to, each province.
static func headings(state: GameState, country: String, ids: Array = state.units.keys()) -> Dictionary:
	var result: Dictionary = {}
	for id: int in ids:
		var data: Dictionary = state.units[id]
		if data["owner"] == country:
			var heading: int = data["route"].back() if not data["route"].is_empty() else data["province"]
			result[heading] = result.get(heading, 0) + 1
	return result


## Sends each idle division to the threatened province that needs it most, the nearest one if several do.
## A province that can't be reached, such as East Prussia, is skipped for the neediest one that can. Two kinds stay where
## they are instead: divisions of the defending computer, and those at the front of a country without allies, which keeps
## the border from moving about (ADR-037, ADR-043).
## With a capital, that province always keeps a division. Updates defenders, as from headings().
## The computer (own ground) sends the last division of a front province after the others, and only when the next one gets
## there before it is gone, or to a province that needs it more where none stands or is on its way (ADR-042). Guns and
## armoured cars hold nothing.
static func spread(state: GameState, country: String, idle: Array[int], threats: Dictionary, defenders: Dictionary, capital: int = 0, ground: GameState.Ground = GameState.Ground.OWN) -> void:
	var provinces: Array = threats.keys().filter(func(p: int) -> bool: return threats[p] > 0.0 or p == capital)
	provinces.sort()
	var cut_off: Dictionary = {}  # province -> those without a route from there
	var standing: Dictionary = {}  # province -> divisions that stand there
	var relief: Dictionary = {}  # province -> hours until the first one on its way is there
	var order: Array[int] = idle
	if ground == GameState.Ground.OWN:
		for id: int in state.units:
			var data: Dictionary = state.units[id]
			if data["owner"] == country and state.holds_ground(id):
				if data["route"].is_empty():
					standing[data["province"]] = standing.get(data["province"], 0) + 1
				else:
					relief[data["route"].back()] = minf(relief.get(data["route"].back(), INF), state.eta_hours(id))
		var last: Array[int] = idle.filter(_is_last.bind(state, standing))
		order = idle.filter(func(id: int) -> bool: return not last.has(id))
		order.append_array(last)
	for id: int in order:
		var here: int = state.units[id]["province"]
		defenders[here] -= 1  # weigh where it stands without itself
		var is_last: bool = _is_last(id, state, standing)
		var goals: Array = provinces
		if is_last and not relief.has(here):
			goals = provinces.filter(func(p: int) -> bool: return standing.get(p, 0) == 0 and not relief.has(p))
		var unreachable: Array = cut_off.get_or_add(here, [])
		var best: int = _neediest(state, here, goals, unreachable, threats, defenders, capital)
		while best != here:
			# Defending only: no route through enemy ground, and for the computer none abroad (ADR-037).
			var route: PackedInt32Array = state.route_for(id, best, ground)
			if is_last and relief.get(here, 0.0) > state.route_hours(state.units[id]["type"], Array(route.slice(0, 2))):
				best = here
				break
			if not route.is_empty():
				state.set_route(id, route)  # what MoveUnitCommand does, but an order by hand leaves the front
				if standing.has(here):
					standing[here] -= 1
				relief[best] = minf(relief.get(best, INF), state.eta_hours(id))
				break
			# Without allies, a needy province that is cut off keeps the divisions at the front from moving about (ADR-037).
			if ground == GameState.Ground.OWN or threats.get(here, 0.0) > 0.0 and not (state.has_allies(country) or state.is_attacker(country)):
				best = here
			else:
				unreachable.append(best)
				best = _neediest(state, here, goals, unreachable, threats, defenders, capital)
		defenders[best] = defenders.get(best, 0) + 1


## Whether a division is the only one that stands in a province next to the enemy.
static func _is_last(id: int, state: GameState, standing: Dictionary) -> bool:
	var data: Dictionary = state.units[id]
	return standing.get(data["province"], 0) == 1 and state.holds_ground(id) \
		and state.neighbours(data["province"]).any(func(n: int) -> bool: return state.at_war(data["owner"], state.controller_of(n)))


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
	var in_capital: int = state.units.values().filter(func(u: Dictionary) -> bool: return u["owner"] == country and u["province"] == capital and u["route"].is_empty() and state.holds_ground(u["id"])).size()
	for target: int in targets:
		_break_off_if_outmatched(state, country, target)
		var nearby: Array = free.filter(func(id: int) -> bool: return state.neighbours(state.units[id]["province"]).has(target))
		if nearby.is_empty():
			continue
		var group: Array[int] = _strong_group(state, country, target, nearby, standing.get(target, []), {capital: in_capital - 1})
		in_capital -= group.filter(func(id: int) -> bool: return state.units[id]["province"] == capital).size()
		for id: int in group:
			defenders[state.units[id]["province"]] -= 1
			state.set_route(id, PackedInt32Array([state.units[id]["province"], target]))
			free.erase(id)
	return free


## The fewest of these divisions that have strong odds together against those in a province, at least this many; none if all
## of them don't. No more leave a province than spare says, if it does.
static func _strong_group(state: GameState, country: String, target: int, nearby: Array, defenders: Array, spare: Dictionary, least: int = 1) -> Array[int]:
	var against: Dictionary = state.opposition(defenders)
	var powers: Dictionary = {}
	for id: int in nearby:
		powers[id] = state.attack_power(id, target, against)
	nearby.sort_custom(func(a: int, b: int) -> bool: return powers[a] > powers[b] or (powers[a] == powers[b] and a < b))
	var defending: Dictionary = {}
	for id: int in defenders:
		defending[id] = 0
	var attacking: Dictionary = Odds.allies(state, target, country)
	var left: Dictionary = spare.duplicate()
	var group: Array[int] = []
	for id: int in nearby:
		var from: int = state.units[id]["province"]
		if left.has(from):
			if left[from] <= 0:
				continue
			left[from] -= 1
		group.append(id)
		attacking[id] = state.hours_to(id, target)
		if group.size() >= least and Odds.is_strong(Odds.forecast(state, target, attacking, defending, [], Odds.artillery_on(state, target, id, country))):
			return group
	return []


## A country that defends takes one enemy province next to its own ground (ADR-050), and no other while it holds that one
## or goes there. Each province the divisions leave keeps one, and so has every own province with a known enemy next door. A
## province with more known enemies next to it than can go is no weak spot. Returns the divisions still idle.
static func _take_weak_spot(state: GameState, country: String, idle: Array[int], others: Array[int], threats: Dictionary, defenders: Dictionary, enemies: Array) -> Array[int]:
	var under_way: Array = others.filter(func(id: int) -> bool: return not state.units[id]["route"].is_empty() and enemies.has(state.owner_of(state.units[id]["route"].back())))
	if not under_way.is_empty():
		if Odds.is_hopeless(state, state.units[under_way[0]]["route"].back(), country):
			for id: int in under_way:
				state.set_route(id, PackedInt32Array([state.units[id]["province"]]))
		return idle
	if state.hour % 24 != WEAK_SPOT_HOUR or threats.keys().any(func(p: int) -> bool: return state.owner_of(p) != country or threats[p] > FRONT_THREAT and defenders.get(p, 0) == 0):
		return idle
	var spare: Dictionary = {}
	for id: int in others:
		if state.units[id]["route"].is_empty():
			spare[state.units[id]["province"]] = spare.get(state.units[id]["province"], -1) + 1
	var near: Dictionary = {}  # weak spot -> those that can go
	for id: int in idle:
		if spare[state.units[id]["province"]] > 0:
			for other: int in state.neighbours(state.units[id]["province"]):
				if enemies.has(state.owner_of(other)) and enemies.has(state.controller_of(other)):
					near.get_or_add(other, []).append(id)
	var targets: Array = near.keys()
	targets.sort()
	for target: int in targets:
		var known: Dictionary = seen(state, country, enemies, [target])
		var here: Array = known.get(target, [])
		var around: int = known.values().reduce(func(sum: int, ids: Array) -> int: return sum + ids.size(), 0) - here.size()
		if near[target].size() < around:
			continue
		var group: Array[int] = _strong_group(state, country, target, near[target], here, spare, around)
		if group.is_empty():
			continue
		for id: int in group:
			defenders[state.units[id]["province"]] -= 1
			state.set_route(id, PackedInt32Array([state.units[id]["province"], target]))
		return idle.filter(func(id: int) -> bool: return not group.has(id))
	return idle


## Divisions fighting at the border of a target pull back when it is hopeless.
static func _break_off_if_outmatched(state: GameState, country: String, target: int) -> void:
	var attackers: Array = state.units.keys().filter(func(id: int) -> bool:
		var u: Dictionary = state.units[id]
		return u["owner"] == country and state.attacking(id) and u["route"][0] == target)
	if attackers.is_empty() or not Odds.is_hopeless(state, target, country):
		return
	attackers.sort()
	for id: int in attackers:
		state.set_route(id, PackedInt32Array([state.units[id]["province"]]))


static func _produce(state: GameState, country: String, at_war: bool) -> void:
	var front: Array[int] = []
	if at_war:
		front = state.provinces_controlled_by(country).filter(func(p: int) -> bool:
			return state.neighbours(p).any(func(n: int) -> bool: return state.at_war(country, state.controller_of(n))))
	var factories: Array[int] = state.provinces_owned_by(country).filter(func(p: int) -> bool:
		return state.is_factory(p) and state.controller_of(p) == country)
	if factories.is_empty():
		return
	var near: Dictionary = {}
	for factory: int in factories:
		near[factory] = front.has(factory) or state.neighbours(factory).any(func(n: int) -> bool: return front.has(n))
	var army: Array = state.units.values().filter(func(u: Dictionary) -> bool: return u["owner"] == country)
	for factory: int in factories:
		army.append_array(state.queue(factory))
	var counts: Dictionary = {}
	for division: Dictionary in army:
		counts[division["type"]] = counts.get(division["type"], 0) + 1
	var enemies: Array = [] if front.is_empty() else seen(state, country, _enemies(state, country), front).values().reduce(func(all: Array, ids: Array) -> Array: return all + ids, [])
	var target: int = maxi(floori(DIVISIONS_PER_FRONT * front.size()), ceili(ENEMY_SHARE * enemies.size())) + 1
	var income: Dictionary = state.daily_income(country)
	var keeps: int = GameState.kept_by(income)
	target = mini(target, keeps) if at_war else floori(PEACE_SHARE * keeps)
	var line: int = front.size() + 1 if at_war else target
	# Goes by those it can make out: the rest count as infantry, which would hide the armour that its scouts or a battle show.
	var made_out: Array = enemies.filter(func(id: int) -> bool: return id > 0)
	var against_armour: bool = not made_out.is_empty() and made_out.filter(_is_armoured.bind(state)).size() * MIX >= made_out.size()
	for i: int in range(army.size(), target):
		var unit_type: String = next_type(state, country, counts, income, against_armour, line)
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
		counts[unit_type] = counts.get(unit_type, 0) + 1


## The division a country orders next, given how many it has of each type and what it earns a day. Of every MIX, the first
## is anti-tank against armour, and the last the one of SPECIAL it has least of, once there are divisions enough to hold
## the line, but armoured cars before those if it has none; infantry for the rest, and for what it would have to save too long for.
static func next_type(state: GameState, country: String, counts: Dictionary, income: Dictionary, against_armour: bool, line: int) -> String:
	var stock: Dictionary = state.stockpile(country)
	var in_reach: Callable = func(unit_type: String) -> bool:
		var cost: Dictionary = state.unit_types[unit_type]["cost"]
		return cost.keys().all(func(r: String) -> bool: return stock[r] - cost[r] >= RESERVE[r] or cost[r] <= income[r] * SAVING_DAYS)
	var size: int = counts.values().reduce(func(sum: int, n: int) -> int: return sum + n, 0) + 1
	if against_armour and counts.get("anti_tank", 0) * MIX < size and in_reach.call("anti_tank"):
		return "anti_tank"
	if size > line and counts.get("armoured_car", 0) == 0 and in_reach.call("armoured_car"):
		return "armoured_car"
	var special: Array = SPECIAL.filter(in_reach)
	if size <= line or special.is_empty() or (SPECIAL.reduce(func(sum: int, t: String) -> int: return sum + counts.get(t, 0), 0) + 1) * MIX > size:
		return "infantry"
	return special.reduce(func(least: String, t: String) -> String: return t if counts.get(t, 0) < counts.get(least, 0) else least)


static func _affordable(state: GameState, country: String, unit_type: String) -> bool:
	var cost: Dictionary = state.unit_types[unit_type]["cost"]
	var stock: Dictionary = state.stockpile(country)
	return RESERVE.keys().all(func(r: String) -> bool: return stock[r] - cost.get(r, 0.0) >= RESERVE[r])


static func _need(threat: Dictionary, defenders: Dictionary, province: int, capital: int) -> float:
	if province == capital and defenders.get(province, 0) == 0:
		return INF
	return threat.get(province, 0.0) / (defenders.get(province, 0) + 1)
