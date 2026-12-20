class_name BuildUnitCommand
extends RefCounted
## Orders a division from a factory (ADR-019): paid at once, built when its build time is up.

var country: String
var province: int
var unit_type: String


func _init(p_country: String, p_province: int, p_type: String) -> void:
	country = p_country
	province = p_province
	unit_type = p_type


## False, and nothing changes, unless state.can_build allows it.
func apply(state: GameState) -> bool:
	if not state.can_build(country, province, unit_type):
		return false
	state.queue_build(country, province, unit_type)
	return true
