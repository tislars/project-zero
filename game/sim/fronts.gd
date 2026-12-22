class_name Fronts
extends RefCounted
## Armies with a front (ADR-022) spread over their country's side of the border, more divisions where more
## enemy strength stands. They use the AI's rating and spreading. With a plan running, they also attack
## its provinces one after another.

## Attackers already fighting pull back below these odds. Lower than Ai.BREAK_OFF_ODDS, as an attack may start at even odds.
const RETREAT_ODDS := 0.75
## Ground taken from the enemy needs more divisions than one's own: that is where it counterattacks (ADR-021).
const TAKEN_THREAT := 2.0


static func run(state: GameState) -> void:
	for army: int in state.armies:
		var data: Dictionary = state.armies[army]
		if data["front"].is_empty():
			continue
		if state.is_defeated(data["front"]) or border(state, data["owner"], data["front"]).is_empty():
			state.end_front(army)
		else:
			_hold(state, data)


## The provinces a country controls next to ground another country controls.
static func border(state: GameState, country: String, enemy: String) -> Array[int]:
	return state.provinces_controlled_by(country).filter(func(p: int) -> bool:
		return state.neighbours(p).any(func(n: int) -> bool: return state.controller_of(n) == enemy))


## Attacks when a plan is running, and spreads the divisions that aren't needed for it over the front.
static func _hold(state: GameState, army: Dictionary) -> void:
	var country: String = army["owner"]
	var idle: Array[int] = []
	for id: int in army["units"]:
		if state.is_idle(id) and not army["detached"].has(id):
			idle.append(id)
	if army["attacking"]:
		idle = _attack(state, army, idle)
	_break_off(state, army)
	var threat: Dictionary = Ai.threat(state, country, [army["front"]])
	for province: int in threat:
		if state.owner_of(province) == army["front"]:
			threat[province] *= TAKEN_THREAT
	Ai.spread(state, country, idle, threat, Ai.headings(state, country))


## Works on the first target not taken yet: gathers divisions next to it until the odds are good, or until
## everyone who can come is there and they are at least even, and sends them in so that they arrive together.
## Returns the divisions left over.
static func _attack(state: GameState, army: Dictionary, idle: Array[int]) -> Array[int]:
	var country: String = army["owner"]
	while not army["plan"].is_empty() and state.controller_of(army["plan"][0]) == country:
		state.drop_target(army["id"])
	if army["plan"].is_empty():
		state.halt_plan(army["id"], "done", 0)
		return idle
	var target: int = army["plan"][0]
	var bases: Array = state.neighbours(target).filter(func(p: int) -> bool: return state.controller_of(p) == country)
	if bases.is_empty() or not state.at_war(country, state.controller_of(target)):
		state.halt_plan(army["id"], "unreachable", target)
		return idle
	var guard: float = Ai.guard(state, target, [state.controller_of(target)])
	var enough: float = Ai.ATTACK_ODDS * guard
	var power := 0.0  # of those attacking, on their way in, or ready next to the target
	var gathering := 0.0  # of those on their way to a province next to it
	var committed := false
	var coming := false  # someone is on its way to a province next to it
	var busy := false  # someone is marching or fighting elsewhere
	var arrivals: Array[Array] = []  # [hours, -power, id] of those attacking, on their way in, or ready
	for id: int in army["units"]:
		if army["detached"].has(id):
			continue
		var route: Array = state.units[id]["route"]
		var underway: bool = not route.is_empty() and route.back() == target
		var strength: float = state.attack_power(id, target, not underway)
		if idle.has(id):
			if bases.has(state.units[id]["province"]):
				arrivals.append([state.hours_to(id, target), -strength, id])
				power += strength
		elif underway:
			committed = true
			arrivals.append([float(state.eta_hours(id)), -strength, id])
			power += strength
		else:
			busy = true
			if not route.is_empty() and bases.has(route.back()):
				coming = true
				gathering += strength
	arrivals.sort()
	# The first to arrive that are enough together go in at the same time. The others follow as they come, but as
	# many as there are taken provinces without a division stay behind.
	var first := 0.0
	var longest := 0.0
	var ready: Array[int] = []
	var extra: Array[int] = []
	for arrival: Array in arrivals:
		var id: int = arrival[2]
		if first == 0.0 or first < enough:
			first -= arrival[1]
			longest = arrival[0]
		elif idle.has(id):
			extra.append(id)
		if idle.has(id):
			ready.append(id)
	var empty: int = border(state, country, army["front"]).filter(func(p: int) -> bool:
		return state.owner_of(p) == army["front"] and not state.units.values().any(func(u: Dictionary) -> bool:
			return u["owner"] == country and (u["route"].back() if not u["route"].is_empty() else u["province"]) == p and not ready.has(u["id"]))).size()
	for id: int in extra.slice(maxi(0, extra.size() - empty)):
		ready.erase(id)
	# Reinforcements from elsewhere, the nearest first.
	var sent: Array[int] = []
	var away: Array = idle.filter(func(id: int) -> bool: return not bases.has(state.units[id]["province"])).map(func(id: int) -> Array: return [state.distance_km(state.units[id]["province"], target), id])
	away.sort()
	for entry: Array in away:
		if (power + gathering == 0.0 or power + gathering < enough) and _gather(state, entry[1], bases):
			sent.append(entry[1])
			gathering += state.attack_power(entry[1], target, true)
	coming = coming or not sent.is_empty()
	if power > 0.0 and power >= (Ai.BREAK_OFF_ODDS * guard if committed or not coming else enough):
		for id: int in ready:
			if state.hours_to(id, target) > longest - Ai.EVERY_HOURS:
				state.set_route(id, PackedInt32Array([state.units[id]["province"], target]), true)
	elif committed and power < RETREAT_ODDS * guard and _hopeless(state, country, target):
		_pull_back(state, army, target)
	elif not committed and not coming and not busy:
		state.halt_plan(army["id"], "too_weak", target)
	return idle.filter(func(id: int) -> bool: return not ready.has(id) and not sent.has(id))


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
		if state.at_war(army["owner"], state.controller_of(target)) and _hopeless(state, army["owner"], target):
			_pull_back(state, army, target)


## Whether all of a country's divisions attacking a province, or about to enter it, are too few to go on.
static func _hopeless(state: GameState, country: String, target: int) -> bool:
	var power := 0.0
	for id: int in state.units:
		var unit: Dictionary = state.units[id]
		if unit["owner"] == country and not unit["route"].is_empty() and unit["route"][0] == target:
			power += state.attack_power(id, target)
	return power < RETREAT_ODDS * Ai.guard(state, target, [state.controller_of(target)])


static func _pull_back(state: GameState, army: Dictionary, target: int) -> void:
	for id: int in army["units"]:
		if state.attacking(id) and state.units[id]["route"][0] == target and not army["detached"].has(id):
			state.set_route(id, PackedInt32Array([state.units[id]["province"]]))


## Sends a division over its own country's ground to the nearest province next to the target.
static func _gather(state: GameState, unit: int, bases: Array) -> bool:
	var route: PackedInt32Array = route_to_nearest(state, unit, bases)
	if route.is_empty():
		return false
	state.set_route(unit, route)
	return true


## A division's route over its own country's ground to the nearest of these provinces it can reach; empty if none.
static func route_to_nearest(state: GameState, unit: int, bases: Array) -> PackedInt32Array:
	var here: int = state.units[unit]["province"]
	var nearest: Array = bases.duplicate()
	nearest.sort_custom(func(a: int, b: int) -> bool:
		return state.distance_km(here, a) < state.distance_km(here, b) or (state.distance_km(here, a) == state.distance_km(here, b) and a < b))
	for base: int in nearest:
		var route: PackedInt32Array = state.route_for(unit, base, true)
		if not route.is_empty():
			return route
	return PackedInt32Array()
