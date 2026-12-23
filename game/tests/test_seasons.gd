extends GutTest
## Seasons (ADR-047): the date sets how fast divisions march and recover.

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const EAST := 4
const OCTOBER := 30 * 24
const DECEMBER := 91 * 24
const MARCH := 182 * 24
const MAY := 243 * 24


func _state(at_hour: int = 0) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String], 7)
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	state.hour = at_hour
	return state


func _ticks_to_arrive(state: GameState, id: int) -> int:
	var began: int = state.hour
	while not state.is_idle(id):
		state.tick()
	return state.hour - began


func test_the_date_sets_the_season() -> void:
	var state: GameState = _state()
	for change: Array in [[0, "dry", OCTOBER], [OCTOBER - 1, "dry", OCTOBER], [OCTOBER, "mud", DECEMBER], [DECEMBER, "winter", MARCH], [MARCH - 1, "winter", MARCH], [MARCH, "mud", MAY], [MAY, "dry", OCTOBER + 366 * 24], [OCTOBER, "mud", DECEMBER], [0, "dry", OCTOBER]]:
		state.hour = change[0]
		assert_eq([state.season, state.season_ends], [change[1], change[2]], "hour %d" % change[0])
	assert_eq(GameState.date_of(MAY), {"year": 1940, "month": 5, "day": 1, "hour": 0})


func test_a_loaded_game_has_the_season_of_its_date() -> void:
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(_state(DECEMBER + 5).to_dict())), ProvinceIndex.load_from(FIXTURE))
	assert_eq([loaded.season, loaded.season_ends], ["winter", MARCH])


func test_the_season_slows_each_type_down() -> void:
	var state: GameState = _state()
	for unit_type: String in state.unit_types:
		var id: int = state.add_unit("NLD", WEST, unit_type)
		state.hour = 0
		var dry: float = state.km_per_hour(id)
		state.hour = OCTOBER
		assert_almost_eq(state.km_per_hour(id) / dry, 0.8 if unit_type in ["motorised", "armour", "armoured_car"] else 0.9, 0.0001, unit_type)
		state.hour = DECEMBER
		assert_almost_eq(state.km_per_hour(id) / dry, 0.75, 0.0001, unit_type)


func test_a_march_arrives_when_it_was_said_to() -> void:
	for unit_type: String in ["infantry", "armour"]:
		for start: int in [0, OCTOBER, DECEMBER, OCTOBER - 1, OCTOBER - 2, OCTOBER - 30, DECEMBER - 30, MARCH - 30, MAY - 30]:
			var state: GameState = _state(start)
			var id: int = state.add_unit("NLD", WEST, unit_type)
			MoveUnitCommand.new(id, EAST).apply(state)
			var hours: int = state.eta_hours(id)
			assert_eq(_ticks_to_arrive(state, id), hours, "%s from hour %d" % [unit_type, start])


func test_a_change_on_the_way_slows_only_what_is_left() -> void:
	var hours: Array = [0, OCTOBER - 30, OCTOBER].map(func(start: int) -> int:
		var state: GameState = _state(start)
		var id: int = state.add_unit("NLD", WEST, "armour")
		MoveUnitCommand.new(id, EAST).apply(state)
		return state.eta_hours(id))
	assert_gt(hours[1], hours[0])
	assert_lt(hours[1], hours[2])


func test_the_time_left_never_goes_up_on_the_way() -> void:
	var state: GameState = _state(OCTOBER - 20)
	var id: int = state.add_unit("NLD", WEST, "armour")
	MoveUnitCommand.new(id, EAST).apply(state)
	var left: int = state.eta_hours(id)
	while not state.is_idle(id):
		state.tick()
		assert_eq(state.eta_hours(id), left - 1)
		left -= 1


func test_winter_halves_recovery_and_halves_it_again_in_mountains() -> void:
	var state: GameState = _state(OCTOBER)
	assert_almost_eq(state.recovery(WEST), GameState.RECOVERY_PER_HOUR, 0.0001, "mud doesn't matter")
	state.hour = DECEMBER
	assert_almost_eq(state.recovery(WEST), GameState.RECOVERY_PER_HOUR / 2.0, 0.0001)
	var id: int = state.add_unit("NLD", WEST)
	state.units[id]["strength"] = 50.0
	state.tick()
	assert_almost_eq(state.units[id]["strength"], 50.0 + GameState.RECOVERY_PER_HOUR / 2.0, 0.0001)
	state._provinces.get_province(WEST)["terrain"] = "mountains"
	assert_almost_eq(state.recovery(WEST), GameState.RECOVERY_PER_HOUR / 4.0, 0.0001)


func test_skipping_to_the_next_season_moves_only_the_date() -> void:
	var state: GameState = _state(5)
	var id: int = state.add_unit("NLD", WEST)
	watch_signals(state)
	SkipSeasonCommand.new().apply(state)
	assert_eq([state.hour, state.season], [OCTOBER, "mud"])
	assert_signal_emitted_with_parameters(state, "events", [[{"type": "time_changed", "hour": OCTOBER}]])
	assert_eq(state.units[id]["province"], WEST)
