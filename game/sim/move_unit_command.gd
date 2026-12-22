class_name MoveUnitCommand
extends RefCounted
## Orders a unit to march to a province along the fastest route. A unit on the march finishes the leg it
## is on first (ADR-017); an order to the province it stands in, with no leg underway, stops it.

var unit: int
var destination: int


func _init(p_unit: int, p_destination: int) -> void:
	unit = p_unit
	destination = p_destination


## False, and nothing changes, for an unknown unit or a destination it can't reach without crossing
## neutral ground.
func apply(state: GameState) -> bool:
	if not state.units.has(unit):
		return false
	var route: PackedInt32Array = state.route_for(unit, destination)
	if route.is_empty():
		return false
	state.detach(unit)
	state.set_route(unit, route)
	return true
