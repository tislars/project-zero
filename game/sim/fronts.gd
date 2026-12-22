class_name Fronts
extends RefCounted
## Armies with a front (ADR-022) spread over their country's side of the border, more divisions where more
## enemy strength stands. They use the AI's rating and spreading. With a plan running, they also attack
## its provinces one after another, in the order drawn (ADR-031).

## Attackers already fighting pull back below these odds. Lower than Ai.BREAK_OFF_ODDS, as an attack may start at even odds.
const RETREAT_ODDS := 0.75
## Ground taken from the enemy needs more divisions than one's own: that is where it counterattacks (ADR-021).
const TAKEN_THREAT := 2.0
enum {ATTACKING, GATHERING, TOO_WEAK}


static func run(state: GameState) -> void:
	for army: int in state.armies:
		var data: Dictionary = state.armies[army]
		if data["front"].is_empty():
			continue
		if state.is_defeated(data["front"]) or border(state, data["owner"], data["front"]).is_empty():
			state.end_front(army)
		else:
			if covered(state, data).is_empty():
				state.end_stretch(army)
			state.update_plan(army)
			_hold(state, data)


## The provinces a country controls next to ground another country controls.
static func border(state: GameState, country: String, enemy: String) -> Array[int]:
	return state.provinces_controlled_by(country).filter(func(p: int) -> bool:
		return state.neighbours(p).any(func(n: int) -> bool: return state.controller_of(n) == enemy))


## The provinces an army's front covers: those of its stretch that are on the border now, or without a stretch the
## whole border (ADR-028).
static func covered(state: GameState, army: Dictionary) -> Array[int]:
	var whole: Array[int] = border(state, army["owner"], army["front"])
	return whole if army["stretch"].is_empty() else whole.filter(army["stretch"].has)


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
	var threat: Dictionary = Ai.threat(state, country, [army["front"]], army["units"])
	var ground: Array[int] = covered(state, army)
	for province: int in threat:
		if not ground.has(province):
			threat[province] = 0.0
		elif state.owner_of(province) == army["front"]:
			threat[province] *= TAKEN_THREAT
	Ai.spread(state, country, idle, threat, Ai.headings(state, country))


## Works on the first target not taken yet, never on a later one. Returns the divisions it doesn't need.
static func _attack(state: GameState, army: Dictionary, idle: Array[int]) -> Array[int]:
	var country: String = army["owner"]
	if army["plan"].is_empty():
		state.halt_plan(army["id"], "done", 0)
		return idle
	var target: int = army["plan"][0]
	var bases: Array = state.neighbours(target).filter(func(p: int) -> bool: return state.controller_of(p) == country)
	if bases.is_empty() or not state.at_war(country, state.controller_of(target)):
		state.halt_plan(army["id"], "unreachable", target)
		return idle
	var free: Array[int] = idle.duplicate()
	var against: Dictionary = Ai.facing(state, target, [state.controller_of(target)])
	match _work_on(state, army, free, target, bases, against):
		ATTACKING:
			_join(state, army, free, target, against)
		TOO_WEAK:
			if not army["units"].any(func(id: int) -> bool: return not idle.has(id) and not army["detached"].has(id)):
				state.halt_plan(army["id"], "too_weak", target)
	return free


## Sends in as many divisions next to a target as good odds take, so that they arrive together. Calls in
## divisions from elsewhere when it needs them, and makes do with even odds when nobody else can come. Takes the
## divisions it uses, or keeps ready, out of free.
static func _work_on(state: GameState, army: Dictionary, free: Array[int], target: int, bases: Array, against: Dictionary) -> int:
	var guard: float = against["guard"]
	var enough: float = Ai.ATTACK_ODDS * guard
	var power := 0.0  # of those attacking, on their way in, or ready next to the target
	var gathering := 0.0  # of those on their way to a province next to it
	var committed := false
	var arrivals: Array[Array] = []  # [hours, -power, id] of those attacking, on their way in, or ready
	var away: Array[Array] = []  # [km, id] of those elsewhere that can be called in
	for id: int in army["units"]:
		if army["detached"].has(id):
			continue
		var route: Array = state.units[id]["route"]
		var underway: bool = not route.is_empty() and route.back() == target
		var strength: float = state.attack_power(id, target, against, not underway)
		if underway:
			committed = true
			arrivals.append([state.hours_to(id, target), -strength, id])
			power += strength
		elif free.has(id):
			if bases.has(state.units[id]["province"]):
				arrivals.append([state.hours_to(id, target), -strength, id])
				power += strength
			else:
				away.append([state.distance_km(state.units[id]["province"], target), id])
		elif not route.is_empty() and bases.has(route.back()):
			gathering += strength
	arrivals.sort()
	away.sort()
	var needed: Array[int] = []
	var together := 0.0
	var longest := 0.0
	for arrival: Array in arrivals:
		if together == 0.0 or together < enough:
			together -= arrival[1]
			longest = arrival[0]
			if free.has(arrival[2]):
				needed.append(arrival[2])
	var everyone: float = away.reduce(func(sum: float, entry: Array) -> float: return sum + state.attack_power(entry[1], target, against, true), power + gathering)
	if everyone < Ai.BREAK_OFF_ODDS * guard:
		away.clear()
	var coming: bool = gathering > 0.0
	for entry: Array in away:
		var id: int = entry[1]
		if (power + gathering == 0.0 or power + gathering < enough) and _gather(state, id, bases):
			free.erase(id)
			gathering += state.attack_power(id, target, against, true)
			coming = true
	if power > 0.0 and power >= (Ai.BREAK_OFF_ODDS * guard if committed or not coming else enough):
		for id: int in needed:
			free.erase(id)
			if state.hours_to(id, target) > longest - Ai.EVERY_HOURS:
				state.set_route(id, PackedInt32Array([state.units[id]["province"], target]), true)
		return ATTACKING
	if committed and power < RETREAT_ODDS * guard and _hopeless(state, army["owner"], target):
		_pull_back(state, army, target)
	elif committed or coming:
		for id: int in needed:
			free.erase(id)
	return GATHERING if committed or coming else TOO_WEAK


## Sends the divisions next to the target that the attack doesn't need along too, so that it is over sooner. As many as
## there are taken provinces without a division stay behind.
static func _join(state: GameState, army: Dictionary, free: Array[int], target: int, against: Dictionary) -> void:
	var extra: Array[Array] = []  # [hours, weakness, id]
	for id: int in free:
		if state.neighbours(target).has(state.units[id]["province"]):
			extra.append([state.hours_to(id, target), -state.attack_power(id, target, against, true), id])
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
		if state.at_war(army["owner"], state.controller_of(target)) and _hopeless(state, army["owner"], target):
			_pull_back(state, army, target)


## Whether all of a country's divisions attacking a province, or about to enter it, are too few to go on.
static func _hopeless(state: GameState, country: String, target: int) -> bool:
	var against: Dictionary = Ai.facing(state, target, [state.controller_of(target)])
	var power := 0.0
	for id: int in state.units:
		var unit: Dictionary = state.units[id]
		if unit["owner"] == country and not unit["route"].is_empty() and unit["route"][0] == target:
			power += state.attack_power(id, target, against)
	return power < RETREAT_ODDS * against["guard"]


static func _pull_back(state: GameState, army: Dictionary, target: int) -> void:
	var fighting: Array = army["units"].filter(func(id: int) -> bool:
		return state.attacking(id) and state.units[id]["route"][0] == target and not army["detached"].has(id))
	if not fighting.is_empty():
		state.report_broken_off(army["id"], target)
	for id: int in fighting:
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
