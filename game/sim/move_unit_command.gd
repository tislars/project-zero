class_name MoveUnitCommand
extends RefCounted
## Orders a unit to march to a province along the fastest route. A unit on the march finishes the leg it
## is on first (ADR-017); an order to the province it stands in, with no leg underway, stops it. Artillery sent to the
## enemy shells it from the province next to it, and marches there first if it has to (ADR-035).

var unit: int
var destination: int


func _init(p_unit: int, p_destination: int) -> void:
	unit = p_unit
	destination = p_destination


## False, and nothing changes, for an unknown unit or a destination it can't reach without crossing
## neutral ground, or for artillery next to a province without enemies.
func apply(state: GameState) -> bool:
	if not state.units.has(unit):
		return false
	if state.is_artillery(unit) and state.has_province(destination) and _is_target(state):
		return _shell(state)
	var route: PackedInt32Array = state.route_for(unit, destination)
	if route.is_empty():
		return false
	state.detach(unit)
	state.set_route(unit, route)
	return true


func _is_target(state: GameState) -> bool:
	var country: String = state.units[unit]["owner"]
	return state.can_enter(country, destination) and (state.controller_of(destination) != country or state.enemies_in(country, destination))


func _shell(state: GameState) -> bool:
	var country: String = state.units[unit]["owner"]
	var start: int = state.route_start(unit)
	var route := PackedInt32Array([start])
	if state.neighbours(destination).has(start) and state.controller_of(start) == country:
		if not state.enemies_in(country, destination):
			return false
	else:
		route = Fronts.route_to_nearest(state, unit, state.neighbours(destination).filter(func(p: int) -> bool: return state.controller_of(p) == country))
	if route.is_empty():
		return false
	state.detach(unit)
	state.shell(unit, destination, route)
	return true
