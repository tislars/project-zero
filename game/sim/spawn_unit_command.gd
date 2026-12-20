class_name SpawnUnitCommand
extends RefCounted
## Puts a new infantry division into a province; for the debug tools until production comes (M4).

var owner_tag: String
var province: int


func _init(p_owner: String, p_province: int) -> void:
	owner_tag = p_owner
	province = p_province


## False, and nothing changes, for an unknown country or province.
func apply(state: GameState) -> bool:
	if not state.has_country(owner_tag) or not state.has_province(province):
		return false
	state.add_unit(owner_tag, province)
	return true
