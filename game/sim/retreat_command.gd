class_name RetreatCommand
extends RefCounted
## Pulls all of a country's divisions out of the battle for a province: attackers walk back to where they came
## from, defenders leave for a neighbouring province. Those of other countries fight on. An order by hand (ADR-022).

var country: String
var province: int


func _init(p_country: String, p_province: int) -> void:
	country = p_country
	province = p_province


## False, and nothing changes, when none of the country's divisions fight there or they have nowhere to go.
func apply(state: GameState) -> bool:
	var leaving: Dictionary = refuges(state, country, province)
	state.together(func() -> void:
		for id: int in leaving:
			state.detach(id)
			var here: int = state.units[id]["province"]
			if here == province:
				state.fall_back(id, leaving[id])
			else:
				state.set_route(id, PackedInt32Array([here] if leaving[id] == here else [here, leaving[id]])))
	return not leaving.is_empty()


## Where each of the country's divisions in the battle would go: division -> province. Those without a
## friendly province next door are left out.
static func refuges(state: GameState, p_country: String, p_province: int) -> Dictionary:
	var battle: Dictionary = state.battle(p_province)
	var result: Dictionary = {}
	for id: int in battle.get("attackers", []) + battle.get("defenders", []):
		if state.units[id]["owner"] == p_country:
			var to: int = _refuge(state, id, p_province)
			if to != 0:
				result[id] = to
	return result


## A friendly province next to the unit: where it stands if it attacks from there, else one it is already on its way
## to, else the nearest, rather one that isn't under attack and rather its own than an ally's.
static func _refuge(state: GameState, unit: int, battle: int) -> int:
	var here: int = state.units[unit]["province"]
	var owner: String = state.units[unit]["owner"]
	if here != battle and state.friendly(owner, here):
		return here
	var route: Array = state.units[unit]["route"]
	if state.units[unit]["progress_km"] > 0.0 and state.friendly(owner, route[0]):
		return route[0]
	var near: Array = state.neighbours(here).filter(func(p: int) -> bool: return state.friendly(owner, p))
	var rank: Callable = func(p: int) -> Array: return [state.battle_at(p), state.controller_of(p) != owner, state.distance_km(here, p), p]
	near.sort_custom(func(a: int, b: int) -> bool: return rank.call(a) < rank.call(b))
	return 0 if near.is_empty() else near[0]
