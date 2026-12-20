extends GutTest

const FIXTURE := "res://tests/fixtures/provinces_small.json"


func _state() -> GameState:
	return GameState.create(ProvinceIndex.load_from(FIXTURE), ["BEL", "NLD"] as Array[String])


func test_apply_sets_the_controller_and_keeps_the_owner() -> void:
	var state: GameState = _state()
	assert_true(SetControllerCommand.new(1, "BEL").apply(state))
	assert_eq(state.controller_of(1), "BEL")
	assert_eq(state.owner_of(1), "NLD")


func test_unknown_province_is_refused() -> void:
	var state: GameState = _state()
	assert_false(SetControllerCommand.new(7, "BEL").apply(state))
	assert_eq(state.controller_of(7), "")


func test_empty_tag_is_refused() -> void:
	var state: GameState = _state()
	assert_false(SetControllerCommand.new(1, "").apply(state))
	assert_eq(state.controller_of(1), "NLD")


func test_unknown_country_is_refused() -> void:
	var state: GameState = _state()
	assert_false(SetControllerCommand.new(1, "XXX").apply(state))
	assert_eq(state.controller_of(1), "NLD")
