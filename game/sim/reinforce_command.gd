class_name ReinforceCommand
extends RefCounted
## Sends the nearest idle divisions that aren't in an army to a battle: as many as it takes for good odds, at
## least one and at most MAX_SENT at a time.

const MAX_SENT := 3

var country: String
var province: int


func _init(p_country: String, p_province: int) -> void:
	country = p_country
	province = p_province


## False, and nothing changes, when the country isn't in a battle there or has nobody to send.
func apply(state: GameState) -> bool:
	var sent: Dictionary = choose(state, country, province)
	for id: int in sent:
		state.set_route(id, sent[id])
	return not sent.is_empty()


## The divisions that would go, nearest first, and their routes. To an attack they march over own ground until
## they are next to the province.
static func choose(state: GameState, p_country: String, p_province: int) -> Dictionary:
	var result: Dictionary = {}
	if not state.battle(p_province).get("losses", {}).has(p_country):
		return result
	var defending: bool = state.controller_of(p_province) == p_country
	var bases: Array = state.neighbours(p_province).filter(func(p: int) -> bool: return state.controller_of(p) == p_country)
	var routes: Dictionary = {}
	var hours: Dictionary = {}
	for id: int in state.units:
		if state.units[id]["owner"] != p_country or not state.is_idle(id) or state.army_of(id) != 0:
			continue
		var route: PackedInt32Array = state.route_for(id, p_province, true) if defending else Fronts.route_to_nearest(state, id, bases)
		if not route.is_empty():
			if not defending:
				route.append(p_province)
			routes[id] = route
			hours[id] = state.route_hours(state.units[id]["type"], Array(route))
	var nearest: Array = routes.keys()
	nearest.sort_custom(func(a: int, b: int) -> bool: return hours[a] < hours[b] or (hours[a] == hours[b] and a < b))
	var battle: Dictionary = Odds.at(state, p_province, p_country)
	for id: int in nearest.slice(0, MAX_SENT):
		result[id] = routes[id]
		battle["defenders" if defending else "attackers"][id] = hours[id]
		if Odds.forecast(state, p_province, battle["attackers"], battle["defenders"])["odds"] == ("poor" if defending else "good"):
			break
	return result
