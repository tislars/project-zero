class_name WorldState
extends RefCounted
## Who owns and who controls each province, by country tag. Owner is the legal owner; controller is
## who holds it now, and differs while a province is occupied.

signal owner_changed(province: int)
signal controller_changed(province: int)

var _owner: Dictionary[int, String] = {}
var _controller: Dictionary[int, String] = {}


static func from_provinces(provinces: ProvinceIndex) -> WorldState:
	var state := WorldState.new()
	for id: int in provinces.ids():
		var tag: String = provinces.get_province(id)["country_1939"]
		state._owner[id] = tag
		state._controller[id] = tag
	return state


func owner_of(province: int) -> String:
	return _owner.get(province, "")


func controller_of(province: int) -> String:
	return _controller.get(province, "")


func set_owner(province: int, tag: String) -> void:
	if _owner.get(province) != tag:
		_owner[province] = tag
		owner_changed.emit(province)


func set_controller(province: int, tag: String) -> void:
	if _controller.get(province) != tag:
		_controller[province] = tag
		controller_changed.emit(province)
