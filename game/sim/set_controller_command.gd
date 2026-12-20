class_name SetControllerCommand
extends RefCounted
## Hands control of a province to a country, e.g. after a conquest. The owner stays.

var province: int
var tag: String


func _init(p_province: int, p_tag: String) -> void:
	province = p_province
	tag = p_tag


## False, and nothing changes, for an unknown province or country.
func apply(state: GameState) -> bool:
	if not state.has_country(tag) or state.owner_of(province).is_empty():
		return false
	state.set_controller(province, tag)
	return true
