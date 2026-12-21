class_name Fronts
extends RefCounted
## Armies with a front (ADR-022) spread over their country's side of the border, more divisions where more
## enemy strength stands. They use the AI's rating and spreading. With a plan running, they also attack
## its provinces one after another.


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
	Ai.spread(state, country, idle, Ai.threat(state, country, [army["front"]]), Ai.headings(state, country))


## Works on the first target not taken yet: gathers divisions next to it until the odds are good, or until
## everyone is there and they are at least even, and sends them in together. Returns the divisions left over.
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
	var guard: float = Ai.guard(state, target, [army["front"]])
	var coming := 0.0
	var walking := false
	for id: int in army["units"]:
		var route: Array = state.units[id]["route"]
		if not idle.has(id) and not route.is_empty() and not army["detached"].has(id):
			if route.back() == target:
				coming += state.attack_power(id, target)
			elif bases.has(route.back()):
				walking = true
	# Those next to the target first, then the nearest.
	var by_distance: Array[int] = idle.duplicate()
	by_distance.sort_custom(func(a: int, b: int) -> bool:
		var a_far: float = 0.0 if bases.has(state.units[a]["province"]) else state.distance_km(state.units[a]["province"], target)
		var b_far: float = 0.0 if bases.has(state.units[b]["province"]) else state.distance_km(state.units[b]["province"], target)
		return a_far < b_far or (a_far == b_far and a < b))
	var ready: Array[int] = []
	var sent: Array[int] = []
	var power: float = coming
	for id: int in by_distance:
		if power >= Ai.ATTACK_ODDS * guard and (power > 0.0 or not ready.is_empty()):
			break
		if bases.has(state.units[id]["province"]):
			ready.append(id)
		elif _gather(state, id, bases, country):
			sent.append(id)
		else:
			continue
		power += state.attack_power(id, target)
	if power >= Ai.ATTACK_ODDS * guard or not walking:
		if power < Ai.BREAK_OFF_ODDS * guard or power == 0.0:
			if coming == 0.0:
				state.halt_plan(army["id"], "too_weak", target)
		elif sent.is_empty():
			for id: int in ready:
				state.set_route(id, PackedInt32Array([state.units[id]["province"], target]))
	return idle.filter(func(id: int) -> bool: return not ready.has(id) and not sent.has(id))


## Sends a division over its own country's ground to the nearest province next to the target.
static func _gather(state: GameState, unit: int, bases: Array, country: String) -> bool:
	var here: int = state.units[unit]["province"]
	var nearest: Array = bases.duplicate()
	nearest.sort_custom(func(a: int, b: int) -> bool:
		return state.distance_km(here, a) < state.distance_km(here, b) or (state.distance_km(here, a) == state.distance_km(here, b) and a < b))
	for base: int in nearest:
		var route: PackedInt32Array = state.route_for(unit, base)
		if not route.is_empty() and Array(route).all(func(p: int) -> bool: return state.controller_of(p) == country):
			state.set_route(unit, route)
			return true
	return false
