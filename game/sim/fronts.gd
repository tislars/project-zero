class_name Fronts
extends RefCounted
## Armies with a front (ADR-022) spread over their country's side of the border, more divisions where more
## enemy strength stands. They use the AI's rating and spreading. With a plan running, they also attack
## its provinces, as many at once as they are strong enough for.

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
		idle = _attack(state, army, idle)
	_break_off(state, army)
	var threat: Dictionary = Ai.threat(state, country, [army["front"]])
	var defenders: Dictionary = Ai.headings(state, country)
	var ground: Array[int] = covered(state, army)
	for province: int in threat:
		if not ground.has(province):
			threat[province] = 0.0
		elif state.owner_of(province) == army["front"]:
			threat[province] *= TAKEN_THREAT
	if army["attacking"]:
		# It only fills gaps, so that most stand ready for the next target, and makes no new ones.
		var staying: Dictionary = defenders.duplicate()
		idle = idle.filter(func(id: int) -> bool:
			var here: int = state.units[id]["province"]
			if threat.get(here, 0.0) == 0.0:
				return true
			staying[here] -= 1
			return staying[here] > 0)
		for province: int in threat:
			if defenders.get(province, 0) > 0:
				threat[province] = 0.0
	Ai.spread(state, country, idle, threat, defenders)


## Works on the plan's targets in order: divisions the first one doesn't need attack the next ones beside them where
## they are strong enough. Those left over join an attack next to them. Returns the divisions that stay.
static func _attack(state: GameState, army: Dictionary, idle: Array[int]) -> Array[int]:
	var country: String = army["owner"]
	for target: int in army["plan"].duplicate():
		if state.controller_of(target) == country:
			state.drop_target(army["id"], target)
	if army["plan"].is_empty():
		state.halt_plan(army["id"], "done", 0)
		return idle
	var free: Array[int] = idle.duplicate()
	var attacked: Array[int] = []
	var reachable := false
	var working := false
	for target: int in army["plan"]:
		var bases: Array = state.neighbours(target).filter(func(p: int) -> bool: return state.controller_of(p) == country)
		if bases.is_empty() or not state.at_war(country, state.controller_of(target)):
			continue
		match _work_on(state, army, free, target, bases, not reachable):
			ATTACKING:
				attacked.append(target)
				working = true
			GATHERING:
				working = true
		reachable = true
	if not reachable:
		state.halt_plan(army["id"], "unreachable", army["plan"][0])
	elif not working and not army["units"].any(func(id: int) -> bool: return not idle.has(id) and not army["detached"].has(id)):
		state.halt_plan(army["id"], "too_weak", army["plan"][0])
	else:
		_join(state, army, free, attacked)
	return free


## Sends in as many divisions next to a target as good odds take, so that they arrive together. Only the first target
## calls in divisions from elsewhere, and makes do with even odds when nobody else can come. Takes the divisions it
## uses, or keeps ready, out of free.
static func _work_on(state: GameState, army: Dictionary, free: Array[int], target: int, bases: Array, first: bool) -> int:
	var guard: float = Ai.guard(state, target, [state.controller_of(target)])
	var enough: float = Ai.ATTACK_ODDS * guard
	var power := 0.0  # of those attacking, on their way in, or ready next to the target
	var gathering := 0.0  # of those on their way to a province next to it
	var committed := false
	var arrivals: Array[Array] = []  # [hours, -power, id] of those attacking, on their way in, or ready
	var away: Array[Array] = []  # [km, id] of those elsewhere that the first target can call in
	for id: int in army["units"]:
		if army["detached"].has(id):
			continue
		var route: Array = state.units[id]["route"]
		var underway: bool = not route.is_empty() and route.back() == target
		var strength: float = state.attack_power(id, target, not underway)
		if underway:
			committed = true
			arrivals.append([state.hours_to(id, target), -strength, id])
			power += strength
		elif free.has(id):
			if bases.has(state.units[id]["province"]):
				arrivals.append([state.hours_to(id, target), -strength, id])
				power += strength
			elif first:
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
	var everyone: float = away.reduce(func(sum: float, entry: Array) -> float: return sum + state.attack_power(entry[1], target, true), power + gathering)
	if everyone < Ai.BREAK_OFF_ODDS * guard:
		away.clear()
	var coming: bool = gathering > 0.0
	for entry: Array in away:
		var id: int = entry[1]
		if (power + gathering == 0.0 or power + gathering < enough) and _gather(state, id, bases):
			free.erase(id)
			gathering += state.attack_power(id, target, true)
			coming = true
	if power > 0.0 and power >= (Ai.BREAK_OFF_ODDS * guard if committed or first and not coming else enough):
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


## Sends the divisions no target needs along to the first one attacked next to them, so that it is over sooner. As
## many as there are taken provinces without a division stay behind.
static func _join(state: GameState, army: Dictionary, free: Array[int], attacked: Array[int]) -> void:
	var extra: Array[Array] = []  # [place in the plan, hours, weakness, id, target]
	for id: int in free:
		for i: int in attacked.size():
			if state.neighbours(attacked[i]).has(state.units[id]["province"]):
				extra.append([i, state.hours_to(id, attacked[i]), -state.attack_power(id, attacked[i], true), id, attacked[i]])
				break
	extra.sort()
	var going: Array = extra.map(func(e: Array) -> int: return e[3])
	var empty: int = covered(state, army).filter(func(p: int) -> bool:
		return state.owner_of(p) == army["front"] and not state.units.values().any(func(u: Dictionary) -> bool:
			return u["owner"] == army["owner"] and (u["route"].back() if not u["route"].is_empty() else u["province"]) == p and not going.has(u["id"]))).size()
	for entry: Array in extra.slice(0, maxi(0, extra.size() - empty)):
		free.erase(entry[3])
		state.set_route(entry[3], PackedInt32Array([state.units[entry[3]]["province"], entry[4]]), true)


## Pulls the army out of battles that turned hopeless, also after its plan stopped. A running plan judges its own
## targets, as it knows who else is coming.
static func _break_off(state: GameState, army: Dictionary) -> void:
	var targets: Dictionary = {}
	for id: int in army["units"]:
		if state.attacking(id) and not army["detached"].has(id):
			targets[state.units[id]["route"][0]] = true
	if army["attacking"]:
		for target: int in army["plan"]:
			targets.erase(target)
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
