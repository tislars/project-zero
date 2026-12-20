extends GutTest

const FIXTURE := "res://tests/fixtures/provinces_small.json"
const TAGS: Array[String] = ["BEL", "NLD"]


func _provinces() -> ProvinceIndex:
	return ProvinceIndex.load_from(FIXTURE)


func _state() -> GameState:
	return GameState.create(_provinces(), TAGS, 42)


func test_owner_and_controller_start_as_the_1939_country() -> void:
	var state: GameState = _state()
	assert_eq(state.owner_of(1), "NLD")
	assert_eq(state.controller_of(1), "NLD")
	assert_eq(state.owner_of(300), "BEL")


func test_unknown_province_has_no_owner() -> void:
	assert_eq(_state().owner_of(7), "")


func test_knows_its_countries() -> void:
	var state: GameState = _state()
	assert_true(state.has_country("NLD"))
	assert_false(state.has_country("DEU"))


func test_set_owner_changes_only_that_province_and_reports_it() -> void:
	var state: GameState = _state()
	watch_signals(state)
	state.set_owner(1, "BEL")
	assert_eq(state.owner_of(1), "BEL")
	assert_eq(state.controller_of(1), "NLD")
	assert_signal_emitted_with_parameters(state, "events", [[{"type": "owner_changed", "province": 1}]])


func test_set_controller_leaves_the_owner() -> void:
	var state: GameState = _state()
	watch_signals(state)
	state.set_controller(300, "NLD")
	assert_eq(state.controller_of(300), "NLD")
	assert_eq(state.owner_of(300), "BEL")
	assert_signal_emitted_with_parameters(state, "events", [[{"type": "controller_changed", "province": 300}]])


func test_setting_the_same_owner_reports_nothing() -> void:
	var state: GameState = _state()
	watch_signals(state)
	state.set_owner(1, "NLD")
	assert_signal_not_emitted(state, "events")


func test_starts_at_midnight_on_1_september_1939() -> void:
	var state: GameState = _state()
	assert_eq(state.hour, 0)
	assert_eq(GameState.date_of(state.hour), {"year": 1939, "month": 9, "day": 1, "hour": 0})


func test_tick_advances_one_hour_and_reports_it() -> void:
	var state: GameState = _state()
	watch_signals(state)
	var events: Array[Dictionary] = state.tick()
	assert_eq(state.hour, 1)
	assert_eq(events, [{"type": "time_changed", "hour": 1}] as Array[Dictionary])
	assert_signal_emitted_with_parameters(state, "events", [events])


func test_date_crosses_month_and_year_ends() -> void:
	assert_eq(GameState.date_of(29 * 24 + 23), {"year": 1939, "month": 9, "day": 30, "hour": 23})
	assert_eq(GameState.date_of(30 * 24), {"year": 1939, "month": 10, "day": 1, "hour": 0})
	assert_eq(GameState.date_of(122 * 24), {"year": 1940, "month": 1, "day": 1, "hour": 0})
	assert_eq(GameState.date_of((122 + 59) * 24), {"year": 1940, "month": 2, "day": 29, "hour": 0}, "1940 is a leap year")


func test_save_round_trip_through_json_text_is_lossless() -> void:
	var state: GameState = _state()
	state.set_controller(1, "BEL")
	state.set_owner(300, "NLD")
	for i: int in 30:
		state.tick()
	state.next_unit_id = 7
	var text: String = state.to_json()
	var loaded: GameState = GameState.from_json(text, _provinces())
	assert_eq(loaded.to_dict(), state.to_dict())
	assert_eq(loaded.controller_of(1), "BEL")
	assert_eq(loaded.owner_of(300), "NLD")
	assert_eq(loaded.hour, 30)
	assert_typeof(loaded.hour, TYPE_INT)
	assert_eq(loaded.rng_seed, 42)


func test_full_precision_floats_survive_the_round_trip() -> void:
	var state: GameState = _state()
	state.add_unit("NLD", 1)
	state.units[1]["progress_km"] = 35.0 / 3.0
	var loaded: GameState = GameState.from_json(state.to_json(), _provinces())
	assert_eq(loaded.units[1]["progress_km"], 35.0 / 3.0)
	assert_true(loaded.units.has(1), "unit IDs come back as ints")


func test_same_seed_and_ticks_give_the_same_save() -> void:
	var a: GameState = _state()
	var b: GameState = _state()
	for i: int in 100:
		a.tick()
		b.tick()
	assert_eq(a.to_json(), b.to_json())


func test_the_player_country_is_saved() -> void:
	var provinces := ProvinceIndex.load_from("res://tests/fixtures/provinces_small.json")
	var state := GameState.create(provinces, ["BEL", "NLD"] as Array[String])
	assert_eq(state.player, "")
	state.player = "NLD"
	assert_eq(GameState.from_json(state.to_json(), provinces).player, "NLD")
