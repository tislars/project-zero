class_name Offensive
extends RefCounted
## The computer's countries with a war aim attack (ADR-043), as a player would: divisions they can spare form armies that
## each hold a part of the border and run a plan (Fronts). The divisions left at home defend (Ai).

## New orders come once a day at this hour. Then each army moves every Ai.EVERY_HOURS in an hour of its own, which spreads
## the work: none in the hour of the defence and the player's armies.
const ORDER_HOUR := 1
const PLAN_SIZE := 4
## A country starts with one army for this many spare divisions…
const DIVISIONS_PER_ARMY := 3
## …and at most this many, which leaves each an hour of its own.
const MAX_ARMIES := 4
## It attacks this many countries at once.
const MAX_ENEMIES := 2
## It declares war on neutral countries when this share of the divisions in the armies stands at their borders.
const READY_SHARE := 0.75
## The armies for an attack on a date gather this long before it (ADR-051).
const GATHER_HOURS := 45 * 24


static func run(state: GameState) -> void:
	for country: String in state.country_tags():
		if not state.is_attacker(country):
			continue
		if state.hour % 24 == ORDER_HOUR:
			_order(state, country)
		var turn: int = state.hour % Ai.EVERY_HOURS - ORDER_HOUR - 1
		var armies: Array = armies_of(state, country)
		armies = range(armies.size()).filter(func(i: int) -> bool: return i % MAX_ARMIES == turn).map(func(i: int) -> int: return armies[i])
		if not armies.is_empty():
			Fronts.run(state, false, armies)


## The countries it attacks now, or will once its armies stand ready: the first ones of the aims whose turn it is, and
## those it attacks on the side. A date that is still far off holds up what comes after it, but not a war that is there already.
static func goals(state: GameState, country: String) -> Array:
	var main: Array = []
	var side: Array = []
	var early := false
	for aim: Dictionary in state.aims.get(country, []):
		var dated: bool = aim.has("date")
		if early and not dated:
			break
		var tags: Array = left(state, country, aim)
		if dated and not _is_due(state, country, aim, GATHER_HOURS):
			early = true
			tags = tags.filter(state.at_war.bind(country))
		(side if aim.has("divisions") else main).append_array(tags)
		if not dated and not tags.is_empty():
			break
	return main.slice(0, MAX_ENEMIES) + side


## The countries of an aim that still stand. Never an ally.
static func left(state: GameState, country: String, aim: Dictionary) -> Array:
	return aim["against"].filter(func(tag: String) -> bool: return not state.is_defeated(tag) and not state.allied(country, tag))


## Whether the date of an aim is at most this many hours away, and the country it is fought along with is ready for it.
static func _is_due(state: GameState, country: String, aim: Dictionary, ahead: int = 0) -> bool:
	if state.hour + ahead < aim.get("date", 0):
		return false
	var leader: String = aim.get("with", "")
	return leader.is_empty() or not state.is_defeated(leader) and not state.at_war(country, leader) and state.aims[leader][0]["against"].all(state.is_defeated)


static func _aim_against(state: GameState, country: String, enemy: String) -> Dictionary:
	return state.aims[country].filter(func(aim: Dictionary) -> bool: return aim["against"].has(enemy))[0]


## The most divisions for an attack on the side; 0 for a main one.
static func _side(state: GameState, country: String, enemy: String) -> int:
	return int(_aim_against(state, country, enemy).get("divisions", 0))


static func armies_of(state: GameState, country: String) -> Array:
	return state.armies.keys().filter(func(a: int) -> bool: return state.armies[a]["owner"] == country)


static func armies_against(state: GameState, country: String, enemy: String) -> Array:
	return armies_of(state, country).filter(func(a: int) -> bool: return state.armies[a]["front"] == enemy)


static func _order(state: GameState, country: String) -> void:
	var enemies: Array = goals(state, country)
	for army: int in armies_of(state, country):
		if not enemies.has(state.armies[army]["front"]):
			AssignArmyCommand.new(country, state.armies[army]["units"].duplicate(), AssignArmyCommand.NO_ARMY).apply(state)
	var together: Dictionary = {}  # date -> the neutral countries whose turn it is then
	for enemy: String in enemies:
		var aim: Dictionary = _aim_against(state, country, enemy)
		if not state.at_war(country, enemy) and _is_due(state, country, aim):
			together.get_or_add(aim.get("date", 0), []).append(enemy)
	for neutral: Array in together.values():
		if _is_ready(state, country, neutral):
			for enemy: String in neutral:
				DeclareWarCommand.new(country, enemy).apply(state)
	enemies = enemies.filter(func(tag: String) -> bool: return not Fronts.border(state, country, tag).is_empty())
	if enemies.is_empty():
		return
	var new: Dictionary = _divide(state, country, enemies, recruits(state, country, enemies))
	var main: int = enemies.filter(func(tag: String) -> bool: return _side(state, country, tag) == 0).size()
	for enemy: String in enemies:
		var armies: Array = armies_against(state, country, enemy)
		var most: int = 1 if _side(state, country, enemy) > 0 else MAX_ARMIES / main
		if armies.size() == 1 and most > 1 and state.armies[armies[0]]["units"].size() >= 2 * DIVISIONS_PER_ARMY:
			new[enemy] += state.armies[armies[0]]["units"]  # enough for more armies: all start again
			AssignArmyCommand.new(country, state.armies[armies[0]]["units"].duplicate(), AssignArmyCommand.NO_ARMY).apply(state)
		command(state, clampi(new[enemy].size() / DIVISIONS_PER_ARMY, 1, most), country, enemy, new[enemy])


## Whether it is time to declare war on these countries: each has an army before it, and most of those divisions are there.
## On a date it does so too without a border, as Italy with Britain.
static func _is_ready(state: GameState, country: String, neutral: Array) -> bool:
	var all := 0
	var there := 0
	for enemy: String in neutral:
		if _aim_against(state, country, enemy).has("date") and Fronts.border(state, country, enemy).is_empty():
			continue
		var armies: Array = armies_against(state, country, enemy)
		if armies.is_empty():
			return false
		for army: int in armies:
			var ground: Array = Fronts.covered(state, state.armies[army])
			var ids: Array = state.armies[army]["units"].filter(state.holds_ground)
			all += ids.size()
			there += ids.filter(func(id: int) -> bool: return ground.has(state.units[id]["province"]) and state.units[id]["route"].is_empty()).size()
	return there >= READY_SHARE * all


## The attacks on the side get the nearest divisions, up to their most. The others go one by one to the enemy with the
## fewest against it, but enemies without an army share them first, each in turn the one nearest to it.
static func _divide(state: GameState, country: String, enemies: Array, new: Array) -> Dictionary:
	var result: Dictionary = {}
	for enemy: String in enemies:
		result[enemy] = []
	var free: Array = new.duplicate()
	var main: Array = enemies.filter(func(tag: String) -> bool: return _side(state, country, tag) == 0)
	for enemy: String in enemies:
		var short: int = _side(state, country, enemy) - _against(state, country, enemy)
		while short > 0 and not free.is_empty():
			result[enemy].append(_take_nearest(state, country, enemy, free))
			short -= 1
	if main.is_empty():
		return result
	var without: Array = main.filter(func(tag: String) -> bool: return armies_against(state, country, tag).is_empty())
	if without.is_empty():
		var sizes: Dictionary = {}
		for enemy: String in main:
			sizes[enemy] = _against(state, country, enemy)
		while not free.is_empty():
			var enemy: String = sizes.find_key(sizes.values().min())
			result[enemy].append(_take_nearest(state, country, enemy, free))
			sizes[enemy] += 1
		return result
	while not free.is_empty():
		for enemy: String in without.slice(0, free.size()):
			result[enemy].append(_take_nearest(state, country, enemy, free))
	return result


static func _against(state: GameState, country: String, enemy: String) -> int:
	return armies_against(state, country, enemy).reduce(func(sum: int, a: int) -> int: return sum + state.armies[a]["units"].size(), 0)


static func _take_nearest(state: GameState, country: String, enemy: String, free: Array) -> int:
	var border: Array = Fronts.border(state, country, enemy)
	var ranked: Array = free.map(func(id: int) -> Array: return [_nearest_km(state, id, border), id])
	ranked.sort()
	free.erase(ranked[0][1])
	return ranked[0][1]


static func _smallest(state: GameState, armies: Array) -> int:
	armies.sort_custom(func(a: int, b: int) -> bool: return state.armies[a]["units"].size() < state.armies[b]["units"].size())
	return armies[0]


static func _nearest_km(state: GameState, id: int, provinces: Array) -> float:
	return provinces.map(func(p: int) -> float: return state.distance_km(state.units[id]["province"], p)).reduce(func(a: float, b: float) -> float: return minf(a, b), INF)


## The divisions at home that can join the attack: those nearest to it, beyond one in the capital and enough at the other
## borders and next to own ground that is lost, by the rule the AI builds by: those take it back (Ai). Guns go when they are
## nearer to these enemies than to another.
static func recruits(state: GameState, country: String, targets: Array) -> Array:
	var enemies: Array = state.country_tags().filter(state.at_war.bind(country))
	var elsewhere: Array = state.provinces_controlled_by(country).filter(func(p: int) -> bool:
		return state.neighbours(p).any(func(n: int) -> bool:
			return enemies.has(state.controller_of(n)) and (not targets.has(state.controller_of(n)) or state.owner_of(n) == country)))
	var border: Array = targets.reduce(func(all: Array, tag: String) -> Array: return all + Array(Fronts.border(state, country, tag)), [])
	var home: Array = state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == country and state.army_of(id) == 0 and not state.is_scout(id))
	home.sort()
	var guns: Array = home.filter(func(id: int) -> bool: return state.is_artillery(id) and _nearest_km(state, id, border) < _nearest_km(state, id, elsewhere))
	home = home.filter(state.holds_ground)
	var guard: Array = home.filter(func(id: int) -> bool: return state.units[id]["province"] == state.capitals.get(country, 0) and state.units[id]["route"].is_empty())
	home.erase(guard[0] if not guard.is_empty() else 0)
	var seen: int = Ai.seen(state, country, enemies, elsewhere).values().reduce(func(sum: int, ids: Array) -> int: return sum + ids.size(), 0)
	var spare: int = home.size() - maxi(elsewhere.size(), ceili(Ai.ENEMY_SHARE * seen)) - int(guard.is_empty())
	var ranked: Array = home.filter(state.is_idle).map(func(id: int) -> Array: return [_nearest_km(state, id, border), id])
	ranked.sort()
	return ranked.slice(0, maxi(0, spare)).map(func(entry: Array) -> int: return entry[1]) + guns.filter(state.is_idle)


## Gives each army a part of the border, seen from the enemy's capital, and the divisions that start nearest to it. Later,
## new divisions join the smallest army, and every plan is filled up: from the last target on towards that capital.
static func command(state: GameState, count: int, country: String, enemy: String, new: Array) -> void:
	var capital: int = state.capitals.get(enemy, state.provinces_controlled_by(enemy)[0])
	if armies_against(state, country, enemy).is_empty():
		var abroad: Array = allied_ground(state, country, enemy)
		var ground: Array = Fronts.border(state, country, enemy) if abroad.is_empty() else abroad
		var bearing: Callable = func(p: int) -> float: return fposmod((state.centre(p) - state.centre(capital)).angle() + PI / 2.0, TAU)
		ground.sort_custom(func(a: int, b: int) -> bool: return bearing.call(a) < bearing.call(b))
		new.sort_custom(func(a: int, b: int) -> bool: return bearing.call(state.units[a]["province"]) < bearing.call(state.units[b]["province"]))
		for i: int in count:
			var ids: Array = new.slice(i * new.size() / count, (i + 1) * new.size() / count)
			if ids.is_empty():
				continue
			AssignArmyCommand.new(country, ids).apply(state)
			var stretch: Array = abroad if count == 1 else ground.slice(i * ground.size() / count, (i + 1) * ground.size() / count)
			SetFrontCommand.new(country, state.army_of(ids[0]), enemy, stretch).apply(state)
	elif not new.is_empty():
		AssignArmyCommand.new(country, new, _smallest(state, armies_against(state, country, enemy))).apply(state)
	var armies: Array = armies_against(state, country, enemy)
	for army: int in armies:
		var ground: Array = Fronts.covered(state, state.armies[army])
		var plan: Array = state.armies[army]["plan"].filter(func(p: int) -> bool: return state.controller_of(p) == enemy)
		var others: Array = []
		for other: int in armies:
			if other != army:
				others.append_array(state.armies[other]["plan"])
		while plan.size() < PLAN_SIZE and not ground.is_empty():
			var next: Array = state.provinces_controlled_by(enemy).filter(func(p: int) -> bool:
				return not plan.has(p) and not others.has(p) and state.neighbours(p).any(func(n: int) -> bool: return plan.has(n) or ground.has(n)))
			if next.is_empty():
				break
			var from: int = ground[0] if plan.is_empty() else plan.back()
			var detour: Callable = func(p: int) -> float: return state.distance_km(from, p) + state.distance_km(p, capital)
			next.sort_custom(func(a: int, b: int) -> bool: return detour.call(a) < detour.call(b))
			plan.append(next[0])
		if not SetPlanCommand.new(country, army, plan).apply(state):
			SetPlanCommand.new(country, army, []).apply(state)  # a target is out of reach: a new plan tomorrow
		RunPlanCommand.new(country, army, true).apply(state)


## For a country without a border with the enemy: the allied provinces next to it that its divisions can reach (ADR-037).
static func allied_ground(state: GameState, country: String, enemy: String) -> Array:
	var mine: Array = state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == country)
	if mine.is_empty() or not Fronts.border(state, country, enemy).is_empty():
		return []
	return state.province_ids().filter(func(p: int) -> bool:
		return Fronts.faces(state, country, enemy, p) and not state.route_for(mine[0], p, GameState.Ground.FRIENDLY).is_empty())
