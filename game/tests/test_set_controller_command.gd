extends GutTest

const FIXTURE := "res://tests/fixtures/provinces_small.json"


func _state() -> WorldState:
	return WorldState.from_provinces(ProvinceIndex.load_from(FIXTURE))


func test_apply_sets_the_controller_and_keeps_the_owner() -> void:
	var state: WorldState = _state()
	assert_true(SetControllerCommand.new(1, "BEL").apply(state))
	assert_eq(state.controller_of(1), "BEL")
	assert_eq(state.owner_of(1), "NLD")


func test_unknown_province_is_refused() -> void:
	var state: WorldState = _state()
	assert_false(SetControllerCommand.new(7, "BEL").apply(state))
	assert_eq(state.controller_of(7), "")


func test_empty_tag_is_refused() -> void:
	var state: WorldState = _state()
	assert_false(SetControllerCommand.new(1, "").apply(state))
	assert_eq(state.controller_of(1), "NLD")
