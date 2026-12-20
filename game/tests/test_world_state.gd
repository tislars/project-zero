extends GutTest

const FIXTURE := "res://tests/fixtures/provinces_small.json"


func _state() -> WorldState:
	return WorldState.from_provinces(ProvinceIndex.load_from(FIXTURE))


func test_owner_and_controller_start_as_the_1939_country() -> void:
	var state: WorldState = _state()
	assert_eq(state.owner_of(1), "NLD")
	assert_eq(state.controller_of(1), "NLD")
	assert_eq(state.owner_of(300), "BEL")


func test_unknown_province_has_no_owner() -> void:
	assert_eq(_state().owner_of(7), "")


func test_set_owner_changes_only_that_province_and_reports_it() -> void:
	var state: WorldState = _state()
	watch_signals(state)
	state.set_owner(1, "BEL")
	assert_eq(state.owner_of(1), "BEL")
	assert_eq(state.owner_of(300), "BEL")
	assert_eq(state.controller_of(1), "NLD")
	assert_signal_emitted_with_parameters(state, "owner_changed", [1])


func test_set_controller_leaves_the_owner() -> void:
	var state: WorldState = _state()
	watch_signals(state)
	state.set_controller(300, "NLD")
	assert_eq(state.controller_of(300), "NLD")
	assert_eq(state.owner_of(300), "BEL")
	assert_signal_emitted_with_parameters(state, "controller_changed", [300])


func test_setting_the_same_owner_reports_nothing() -> void:
	var state: WorldState = _state()
	watch_signals(state)
	state.set_owner(1, "NLD")
	assert_signal_not_emitted(state, "owner_changed")
