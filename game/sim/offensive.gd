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


static func run(state: GameState) -> void:
	for country: String in state.country_tags():
		if not state.is_attacker(country):
			continue
		if state.hour % 24 == ORDER_HOUR:
			restore_contact(state, country)
			_order(state, country)
		var turn: int = state.hour % Ai.EVERY_HOURS - ORDER_HOUR - 1
		var armies: Array = armies_of(state, country)
		if turn >= 0 and turn < armies.size():
			Fronts.run(state, false, [armies[turn]])


## The country it attacks now: of its first aim that is not reached yet, the first that it is at war with; empty for none.
static func goal(state: GameState, country: String) -> String:
	for aim: Dictionary in state.aims.get(country, []):
		var left: Array = aim["against"].filter(func(tag: String) -> bool: return not state.is_defeated(tag))
		if not left.is_empty():
			var enemies: Array = left.filter(state.at_war.bind(country))
			return enemies[0] if not enemies.is_empty() else ""
	return ""


static func armies_of(state: GameState, country: String) -> Array:
	return state.armies.keys().filter(func(a: int) -> bool: return state.armies[a]["owner"] == country)


static func _order(state: GameState, country: String) -> void:
	var enemy: String = goal(state, country)
	for army: int in armies_of(state, country):
		if state.armies[army]["front"] != enemy or enemy.is_empty():
			AssignArmyCommand.new(country, state.armies[army]["units"].duplicate(), AssignArmyCommand.NO_ARMY).apply(state)
	if enemy.is_empty() or Fronts.border(state, country, enemy).is_empty():
		return
	var new: Array = recruits(state, country, enemy)
	command(state, clampi(new.size() / DIVISIONS_PER_ARMY, 1, MAX_ARMIES), country, enemy, new)


## The divisions at home that can join the attack: those nearest to it, beyond one in the capital and enough at the other
## borders and next to own ground that is lost, by the rule the AI builds by: those take it back (Ai). Guns go when they are
## nearer to this enemy than to another.
static func recruits(state: GameState, country: String, enemy: String) -> Array:
	var enemies: Array = state.country_tags().filter(state.at_war.bind(country))
	var elsewhere: Array = state.provinces_controlled_by(country).filter(func(p: int) -> bool:
		return state.neighbours(p).any(func(n: int) -> bool:
			return enemies.has(state.controller_of(n)) and (state.controller_of(n) != enemy or state.owner_of(n) == country)))
	var border: Array = Fronts.border(state, country, enemy)
	var near: Callable = func(id: int, provinces: Array) -> float:
		return provinces.map(func(p: int) -> float: return state.distance_km(state.units[id]["province"], p)).reduce(func(a: float, b: float) -> float: return minf(a, b), INF)
	var home: Array = state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == country and state.army_of(id) == 0 and not state.is_scout(id))
	home.sort()
	var guns: Array = home.filter(func(id: int) -> bool: return state.is_artillery(id) and near.call(id, border) < near.call(id, elsewhere))
	home = home.filter(state.holds_ground)
	var guard: Array = home.filter(func(id: int) -> bool: return state.units[id]["province"] == state.capitals.get(country, 0) and state.units[id]["route"].is_empty())
	home.erase(guard[0] if not guard.is_empty() else 0)
	var seen: int = Ai.seen(state, country, enemies, elsewhere).values().reduce(func(sum: int, ids: Array) -> int: return sum + ids.size(), 0)
	var spare: int = home.size() - maxi(elsewhere.size(), ceili(Ai.ENEMY_SHARE * seen)) - int(guard.is_empty())
	var ranked: Array = home.filter(state.is_idle).map(func(id: int) -> Array: return [near.call(id, border), id])
	ranked.sort()
	return ranked.slice(0, maxi(0, spare)).map(func(entry: Array) -> int: return entry[1]) + guns.filter(state.is_idle)


## Gives each army a part of the border, seen from the enemy's capital, and the divisions that start nearest to it. Later,
## new divisions join the smallest army, and every plan is filled up: from the last target on towards that capital.
static func command(state: GameState, count: int, country: String, enemy: String, new: Array) -> void:
	var capital: int = state.capitals.get(enemy, state.provinces_controlled_by(enemy)[0])
	if armies_of(state, country).is_empty():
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
		var smallest: Array = armies_of(state, country)
		smallest.sort_custom(func(a: int, b: int) -> bool: return state.armies[a]["units"].size() < state.armies[b]["units"].size())
		AssignArmyCommand.new(country, new, smallest[0]).apply(state)
	var armies: Array = armies_of(state, country)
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


## An army whose plan has stopped and that has divisions cut off attacks a province between them and supply (ADR-046), if
## those next to it have good odds there now. A running plan goes on: it wins the war sooner than going back does.
static func restore_contact(state: GameState, country: String) -> void:
	for army: int in armies_of(state, country):
		var data: Dictionary = state.armies[army]
		if data["attacking"] or not data["units"].any(func(id: int) -> bool: return state.units[id]["cut_off"] >= GameState.CUT_OFF_NEWS):
			continue
		for link: int in state.provinces_controlled_by(data["front"]):
			var beside: Array = state.neighbours(link).filter(func(p: int) -> bool: return state.controller_of(p) == country)
			var supplied: int = beside.filter(func(p: int) -> bool: return state.is_supplied(country, p)).size()
			if supplied == 0 or supplied == beside.size():
				continue
			var ready: Dictionary = {}
			for id: int in Fronts.assault(state, data):
				if beside.has(state.units[id]["province"]) and state.is_idle(id):
					ready[id] = 0
			if not ready.is_empty() and Odds.is_good(Odds.forecast(state, link, ready, Odds.standing(state, link, country), ready.keys())):
				SetPlanCommand.new(country, army, [link] + data["plan"].filter(func(p: int) -> bool: return p != link and state.controller_of(p) == data["front"])).apply(state)
				RunPlanCommand.new(country, army, true).apply(state)
				break
