class_name Fronts
extends RefCounted
## Armies with a front (ADR-022) spread over their country's side of the border, more divisions where more
## enemy strength stands. They use the AI's rating and spreading. With a plan running, they also attack
## its provinces one after another.

## Attackers already fighting pull back below these odds. Lower than Ai.BREAK_OFF_ODDS, as an attack may start at even odds.
const RETREAT_ODDS := 0.75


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
	Ai.spread(state, country, idle, Ai.threat(state, country, [army["front"]]), Ai.headings(state, country))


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
	var waiting := false  # for divisions still marching or fighting elsewhere
	var longest := 0.0  # hours until the last one arrives
	for id: int in army["units"]:
		if idle.has(id) or army["detached"].has(id):
			continue
		var route: Array = state.units[id]["route"]
		if not route.is_empty() and route.back() == target:
			committed = true
			power += state.attack_power(id, target)
			longest = maxf(longest, state.eta_hours(id))
		else:
			waiting = true
			if not route.is_empty() and bases.has(route.back()):
				gathering += state.attack_power(id, target)
	# Those next to the target first, the strongest in front, then the nearest.
	var in_order: Array[int] = idle.duplicate()
	in_order.sort_custom(func(a: int, b: int) -> bool: return _rank(state, a, target, bases) < _rank(state, b, target, bases))
	var ready: Array[int] = []
	var sent: Array[int] = []
	for id: int in in_order:
		var strength: float = state.attack_power(id, target)
		if bases.has(state.units[id]["province"]):
			if power == 0.0 or power < enough:
				ready.append(id)
				power += strength
				longest = maxf(longest, state.hours_to(id, target))
		elif power + gathering == 0.0 or power + gathering < enough:
			if _gather(state, id, bases):
				sent.append(id)
				gathering += strength
	waiting = waiting or not sent.is_empty()
	if power > 0.0 and power >= (Ai.BREAK_OFF_ODDS * guard if committed or not waiting else enough):
		for id: int in ready:
			if state.hours_to(id, target) > longest - Ai.EVERY_HOURS:
				state.set_route(id, PackedInt32Array([state.units[id]["province"], target]))
	elif committed and power < RETREAT_ODDS * guard and _hopeless(state, country, target):
		_pull_back(state, army, target)
	elif not committed and not waiting:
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


## Sorts divisions for an attack: [away from it, weakness or distance, id].
static func _rank(state: GameState, unit: int, target: int, bases: Array) -> Array:
	var here: int = state.units[unit]["province"]
	return [0, -state.attack_power(unit, target), unit] if bases.has(here) else [1, state.distance_km(here, target), unit]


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
