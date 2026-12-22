class_name Fronts
extends RefCounted
## Armies with a front (ADR-022) spread over their country's side of the border, more divisions where more
## enemy strength stands. They use the AI's rating and spreading. With a plan running, they also attack
## its provinces one after another, in the order drawn (ADR-031).

## A plan attacks at good odds (ADR-034), but waits for divisions that will be next to the target within this many hours…
const SOON := 48.0
## …unless it is expected to keep this share of its strength without them.
const SAFE_LEFT := 0.9
## A plan waits for guns that will be next to the target within this many hours, about 200 km. The map counts them too.
const GUNS_WAIT := 24.0 * 7
## Guns count on a division that will be with them within this many hours, or before they could reach it or another.
const COMPANY_SOON := 12.0
## Ground taken from the enemy needs more divisions than one's own: that is where it counterattacks (ADR-021).
const TAKEN_THREAT := 2.0
enum {ATTACKING, SHELLING, GATHERING, TOO_WEAK}


## Runs these armies, or without any named all but those of the computer's attackers, which have their own hours (Offensive).
## by_hand: right after an order, when the player may still be giving the next one.
static func run(state: GameState, by_hand: bool = false, armies: Array = []) -> void:
	if armies.is_empty():
		armies = state.armies.keys().filter(func(a: int) -> bool: return not state.is_attacker(state.armies[a]["owner"]))
	for army: int in armies:
		var data: Dictionary = state.armies[army]
		if data["front"].is_empty():
			continue
		var gone: bool = covered(state, data).is_empty()
		if state.is_defeated(data["front"]) or gone and border(state, data["owner"], data["front"]).is_empty():
			state.end_front(army)
		else:
			if gone:
				state.end_stretch(army)
			state.update_plan(army)
	for army: int in armies:
		if not state.armies[army]["front"].is_empty():
			_hold(state, state.armies[army], by_hand)


## The provinces a country controls next to ground another country controls.
static func border(state: GameState, country: String, enemy: String) -> Array[int]:
	return state.provinces_controlled_by(country).filter(func(p: int) -> bool:
		return state.neighbours(p).any(func(n: int) -> bool: return state.controller_of(n) == enemy))


## Whether a province is friendly to a country and next to ground an enemy controls.
static func faces(state: GameState, country: String, enemy: String, province: int) -> bool:
	return state.controller_of(province) != enemy and state.friendly(country, province) \
		and state.neighbours(province).any(func(n: int) -> bool: return state.controller_of(n) == enemy)


## The provinces an army's front covers: those of its stretch that are on the border now, an ally's too (ADR-037), or
## without a stretch the whole border of its own country (ADR-028).
static func covered(state: GameState, army: Dictionary) -> Array[int]:
	if army["stretch"].is_empty():
		return border(state, army["owner"], army["front"])
	var result: Array[int] = []
	result.assign(army["stretch"].filter(func(p: int) -> bool: return faces(state, army["owner"], army["front"], p)))
	result.sort()
	return result


## The divisions that attack the first target of an army's plan: its own, and those of the country's other armies whose
## running plan is at the same target now. Without those ordered away by hand, and without scouts. Artillery apart, with guns (ADR-036).
static func assault(state: GameState, army: Dictionary, guns: bool = false) -> Array[int]:
	var result: Array[int] = []
	for other: Dictionary in state.armies.values():
		if other["id"] == army["id"] or other["attacking"] and _shares_target(other, army):
			for id: int in other["units"]:
				if not other["detached"].has(id) and state.is_artillery(id) == guns and not state.is_scout(id):
					result.append(id)
	return result


static func _shares_target(army: Dictionary, other: Dictionary) -> bool:
	return army["owner"] == other["owner"] and army["plan"].slice(0, 1) == other["plan"].slice(0, 1)


## Attacks when a plan is running, and spreads the divisions that aren't needed for it over the front. Scouts are left to
## the player (ADR-041).
static func _hold(state: GameState, army: Dictionary, by_hand: bool) -> void:
	var country: String = army["owner"]
	var idle: Array[int] = []
	for id: int in army["units"]:
		if state.is_idle(id) and not army["detached"].has(id) and state.holds_ground(id):
			idle.append(id)
	if army["attacking"]:
		idle = _attack(state, army, idle, by_hand)
	_break_off(state, army)
	var threat: Dictionary = Ai.threat(state, country, [army["front"]], army["units"], covered(state, army))
	var taken: Dictionary = {}
	for province: int in threat:
		if state.owner_of(province) == army["front"]:
			threat[province] *= TAKEN_THREAT
			taken[province] = threat[province]
	# Divisions on taken ground hold that and don't go back to own ground, so that the next attack finds them ready.
	var ahead: Array[int] = idle.filter(func(id: int) -> bool: return not taken.is_empty() and state.owner_of(state.units[id]["province"]) == army["front"])
	var headings: Dictionary = Ai.headings(state, country, state.units.keys().filter(state.holds_ground))
	Ai.spread(state, country, ahead, taken, headings, 0, GameState.Ground.FRIENDLY)
	Ai.spread(state, country, idle.filter(func(id: int) -> bool: return not ahead.has(id)), threat, headings, 0, GameState.Ground.FRIENDLY)
	_place_guns(state, army, threat)


## Guns hold no province: they spread over those of the front where another division is, and go back to the nearest one
## when they are left alone (ADR-036). While a plan runs they stay: its next target may call them any time, and a gun on the
## road can't turn around.
static func _place_guns(state: GameState, army: Dictionary, threat: Dictionary) -> void:
	var held: Array = posts(state, army["owner"], COMPANY_SOON)
	var company: Dictionary = _company(state, army["owner"])
	var target: int = army["plan"][0] if army["attacking"] else -1  # _attack decides about those that shell it
	var guns: Array[int] = []
	for id: int in army["units"]:
		var data: Dictionary = state.units[id]
		if state.is_artillery(id) and not army["detached"].has(id) and data["route"].is_empty() and not state.in_battle(id) and data["shelling"] != target \
				and (not _meets(state, id, data["province"], company) or not army["attacking"] and state.is_idle(id)):
			guns.append(id)
	if guns.is_empty():
		return
	for province: int in threat:
		if not held.has(province):
			threat[province] = 0.0
	Ai.spread(state, army["owner"], guns, threat, Ai.headings(state, army["owner"], state.units.keys().filter(state.is_artillery)), 0, GameState.Ground.FRIENDLY)
	for id: int in guns:
		if state.units[id]["route"].is_empty() and not _meets(state, id, state.units[id]["province"], company):
			_go_back(state, id, held)


static func _go_back(state: GameState, gun: int, held: Array) -> void:
	var back: PackedInt32Array = route_to_nearest(state, gun, held)
	if not back.is_empty():
		state.set_route(gun, back)


## The provinces where a country has a division that holds ground, or will have one within some hours: where it stands,
## attacks from or marches to.
static func posts(state: GameState, country: String, within: float = 0.0) -> Array:
	var hours: Dictionary = _company(state, country)
	return hours.keys().filter(func(p: int) -> bool: return hours[p] <= within)


## The provinces where a country has a division that holds ground or sends one -> hours until the first is there.
static func _company(state: GameState, country: String) -> Dictionary:
	var result: Dictionary = {}
	for id: int in state.units:
		var data: Dictionary = state.units[id]
		if data["owner"] == country and state.holds_ground(id):
			var leaves: bool = not data["route"].is_empty() and state.friendly(country, data["route"][0])
			var where: int = data["route"].back() if leaves else data["province"]
			result[where] = mini(result.get(where, 1 << 30), state.eta_hours(id) if leaves else 0)
	return result


## Whether a gun that goes to a province finds a division there, or soon after. Where it stands, whether one comes before it
## could be with another: on the road it is as alone as here.
static func _meets(state: GameState, gun: int, province: int, company: Dictionary) -> bool:
	if not company.has(province):
		return false
	var here: int = state.units[gun]["province"]
	var walks: Array = [province] if province != here else company.keys().filter(func(p: int) -> bool: return company[p] <= COMPANY_SOON)
	var km: float = walks.map(func(p: int) -> float: return state.distance_km(here, p)).min() if not walks.is_empty() else INF
	return company[province] <= maxf(COMPANY_SOON, km / state.km_per_hour(gun))


## Works on the first target not taken yet, never on a later one. Returns the divisions it doesn't need.
static func _attack(state: GameState, army: Dictionary, idle: Array[int], by_hand: bool) -> Array[int]:
	var country: String = army["owner"]
	army["waits"] = []
	if army["plan"].is_empty():
		state.halt_plan(army["id"], "done", 0)
		return idle
	var target: int = army["plan"][0]
	var bases: Array = state.neighbours(target).filter(state.is_behind_front.bind(army))
	if bases.is_empty() or not state.at_war(country, state.controller_of(target)):
		state.halt_plan(army["id"], "unreachable", target)
		return idle
	var free: Array[int] = idle.duplicate()
	var company: Dictionary = _company(state, country)
	var batteries: Dictionary = routes_of_guns(state, army, target, bases)
	var step: int = _work_on(state, army, free, target, bases, batteries)
	if step == GATHERING:
		batteries = routes_of_guns(state, army, target, bases, false)
	if step != TOO_WEAK:
		for id: int in batteries:
			if army["units"].has(id) and (step != GATHERING and batteries[id].size() == 1 or _meets(state, id, batteries[id][-1], company)):
				state.shell(id, target, batteries[id])
	match step:
		ATTACKING:
			_join(state, army, free, target)
		TOO_WEAK:
			if by_hand and state.armies.values().any(func(other: Dictionary) -> bool: return not other["attacking"] and _shares_target(other, army)):
				return []  # time to start the other army too, until the next run
			var all: Array[int] = assault(state, army)
			var mine: Array[int] = all.filter(army["units"].has)
			army["waits"] = all.filter(func(id: int) -> bool: return not state.is_idle(id))
			if not mine.is_empty() and not mine.any(state.attacking) and reachable(state, mine, bases).is_empty():
				state.halt_plan(army["id"], "unreachable", target)
			elif army["waits"].is_empty():
				state.halt_plan(army["id"], "too_weak", target)
	if army["attacking"] and step in [GATHERING, TOO_WEAK]:
		for id: int in army["units"]:
			var data: Dictionary = state.units[id]
			if state.is_artillery(id) and data["shelling"] == target and data["route"].is_empty() and not army["detached"].has(id) and not state.in_battle(id) \
					and not _meets(state, id, data["province"], company):
				_go_back(state, id, posts(state, country, COMPANY_SOON))
	return free


## The guns of an assault that are to shell a target and don't yet -> their route to the nearest province next to it where
## they meet another division, or to any next to it when there is none yet (ADR-036). For an attack that can start
## now, or once they have shelled, those next to the target stay, even alone.
static func routes_of_guns(state: GameState, army: Dictionary, target: int, bases: Array, now: bool = true) -> Dictionary:
	var result: Dictionary = {}
	if Odds.garrison(state, target, army["owner"]).is_empty():
		return result
	var company: Dictionary = _company(state, army["owner"])
	for id: int in assault(state, army, true):
		var here: bool = now and state.units[id]["route"].is_empty() and bases.has(state.units[id]["province"])
		var alone: bool = not here and state.units[id]["route"].is_empty() and not _meets(state, id, state.units[id]["province"], company)
		if (state.units[id]["shelling"] != target or alone) and not state.in_battle(id):
			var manned: Array = bases.filter(func(p: int) -> bool: return _meets(state, id, p, company) or here and p == state.units[id]["province"])
			var route: PackedInt32Array = route_to_nearest(state, id, bases if manned.is_empty() else manned)
			if not route.is_empty():
				result[id] = route
	return result


## The guns a plan counts on for a target -> hours until they shell it.
static func support(state: GameState, army: Dictionary, target: int, batteries: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for id: int in batteries:
		result[id] = ceili(state.route_hours(state.units[id]["type"], batteries[id]))
	result.merge(Odds.artillery_on(state, target, army["units"][0], army["owner"]))
	for id: int in result.keys():
		if result[id] > GUNS_WAIT:
			result.erase(id)
	return result


## Attacks a target when the odds of those next to it are good (Odds), the first that are enough arriving together.
## Counts the armies that attack it too (assault): each gives orders only to its own divisions, on the same forecasts.
## Calls in divisions from elsewhere until the odds are strong, and doesn't wait for those that need long. Takes the
## divisions it uses, or keeps ready, out of free. Counts the artillery on the target and the batteries on their way, and
## waits when the odds will be good once they have shelled it. The army remembers which units it waits for (ADR-034).
static func _work_on(state: GameState, army: Dictionary, free: Array[int], target: int, bases: Array, batteries: Dictionary) -> int:
	var defenders: Dictionary = Odds.standing(state, target, army["owner"])
	var against: Dictionary = state.opposition(defenders.keys())
	var there: Array[Array] = []  # [hours, weakness, id] of those attacking, on their way in, or ready next to the target
	var gathering: Array[int] = []  # on their way to a province next to it
	var away: Array[Array] = []  # [km, id] of those elsewhere that can be called in
	var sent: Array[int] = []
	for id: int in assault(state, army):
		var route: Array = state.units[id]["route"]
		if not route.is_empty() and route.back() == target:
			sent.append(id)
			there.append([state.hours_to(id, target), -state.attack_power(id, target, against), id])
		elif state.is_idle(id):
			if bases.has(state.units[id]["province"]):
				there.append([state.hours_to(id, target), -state.attack_power(id, target, against), id])
			else:
				away.append([state.distance_km(state.units[id]["province"], target), id])
		elif not route.is_empty() and bases.has(route.back()):
			gathering.append(id)
	there.sort()
	away.sort()
	var ready: Array = there.map(func(entry: Array) -> int: return entry[2])
	var guns: Dictionary = support(state, army, target, batteries)
	var allies: Dictionary = Odds.allies(state, target, army["owner"])
	# The forecast for these divisions, with the allies that attack already: they wait for each other, unless the attack is under way.
	var odds: Callable = func(ids: Array, shelling: Dictionary) -> Dictionary:
		var arrivals: Dictionary = allies.duplicate()
		for id: int in ids:
			arrivals[id] = 0 if sent.is_empty() else _hours(state, id, target)
		return Odds.forecast(state, target, arrivals, defenders, ids.filter(func(id: int) -> bool: return not sent.has(id)), shelling)
	var enough: Callable = func(ids: Array) -> bool: return Odds.is_good(odds.call(ids, guns))
	var strong: Callable = func(ids: Array) -> bool: return Odds.is_strong(odds.call(ids, guns))
	var good_after_shelling: Callable = func(ids: Array) -> bool:
		if guns.is_empty() or ids.is_empty():
			return false
		var at_once: Callable = func(all: Array) -> Dictionary: return all.reduce(func(sum: Dictionary, id: int) -> Dictionary: return sum.merged({id: 0}), {})
		return Odds.is_good(Odds.forecast(state, target, at_once.call(ids).merged(allies), defenders, ids, at_once.call(guns.keys()), GameState.SHELLING_LIMIT))
	var expected: Dictionary = {} if ready.is_empty() else odds.call(ready, guns)
	var good: bool = Odds.is_good(expected)
	var needed: Array = _fewest(ready, enough) if good else ready
	if not Odds.is_strong(expected) and (not good or sent.is_empty()):
		var called: Array = reachable(state, away.map(func(entry: Array) -> int: return entry[1]), bases)
		var before: Array = ready + gathering
		if not called.is_empty() and (gathering.is_empty() or not strong.call(before)) and (enough.call(before + called) or good_after_shelling.call(before + called)):
			for id: int in _fewest(called, func(ids: Array) -> bool: return strong.call(before + ids)):
				gathering.append(id)
				if free.has(id):
					free.erase(id)
					state.set_route(id, route_to_nearest(state, id, bases))
	var soon: Array = gathering.filter(func(id: int) -> bool: return state.eta_hours(id) <= SOON) + guns.keys().filter(func(id: int) -> bool: return guns[id] > 0 and guns[id] <= SOON)
	if good and sent.is_empty() and expected["attackers_left"] < SAFE_LEFT and not soon.is_empty():
		good = false
		army["waits"] = soon
	# Guns take no losses, so with them a battle can seem worth it until every division is worn out.
	if not good and not sent.is_empty() and not guns.is_empty() and odds.call(ready, {})["odds"] == "poor":
		_pull_back(state, army, target, expected["odds"] != "poor")
		return GATHERING
	# A battle under way gets help as long as it will be won.
	if good or not sent.is_empty() and expected["won"]:
		var longest: float = needed.map(func(id: int) -> float: return state.hours_to(id, target)).max()
		for id: int in needed:
			if free.has(id):
				free.erase(id)
				if state.hours_to(id, target) > longest - Ai.EVERY_HOURS:
					state.set_route(id, PackedInt32Array([state.units[id]["province"], target]), true)
		return ATTACKING
	if not sent.is_empty() and Odds.is_hopeless(state, target, army["owner"]):
		_pull_back(state, army, target)
		return GATHERING
	if sent.is_empty() and gathering.is_empty() and not good_after_shelling.call(ready):
		return TOO_WEAK
	if sent.is_empty() and army["waits"].is_empty():
		gathering.sort_custom(func(a: int, b: int) -> bool: return state.eta_hours(a) < state.eta_hours(b))
		army["waits"] = guns.keys() if gathering.is_empty() else _fewest(gathering, func(ids: Array) -> bool: return enough.call(ready + ids))
	for id: int in ready:
		free.erase(id)
	return SHELLING if Odds.is_good(expected) or good_after_shelling.call(ready) else GATHERING


## The first of these divisions that are enough together; all of them when they aren't.
static func _fewest(ids: Array, enough: Callable) -> Array:
	var low := 1
	var high: int = ids.size()
	while low < high:
		var middle: int = (low + high) / 2
		if enough.call(ids.slice(0, middle)):
			high = middle
		else:
			low = middle + 1
	return ids.slice(0, low)


## Hours until a division can join an attack under way: over its route, or in a straight line when it still needs one.
static func _hours(state: GameState, unit: int, target: int) -> float:
	var data: Dictionary = state.units[unit]
	if data["route"].has(target) or state.neighbours(target).has(data["province"]):
		return state.hours_to(unit, target)
	return state.distance_km(data["province"], target) / state.km_per_hour(unit)


## Sends the divisions next to the target that the attack doesn't need along too, so that it is over sooner. As many as
## there are taken provinces without a division stay behind.
static func _join(state: GameState, army: Dictionary, free: Array[int], target: int) -> void:
	var against: Dictionary = state.opposition(Odds.garrison(state, target, army["owner"]))
	var extra: Array[Array] = []  # [hours, weakness, id]
	for id: int in free:
		if state.neighbours(target).has(state.units[id]["province"]):
			extra.append([state.hours_to(id, target), -state.attack_power(id, target, against), id])
	extra.sort()
	var going: Array = extra.map(func(e: Array) -> int: return e[2])
	var empty: int = covered(state, army).filter(func(p: int) -> bool:
		return state.owner_of(p) == army["front"] and not state.units.values().any(func(u: Dictionary) -> bool:
			return u["owner"] == army["owner"] and state.holds_ground(u["id"]) and (u["route"].back() if not u["route"].is_empty() else u["province"]) == p and not going.has(u["id"]))).size()
	for entry: Array in extra.slice(0, maxi(0, extra.size() - empty)):
		free.erase(entry[2])
		state.set_route(entry[2], PackedInt32Array([state.units[entry[2]]["province"], target]), true)


## Pulls the army out of battles that turned hopeless, also after its plan stopped. A running plan judges its own
## target, as it knows who else is coming.
static func _break_off(state: GameState, army: Dictionary) -> void:
	var targets: Dictionary = {}
	for id: int in army["units"]:
		if state.attacking(id) and not army["detached"].has(id):
			targets[state.units[id]["route"][0]] = true
	if army["attacking"]:
		targets.erase(army["plan"][0])
	for target: int in targets:
		# attacking() also holds for a division leaving an attacked province for the next of its own.
		if state.at_war(army["owner"], state.controller_of(target)) and Odds.is_hopeless(state, target, army["owner"]):
			_pull_back(state, army, target, Odds.at(state, target, army["owner"])["odds"] != "poor")


static func _pull_back(state: GameState, army: Dictionary, target: int, without_guns: bool = false) -> void:
	var fighting: Array = army["units"].filter(func(id: int) -> bool:
		return state.attacking(id) and state.units[id]["route"][0] == target and not army["detached"].has(id))
	if not fighting.is_empty():
		state.report_broken_off(army["id"], target, without_guns)
	for id: int in fighting:
		state.set_route(id, PackedInt32Array([state.units[id]["province"]]))


## Those of these divisions that can march to one of these provinces over friendly ground.
static func reachable(state: GameState, ids: Array, bases: Array) -> Array:
	var from: Dictionary = {}  # province -> whether there is a way
	return ids.filter(func(id: int) -> bool:
		var here: int = state.route_start(id)
		if not from.has(here):
			from[here] = not route_to_nearest(state, id, bases).is_empty()
		return from[here])


## A division's route over friendly ground to the nearest of these provinces it can reach; empty if none.
static func route_to_nearest(state: GameState, unit: int, bases: Array) -> PackedInt32Array:
	var here: int = state.units[unit]["province"]
	var nearest: Array = bases.duplicate()
	nearest.sort_custom(func(a: int, b: int) -> bool:
		return state.distance_km(here, a) < state.distance_km(here, b) or (state.distance_km(here, a) == state.distance_km(here, b) and a < b))
	for base: int in nearest:
		var route: PackedInt32Array = state.route_for(unit, base, GameState.Ground.FRIENDLY)
		if not route.is_empty():
			return route
	return PackedInt32Array()
