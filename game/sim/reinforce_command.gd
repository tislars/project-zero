class_name ReinforceCommand
extends RefCounted
## Sends the nearest idle divisions that aren't in an army to a battle: as many as it takes for good odds, at
## least one and at most MAX_SENT at a time. Artillery only helps to defend, and scouts don't come.

const MAX_SENT := 3

var country: String
var province: int


func _init(p_country: String, p_province: int) -> void:
	country = p_country
	province = p_province


## False, and nothing changes, when the country isn't in a battle there or has nobody to send.
func apply(state: GameState) -> bool:
	var sent: Dictionary = choose(state, country, province)
	state.together(func() -> void:
		for id: int in sent:
			state.set_route(id, sent[id]))
	return not sent.is_empty()


## The divisions that would go, shortest march first, and their routes: over friendly ground until they are in the province,
## or next to it when an enemy controls it.
static func choose(state: GameState, p_country: String, p_province: int) -> Dictionary:
	var result: Dictionary = {}
	if not state.fights(p_country, p_province):
		return result
	var ours: bool = state.friendly(p_country, p_province)
	var bases: Array = state.neighbours(p_province).filter(func(p: int) -> bool: return state.friendly(p_country, p))
	# No route is shorter than the straight line at full speed, so those further off than the best routes need none.
	var at_least: Dictionary = {}
	for id: int in state.units:
		if state.units[id]["owner"] == p_country and state.is_idle(id) and state.army_of(id) == 0 and (state.holds_ground(id) or ours and state.is_artillery(id)):
			at_least[id] = state.distance_km(state.units[id]["province"], p_province) * 24.0 / state.unit_types[state.units[id]["type"]]["speed_km_day"]
	var nearest: Array = []  # [hours, division, route]
	for id: int in _by_value(at_least):
		if nearest.size() == MAX_SENT and at_least[id] > nearest.back()[0]:
			break
		var route: PackedInt32Array = state.route_for(id, p_province, GameState.Ground.FRIENDLY) if ours else Fronts.route_to_nearest(state, id, bases)
		if not route.is_empty():
			if not ours:
				route.append(p_province)
			nearest.append([state.route_hours(state.units[id]["type"], Array(route)), id, route])
			nearest.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
			nearest = nearest.slice(0, MAX_SENT)
	var defending: bool = Odds.defends(state, p_province, p_country)
	var battle: Dictionary = Odds.at(state, p_province, p_country)
	for march: Array in nearest:
		result[march[1]] = march[2]
		battle["defenders" if defending else "attackers"][march[1]] = hours(state, march[1], march[2], defending)
		if Odds.forecast(state, p_province, battle["attackers"], battle["defenders"], [], battle["guns"])["odds"] == ("poor" if defending else "good"):
			break
	return result


## How long a division takes to join the battle at the end of a route: attackers fight at the border.
static func hours(state: GameState, unit: int, route: PackedInt32Array, defending: bool) -> float:
	var type: String = state.units[unit]["type"]
	return state.route_hours(type, Array(route)) if defending else state.attack_hours(type, Array(route))


static func _by_value(values: Dictionary) -> Array:
	var keys: Array = values.keys()
	keys.sort_custom(func(a: int, b: int) -> bool: return values[a] < values[b] or (values[a] == values[b] and a < b))
	return keys
