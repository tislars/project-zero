class_name Odds
extends RefCounted
## What to expect of an attack: GameState.battle_damage, the combat rule itself, run forward hour by hour with
## average luck, on divisions that are there or join when they arrive.
##
## A forecast holds: odds for the attacker ("good", "even", "poor", or "open" for a province without defenders),
## won, hours (from the first one to fight), attackers and defenders (unit -> hours until it arrives),
## attackers_in_time (how many arrive before the end), the share of their strength that those in time have left at the
## end (attackers_left, defenders_left), what the terrain, a plan and a lack of supply do to the attack, and what the last
## does to the defenders (enemy_supply).
## estimate says that some of the defenders are only estimated (Sight).
## planned names attackers that a plan would send, for a forecast before it does. guns (unit -> hours) is the artillery
## that shells the province from next door (ADR-035). most is the strength no defender has more of, for a forecast of an
## attack after shelling.

## An attack has good odds when it wins with at least this share of its strength left…
const GOOD_LEFT := 0.6
## …and strong ones, which the player sees as good too, with this share.
const STRONG_LEFT := 0.75
## …and poor ones when it leaves the defenders more than this share of theirs. Between the two they are even.
const EVEN_LEFT := 0.3
const MAX_HOURS := 24 * 60


static func forecast(state: GameState, province: int, attackers: Dictionary, defenders: Dictionary, planned: Array = [], guns: Dictionary = {}, most: float = 100.0) -> Dictionary:
	var strengths: Dictionary = {}
	var counts: Dictionary = {}
	var attacking: Array = _alike(state, province, attackers, planned, strengths, counts)
	var defending: Array = _alike(state, province, defenders, [], strengths, counts, most)
	var shelling: Array = _alike(state, province, guns, planned, strengths, counts)
	var before: Dictionary = strengths.duplicate()
	var all_attacking: Array = attacking.duplicate()
	var all_defending: Array = defending.duplicate()
	var start: int = maxi(1, ceili(attackers.values().min()))
	var hour: int = start
	# A war not declared yet will be with the holder of the province.
	var foes: Callable = func(a: int, d: int) -> bool:
		var tag: String = state.unit(d)["owner"]
		return tag == state.controller_of(province) or state.at_war(state.units[a]["owner"], tag)
	var mixed: bool = attacking.any(func(a: int) -> bool: return not defending.all(func(d: int) -> bool: return foes.call(a, d)))
	while not attacking.is_empty() and hour < start + MAX_HOURS:
		var there: Array = defending.filter(func(id: int) -> bool: return defenders[id] <= hour)
		if mixed:
			there = there.filter(func(d: int) -> bool: return attacking.any(foes.bind(d)))
		if there.is_empty():
			break
		var at_border: Array = attacking.filter(func(id: int) -> bool: return attackers[id] <= hour)
		var firing: Array = shelling.filter(func(id: int) -> bool: return guns[id] <= hour)
		if mixed:  # those without an enemy sit out, as in the battle itself
			at_border = at_border.filter(func(a: int) -> bool: return there.any(func(d: int) -> bool: return foes.call(a, d)))
			there = there.filter(func(d: int) -> bool: return at_border.is_empty() or at_border.any(foes.bind(d)))
			firing = firing.filter(func(a: int) -> bool: return there.any(func(d: int) -> bool: return foes.call(a, d)))
		if at_border.is_empty():
			for id: int in there if firing.is_empty() else []:
				if state.unit(id).get("cut_off", 0) < GameState.SUPPLIES_LAST:
					strengths[id] = minf(100.0, strengths[id] + GameState.RECOVERY_PER_HOUR)
		else:
			var damage: Dictionary = state.battle_damage(province, at_border, there, strengths, 1.0, 1.0, planned, firing, counts)
			for id: int in damage:
				strengths[id] = maxf(0.0, strengths[id] - damage[id])
			attacking = attacking.filter(func(id: int) -> bool: return strengths[id] > 0.0)
			defending = defending.filter(func(id: int) -> bool: return strengths[id] > 0.0)
		hour += 1
	var won: bool = not attacking.is_empty() and hour < start + MAX_HOURS
	var last: int = maxi(start, hour - 1)
	var in_time: Array = attackers.keys().filter(func(id: int) -> bool: return attackers[id] <= last)
	var firing_in_time: Array = in_time + guns.keys().filter(func(id: int) -> bool: return guns[id] <= last)
	var held: Array = defenders.keys().filter(func(id: int) -> bool: return defenders[id] <= last)
	var attackers_left: float = _left(strengths, before, counts, all_attacking.filter(func(id: int) -> bool: return attackers[id] <= last))
	var defenders_left: float = 0.0 if held.is_empty() else _left(strengths, before, counts, all_defending.filter(func(id: int) -> bool: return defenders[id] <= last))
	var odds := "even"
	if hour == start:
		odds = "open"
	elif won and attackers_left >= GOOD_LEFT:
		odds = "good"
	elif not won and defenders_left > EVEN_LEFT:
		odds = "poor"
	var targets: Dictionary = state.opposition(held)["targets"]
	return {
		"odds": odds, "estimate": defenders.keys().any(func(id: int) -> bool: return id < 0), "won": won, "hours": hour - start, "attackers": attackers, "defenders": defenders, "guns": guns,
		"attackers_in_time": in_time.size(), "attackers_left": attackers_left, "defenders_left": defenders_left,
		"terrain": _on_average(state, firing_in_time, targets, func(id: int) -> float: return state.terrain_effect(state.units[id]["type"], province, "attack")),
		"plan": _on_average(state, firing_in_time, targets, func(id: int) -> float: return state.plan_effect(id, province, planned.has(id))),
		"supply": _on_average(state, firing_in_time, targets, state.supply_effect),
		"enemy_supply": 1.0 if held.is_empty() else held.reduce(func(sum: float, id: int) -> float: return sum + state.supply_effect(id), 0.0) / held.size(),
	}


## Whether a plan may attack: it goes by the odds the player sees (ADR-034).
static func is_good(expected: Dictionary) -> bool:
	return expected.get("odds", "") in ["good", "open"]


## Good odds with some to spare for what the forecast can't know, such as new enemy divisions. The computer attacks
## at these, and a plan calls in divisions until it has them.
static func is_strong(expected: Dictionary) -> bool:
	return is_good(expected) and expected["attackers_left"] >= STRONG_LEFT


## Whether to give up: the odds of a country's attack on a province have become poor, or are even only because of the guns.
## Those take no losses, so with them a battle can seem worth it until every division is worn out.
static func is_hopeless(state: GameState, province: int, country: String) -> bool:
	var expected: Dictionary = {} if defends(state, province, country) else at(state, province, country)
	if expected.get("odds", "") == "even" and not expected["guns"].is_empty():
		expected = forecast(state, province, expected["attackers"], expected["defenders"])
	return expected.get("odds", "") == "poor"


## Whether a country's divisions that fight for a province or march to it have good odds together, or nobody is there.
static func can_take(state: GameState, province: int, country: String) -> bool:
	return garrison(state, province, country).is_empty() or is_good(at(state, province, country))


## The battle for a province, under way or still to come: everyone fighting there, and this country's divisions on
## their way to it. Empty when nobody attacks it.
static func at(state: GameState, province: int, country: String) -> Dictionary:
	var battle: Dictionary = state.battle(province) if state.sight(country).level(province) == Sight.FULL else {}
	var attackers: Dictionary = {}
	var defenders: Dictionary = {}
	for id: int in battle.get("attackers", []):
		attackers[id] = 0
	for id: int in battle.get("defenders", garrison(state, province, country)):
		defenders[id] = 0
	if defends(state, province, country):
		for id: int in state.units:
			var data: Dictionary = state.units[id]
			if data["owner"] == country and not defenders.has(id) and not data["route"].is_empty() and data["route"].back() == province:
				defenders[id] = state.eta_hours(id)
	else:
		attackers.merge(_coming(state, province, country))
	return {} if attackers.is_empty() else forecast(state, province, attackers, defenders, [], artillery_on(state, province, attackers.keys()[0], country))


## Which side a country is on in a battle for a province, or would be: it may defend one that another country controls.
static func defends(state: GameState, province: int, country: String) -> bool:
	if state.fights(country, province):
		return state.battle(province)["defenders"].any(func(id: int) -> bool: return state.units.has(id) and state.units[id]["owner"] == country)
	return state.friendly(country, province)


## The first province on a unit's route where its country knows of enemies; 0 if there is none, or for scouts.
static func battle_ahead(state: GameState, unit: int) -> int:
	for province: int in state.units[unit]["route"] if not state.is_scout(unit) else []:
		var country: String = state.units[unit]["owner"]
		if state.sight(country).divisions(province).any(func(id: int) -> bool: return state.at_war(country, state.unit(id)["owner"])):
			return province
	return 0


## The odds in each enemy province next to these divisions if those standing still next to it attack, together
## with the ones on their way there already and the allies that attack it. Where only artillery would come, the odds are "shell"; it may be shelling
## another province now. Where only scouts would, they are "scout", with the chance that they are caught within a day.
static func choices(state: GameState, units: Array) -> Dictionary:
	var groups: Dictionary = {}
	for id: int in units:
		var shelled: int = state.shells(id)
		if (state.is_idle(id) or shelled != 0) and not state.is_scout(id):
			for province: int in state.neighbours(state.units[id]["province"]):
				if province != shelled and state.at_war(state.units[id]["owner"], state.controller_of(province)):
					if not groups.has(province):
						groups[province] = {"attackers": {}, "guns": {}}
					if state.is_artillery(id):
						groups[province]["guns"][id] = 0
					else:
						groups[province]["attackers"][id] = state.hours_to(id, province)
	var result: Dictionary = {}
	for id: int in units.filter(func(unit: int) -> bool: return state.is_scout(unit) and state.is_idle(unit)):
		var country: String = state.units[id]["owner"]
		for province: int in state.neighbours(state.units[id]["province"]):
			if not groups.has(province) and state.at_war(country, state.controller_of(province)) and not state.route_for(id, province).is_empty():
				var there: Array = garrison(state, province, country)
				result[province] = {"odds": "scout", "caught": caught_in_a_day(state, there), "estimate": there.any(func(d: int) -> bool: return d < 0)}
	for province: int in groups:
		var guns: Dictionary = groups[province]["guns"]
		var first: int = (groups[province]["attackers"].keys() + guns.keys())[0]
		var country: String = state.units[first]["owner"]
		var attackers: Dictionary = groups[province]["attackers"].merged(_coming(state, province, country)).merged(allies(state, province, country))
		var defenders: Dictionary = standing(state, province, country)
		guns.merge(artillery_on(state, province, first, country))
		if not attackers.is_empty():
			result[province] = forecast(state, province, attackers, defenders, [], guns)
		elif not defenders.is_empty():
			result[province] = {"odds": "shell", "guns": guns, "defenders": defenders}
	return result


## The chance that these divisions catch scouts in their province within a day.
static func caught_in_a_day(state: GameState, divisions: Array) -> float:
	return 1.0 - pow(1.0 - state.catch_chance(divisions), 24.0 / GameState.CATCH_HOURS)


## The odds at each target of an army's plan if all its divisions but the detached ones attack it together, as
## Fronts lets them gather first; for a target its country attacks already, those of that battle. A target it can't see has "unknown" odds. Allies that
## attack it count, and at the first target the armies that do so too, but not divisions that can't march to it.
static func of_plan(state: GameState, army: int) -> Dictionary:
	var data: Dictionary = state.armies[army]
	var result: Dictionary = {}
	for province: int in data["plan"]:
		var ids: Array = Fronts.assault(state, data) + Fronts.assault(state, data, true)
		var bases: Array = state.neighbours(province).filter(state.is_behind_front.bind(data))
		if province != data["plan"][0]:
			ids = ids.filter(data["units"].has)
		elif not bases.is_empty():
			ids = Fronts.reachable(state, ids, bases)
		var attackers: Dictionary = {}
		var guns: Dictionary = {}
		for id: int in ids:
			(guns if state.is_artillery(id) else attackers)[id] = 0
		if province == data["plan"][0]:
			guns = Fronts.support(state, data, province, Fronts.routes_of_guns(state, data, province, bases))
			for id: int in guns:
				guns[id] = 0
		if state.sight(data["owner"]).level(province) == Sight.NONE:
			result[province] = {"odds": "unknown"}
		elif state.fights(data["owner"], province):
			result[province] = at(state, province, data["owner"])
		elif not attackers.is_empty() and not state.is_behind_front(province, data):
			var planned: Array = attackers.keys()
			if province != data["plan"][0]:
				guns.merge(artillery_on(state, province, planned[0], data["owner"]))
			attackers.merge(allies(state, province, data["owner"]))
			result[province] = forecast(state, province, attackers, standing(state, province, data["owner"]), planned, guns)
	return result


## The divisions an attack by this country meets in a province, as far as it knows (Sight), at war already or not.
static func garrison(state: GameState, province: int, country: String) -> Array:
	return state.sight(country).divisions(province).filter(func(id: int) -> bool:
		var data: Dictionary = state.unit(id)
		return data["owner"] != country \
			and (data["owner"] == state.controller_of(province) or state.at_war(country, data["owner"])))


static func standing(state: GameState, province: int, country: String) -> Dictionary:
	var result: Dictionary = {}
	for id: int in garrison(state, province, country):
		result[id] = 0
	return result


## The allied divisions that attack a province already: they fight along with whoever joins them.
static func allies(state: GameState, province: int, country: String) -> Dictionary:
	var result: Dictionary = {}
	for id: int in state.battle(province).get("attackers", []):
		if state.units.has(id) and state.allied(country, state.units[id]["owner"]):
			result[id] = 0
	return result


## A country's divisions fighting for a province it doesn't hold, or marching to it with no other fight before it.
static func _coming(state: GameState, province: int, country: String) -> Dictionary:
	var result: Dictionary = {}
	for id: int in state.units:
		if state.units[id]["owner"] == country and state.units[id]["route"].has(province) and battle_ahead(state, id) == province:
			result[id] = 0 if state.battle_of(id) == province else ceili(state.hours_to(id, province))
	return result


## The artillery that shells a province along with this attacker, and this country's on its way to do so.
static func artillery_on(state: GameState, province: int, attacker: int, country: String) -> Dictionary:
	var result: Dictionary = {}
	for id: int in state.units:
		var data: Dictionary = state.units[id]
		if data["shelling"] == province and state.sight(country).sees(id) and not state.at_war(data["owner"], state.units[attacker]["owner"]):
			if state.shells(id) == province:
				result[id] = 0
			elif data["owner"] == country and not state.in_battle(id):
				result[id] = state.eta_hours(id)
	return result


## An effect on the attack of these divisions together, against a mix of targets.
static func _on_average(state: GameState, units: Array, targets: Dictionary, effect: Callable) -> float:
	var flat := 0.0
	var there := 0.0
	for id: int in units:
		var power: float = state.attack_against(state.units[id]["type"], targets) * state.units[id]["strength"]
		flat += power
		there += power * effect.call(id)
	return there / flat


## One unit for every group on a side that fares the same, so that a large battle costs no more than a small one: of one
## country, type and strength, there at the same time. Adds its strength, and how many it stands for to counts.
static func _alike(state: GameState, province: int, side: Dictionary, planned: Array, strengths: Dictionary, counts: Dictionary, most: float = 100.0) -> Array:
	var first: Dictionary = {}
	for id: int in side:
		var unit: Dictionary = state.unit(id)
		var strength: float = minf(unit["strength"], most)
		var key: Array = [unit["owner"], unit["type"], strength, side[id], state.plan_effect(id, province, planned.has(id)), state.supply_effect(id)]
		if not first.has(key):
			first[key] = id
			strengths[id] = strength
		counts[first[key]] = counts.get(first[key], 0) + 1
	return first.values()


static func _left(strengths: Dictionary, before: Dictionary, counts: Dictionary, ids: Array) -> float:
	var left := 0.0
	var all := 0.0
	for id: int in ids:
		left += strengths[id] * counts[id]
		all += before[id] * counts[id]
	return left / all
