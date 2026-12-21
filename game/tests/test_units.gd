extends GutTest

const KM_PER_HOUR := 40.0 / 24.0  # infantry

const FIXTURE := "res://tests/fixtures/route_graph.json"
const TAGS: Array[String] = ["NLD", "BEL"]
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5


func _state() -> GameState:
	return GameState.create(ProvinceIndex.load_from(FIXTURE), TAGS, 7)


func _spawn(state: GameState, province: int = WEST) -> int:
	assert_true(SpawnUnitCommand.new("NLD", province).apply(state))
	return state.next_unit_id - 1


func test_spawn_creates_an_infantry_division_with_the_next_id() -> void:
	var state: GameState = _state()
	watch_signals(state)
	var id: int = _spawn(state)
	assert_eq(id, 1)
	assert_eq(state.units[id]["owner"], "NLD")
	assert_eq(state.units[id]["type"], "infantry")
	assert_eq(state.units[id]["province"], WEST)
	assert_signal_emitted_with_parameters(state, "events", [[{"type": "unit_spawned", "unit": 1}]])
	assert_eq(_spawn(state), 2)


func test_spawn_refuses_an_unknown_country_or_province() -> void:
	var state: GameState = _state()
	assert_false(SpawnUnitCommand.new("XXX", WEST).apply(state))
	assert_false(SpawnUnitCommand.new("NLD", 99).apply(state))
	assert_true(state.units.is_empty())


func test_move_sets_the_route_and_marches_forty_km_a_day() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	assert_true(MoveUnitCommand.new(id, EAST).apply(state))
	assert_eq(state.units[id]["route"], [SOUTH, EAST])
	for i: int in 24:
		state.tick()
	assert_almost_eq(state.units[id]["progress_km"], 40.0, 0.001)
	assert_eq(state.units[id]["province"], WEST)


func test_entering_a_province_carries_the_leftover_km() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	MoveUnitCommand.new(id, EAST).apply(state)
	var leg: float = Vector2(100, -10).length()
	var ticks: int = ceili(leg / KM_PER_HOUR)
	for i: int in ticks:
		state.tick()
	assert_eq(state.units[id]["province"], SOUTH)
	assert_eq(state.units[id]["route"], [EAST])
	assert_almost_eq(state.units[id]["progress_km"], ticks * KM_PER_HOUR - leg, 0.001)


func test_arrival_reports_moves_and_ends_the_route() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	MoveUnitCommand.new(id, EAST).apply(state)
	var seen: Array[Dictionary] = []
	for i: int in 200:
		seen.append_array(state.tick())
	assert_eq(state.units[id]["province"], EAST)
	assert_eq(state.units[id]["route"], [])
	assert_eq(state.units[id]["progress_km"], 0.0)
	var unit_events: Array = seen.filter(func(e: Dictionary) -> bool: return e["type"] not in ["time_changed", "resources_changed"])
	assert_eq(unit_events, [
		{"type": "unit_moved", "unit": id, "province": SOUTH},
		{"type": "unit_moved", "unit": id, "province": EAST},
		{"type": "unit_arrived", "unit": id},
	])


func test_one_tick_moving_several_units_emits_one_list() -> void:
	var state: GameState = _state()
	var a: int = _spawn(state)
	var b: int = _spawn(state, EAST)
	MoveUnitCommand.new(a, SOUTH).apply(state)
	MoveUnitCommand.new(b, SOUTH).apply(state)
	for i: int in 60:  # both legs are 100.5 km, done on tick 61
		state.tick()
	watch_signals(state)
	var events: Array[Dictionary] = state.tick()
	assert_eq(get_signal_emit_count(state, "events"), 1)
	assert_eq(events.size(), 5, "time, then two units moved and arrived")


func test_eta_counts_the_hours_left() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	assert_eq(state.eta_hours(id), 0)
	MoveUnitCommand.new(id, EAST).apply(state)
	var km: float = Vector2(100, -10).length() * 2.0
	assert_eq(state.eta_hours(id), ceili(km / KM_PER_HOUR))
	state.tick()
	assert_eq(state.eta_hours(id), ceili((km - KM_PER_HOUR) / KM_PER_HOUR))


func test_a_new_order_replaces_the_route() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	MoveUnitCommand.new(id, EAST).apply(state)
	for i: int in 10:
		state.tick()
	var progress: float = state.units[id]["progress_km"]
	MoveUnitCommand.new(id, SOUTH).apply(state)
	assert_eq(state.units[id]["route"], [SOUTH])
	assert_eq(state.units[id]["progress_km"], progress, "it finishes the leg it is on")
	MoveUnitCommand.new(id, NORTH).apply(state)
	assert_eq(state.units[id]["route"], [SOUTH, WEST, NORTH], "first to South, then on from there")
	assert_eq(state.units[id]["progress_km"], progress)


func test_ordering_a_standing_unit_to_its_own_province_keeps_it_there() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	assert_true(MoveUnitCommand.new(id, WEST).apply(state))
	assert_eq(state.units[id]["route"], [])
	for i: int in 10:
		state.tick()
	assert_eq(state.units[id]["province"], WEST)


func test_a_marching_unit_sent_home_finishes_its_leg_and_comes_back() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	MoveUnitCommand.new(id, EAST).apply(state)
	state.tick()
	assert_true(MoveUnitCommand.new(id, WEST).apply(state))
	assert_eq(state.units[id]["route"], [SOUTH, WEST])
	assert_eq(state.eta_hours(id), ceili((Vector2(100, -10).length() * 2.0 - KM_PER_HOUR) / KM_PER_HOUR))


func test_invalid_moves_are_refused() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	assert_false(MoveUnitCommand.new(99, EAST).apply(state), "unknown unit")
	assert_false(MoveUnitCommand.new(id, ISLAND).apply(state), "no route")
	assert_false(MoveUnitCommand.new(id, 99).apply(state), "unknown province")
	assert_eq(state.units[id]["route"], [])


func test_march_is_deterministic() -> void:
	var a: GameState = _state()
	var b: GameState = _state()
	for state: GameState in [a, b]:
		MoveUnitCommand.new(_spawn(state), EAST).apply(state)
		MoveUnitCommand.new(_spawn(state, NORTH), SOUTH).apply(state)
		for i: int in 500:
			state.tick()
	assert_eq(a.to_json(), b.to_json())


func test_save_round_trip_keeps_a_unit_mid_march() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	MoveUnitCommand.new(id, EAST).apply(state)
	for i: int in 70:
		state.tick()
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.to_dict(), state.to_dict())
	assert_typeof(loaded.units[id]["province"], TYPE_INT)
	assert_typeof(loaded.units[id]["route"][0], TYPE_INT)
	for i: int in 200:
		state.tick()
		loaded.tick()
	assert_eq(loaded.to_json(), state.to_json(), "a loaded game carries on exactly the same")


func test_amsterdam_to_paris_takes_eleven_to_thirteen_days() -> void:
	var provinces: ProvinceIndex = ProvinceIndex.load_from("res://data/provinces.json")
	var state := _at_war_through_belgium(provinces)
	var amsterdam: int = _city(provinces, "Amsterdam")
	var paris: int = _city(provinces, "Paris")
	SpawnUnitCommand.new("NLD", amsterdam).apply(state)
	assert_true(MoveUnitCommand.new(1, paris).apply(state))
	var hours := 0
	while state.units[1]["province"] != paris and hours < 24 * 20:
		state.tick()
		hours += 1
	assert_eq(state.units[1]["province"], paris)
	assert_between(hours / 24.0, 11.0, 13.0)


func _city(provinces: ProvinceIndex, name: String) -> int:
	for id: int in provinces.ids():
		var city: Variant = provinces.get_province(id)["city"]
		if city is Dictionary and city["name"] == name:
			return id
	return 0


func test_leg_fraction_tells_the_view_how_far_along_the_leg_a_unit_is() -> void:
	var state: GameState = _state()
	var id: int = _spawn(state)
	assert_eq(state.leg_fraction(id), 0.0)
	MoveUnitCommand.new(id, SOUTH).apply(state)
	for i: int in 30:
		state.tick()
	var leg: float = Vector2(100, -10).length()
	assert_almost_eq(state.leg_fraction(id), 30.0 * KM_PER_HOUR / leg, 0.0001)
	assert_almost_eq(state.leg_fraction(id, 0.5), 30.5 * KM_PER_HOUR / leg, 0.0001)


## Amsterdam to Paris runs through Belgium, so the Dutch need to be at war with Belgium and France.
func _at_war_through_belgium(provinces: ProvinceIndex) -> GameState:
	var state := GameState.create(provinces, ["NLD", "BEL", "FRA"] as Array[String])
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	DeclareWarCommand.new("NLD", "FRA").apply(state)
	return state


func _state_with(terrain: Dictionary[int, String]) -> GameState:
	var provinces := ProvinceIndex.load_from(FIXTURE)
	for province: int in terrain:
		provinces.get_province(province)["terrain"] = terrain[province]
	return GameState.create(provinces, TAGS, 7)


func test_a_route_goes_around_mountains_when_that_is_faster() -> void:
	var state: GameState = _state_with({SOUTH: "mountains"})
	var id: int = _spawn(state)
	assert_true(MoveUnitCommand.new(id, EAST).apply(state))
	assert_eq(state.units[id]["route"], [NORTH, EAST])


func test_each_unit_type_gets_its_own_fastest_route() -> void:
	# Through the city South is the short way; only armour is slowed enough by it to go around.
	var state: GameState = _state_with({SOUTH: "city"})
	state.unit_types = state.unit_types.duplicate(true)
	state.unit_types["armour"]["terrain"]["city"]["speed"] = 0.3
	state._build_routers()
	SpawnUnitCommand.new("NLD", WEST, "infantry").apply(state)
	SpawnUnitCommand.new("NLD", WEST, "armour").apply(state)
	assert_eq(state.route_for(1, EAST), PackedInt32Array([WEST, SOUTH, EAST]))
	assert_eq(state.route_for(2, EAST), PackedInt32Array([WEST, NORTH, EAST]))


func test_the_province_entered_sets_the_speed_and_the_eta_is_right() -> void:
	for terrain: String in ["plains", "hills", "mountains"]:
		var state: GameState = _state_with({EAST: terrain})
		var id: int = _spawn(state)
		MoveUnitCommand.new(id, EAST).apply(state)
		var eta: int = state.eta_hours(id)
		for i: int in eta - 1:
			state.tick()
		assert_eq(state.units[id]["province"], SOUTH, "%s: not there an hour early" % terrain)
		assert_eq(state.eta_hours(id), 1, terrain)
		state.tick()
		assert_eq(state.units[id]["province"], EAST, terrain)
