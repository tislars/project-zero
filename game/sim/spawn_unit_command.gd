class_name SpawnUnitCommand
extends RefCounted
## Puts a new division into a province; for the debug tools until production comes (M4).

var owner_tag: String
var province: int
var unit_type: String


func _init(p_owner: String, p_province: int, p_type: String = "infantry") -> void:
	owner_tag = p_owner
	province = p_province
	unit_type = p_type


## False, and nothing changes, for an unknown country, province or unit type.
func apply(state: GameState) -> bool:
	if not state.has_country(owner_tag) or not state.has_province(province) or not state.unit_types.has(unit_type):
		return false
	state.add_unit(owner_tag, province, unit_type)
	return true
