class_name Fronts
extends RefCounted
## Armies with a front (ADR-022) spread over their country's side of the border, more divisions where more
## enemy strength stands. They use the AI's rating and spreading. With a plan running, they also attack
## its provinces one after another, in the order drawn (ADR-031).

## A plan attacks at good odds (ADR-034), but waits for divisions that will be next to the target within this many hours…
const SOON := 48.0
## …unless it is expected to keep this share of its strength without them.
const SAFE_LEFT := 0.9
## Ground taken from the enemy needs more divisions than one's own: that is where it counterattacks (ADR-021).
const TAKEN_THREAT := 2.0
enum {ATTACKING, GATHERING, TOO_WEAK}


static func run(state: GameState) -> void:
	for army: int in state.armies:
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
			_hold(state, data)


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


## Attacks when a plan is running, and spreads the divisions that aren't needed for it over the front.
static func _hold(state: GameState, army: Dictionary) -> void:
	var country: String = army["owner"]
	var idle: Array[int] = []
	for id: int in army["units"]:
		if state.is_idle(id) and not army["detached"].has(id):
			idle.append(id)
	if army["attacking"]:
		# Artillery stays out of plans and holds the front (ADR-035).
		var attackers: Dictionary = army.duplicate()
		attackers["units"] = army["units"].filter(func(id: int) -> bool: return not state.is_artillery(id))
		var guns: Array[int] = idle.filter(state.is_artillery)
		idle = _attack(state, attackers, idle.filter(attackers["units"].has))
		idle.append_array(guns)
	_break_off(state, army)
	var threat: Dictionary = Ai.threat(state, country, [army["front"]], army["units"], covered(state, army))
	for province: int in threat:
		if state.owner_of(province) == army["front"]:
			threat[province] *= TAKEN_THREAT
	Ai.spread(state, country, idle, threat, Ai.headings(state, country), 0, GameState.Ground.FRIENDLY)


## Works on the first target not taken yet, never on a later one. Returns the divisions it doesn't need.
static func _attack(state: GameState, army: Dictionary, idle: Array[int]) -> Array[int]:
	var country: String = army["owner"]
	if army["plan"].is_empty():
		state.halt_plan(army["id"], "done", 0)
		return idle
	var target: int = army["plan"][0]
	var bases: Array = state.neighbours(target).filter(func(p: int) -> bool: return state.friendly(country, p))
	if bases.is_empty() or not state.at_war(country, state.controller_of(target)):
		state.halt_plan(army["id"], "unreachable", target)
		return idle
	var free: Array[int] = idle.duplicate()
	match _work_on(state, army, free, target, bases):
		ATTACKING:
			_join(state, army, free, target)
		TOO_WEAK:
			if not army["units"].any(func(id: int) -> bool: return not idle.has(id) and not army["detached"].has(id)):
				state.halt_plan(army["id"], "too_weak", target)
	return free


## Attacks a target when the odds of those next to it are good (Odds), the first that are enough arriving together.
## Calls in divisions from elsewhere until the odds are strong, and doesn't wait for those that need long. Takes the
## divisions it uses, or keeps ready, out of free.
static func _work_on(state: GameState, army: Dictionary, free: Array[int], target: int, bases: Array) -> int:
	var defenders: Dictionary = Odds.standing(state, target, army["owner"])
	var against: Dictionary = state.opposition(defenders.keys())
	var there: Array[Array] = []  # [hours, weakness, id] of those attacking, on their way in, or ready next to the target
	var gathering: Array[int] = []  # on their way to a province next to it
	var away: Array[Array] = []  # [km, id] of those elsewhere that can be called in
	var sent: Array[int] = []
	for id: int in army["units"]:
		if army["detached"].has(id):
			continue
		var route: Array = state.units[id]["route"]
		if not route.is_empty() and route.back() == target:
			sent.append(id)
			there.append([state.hours_to(id, target), -state.attack_power(id, target, against), id])
		elif free.has(id):
			if bases.has(state.units[id]["province"]):
				there.append([state.hours_to(id, target), -state.attack_power(id, target, against), id])
			else:
				away.append([state.distance_km(state.units[id]["province"], target), id])
		elif not route.is_empty() and bases.has(route.back()):
			gathering.append(id)
	there.sort()
	away.sort()
	var ready: Array = there.map(func(entry: Array) -> int: return entry[2])
	var allies: Dictionary = Odds.allies(state, target, army["owner"])
	# The forecast for these divisions, with the allies that attack already: they wait for each other, unless the attack is under way.
	var odds: Callable = func(ids: Array) -> Dictionary:
		var arrivals: Dictionary = allies.duplicate()
		for id: int in ids:
			arrivals[id] = 0 if sent.is_empty() else _hours(state, id, target)
		return Odds.forecast(state, target, arrivals, defenders, ids.filter(func(id: int) -> bool: return not sent.has(id)))
	var enough: Callable = func(ids: Array) -> bool: return Odds.is_good(odds.call(ids))
	var strong: Callable = func(ids: Array) -> bool: return Odds.is_strong(odds.call(ids))
	var expected: Dictionary = {} if ready.is_empty() else odds.call(ready)
	var good: bool = Odds.is_good(expected)
	var needed: Array = _fewest(ready, enough) if good else ready
	if not Odds.is_strong(expected) and (not good or sent.is_empty()):
		var called: Array = away.map(func(entry: Array) -> int: return entry[1])
		var before: Array = ready + gathering
		if not called.is_empty() and (gathering.is_empty() or not strong.call(before)) and enough.call(before + called):
			for id: int in _fewest(called, func(ids: Array) -> bool: return strong.call(before + ids)):
				if _gather(state, id, bases):
					free.erase(id)
					gathering.append(id)
	if good and sent.is_empty() and expected["attackers_left"] < SAFE_LEFT and gathering.any(func(id: int) -> bool: return state.eta_hours(id) <= SOON):
		good = false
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
	elif not sent.is_empty() or not gathering.is_empty():
		for id: int in ready:
			free.erase(id)
	return GATHERING if not sent.is_empty() or not gathering.is_empty() else TOO_WEAK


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
			return u["owner"] == army["owner"] and (u["route"].back() if not u["route"].is_empty() else u["province"]) == p and not going.has(u["id"]))).size()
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
			_pull_back(state, army, target)


static func _pull_back(state: GameState, army: Dictionary, target: int) -> void:
	var fighting: Array = army["units"].filter(func(id: int) -> bool:
		return state.attacking(id) and state.units[id]["route"][0] == target and not army["detached"].has(id))
	if not fighting.is_empty():
		state.report_broken_off(army["id"], target)
	for id: int in fighting:
		state.set_route(id, PackedInt32Array([state.units[id]["province"]]))


## Sends a division over friendly ground to the nearest province next to the target.
static func _gather(state: GameState, unit: int, bases: Array) -> bool:
	var route: PackedInt32Array = route_to_nearest(state, unit, bases)
	if route.is_empty():
		return false
	state.set_route(unit, route)
	return true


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
