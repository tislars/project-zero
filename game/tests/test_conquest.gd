extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5


## The fixture's provinces are all Dutch; West is the capital. Belgium is at war with the Netherlands.
func _state() -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL", "FRA"] as Array[String])
	state.capitals["NLD"] = WEST
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	return state


func test_entering_an_enemy_province_takes_control() -> void:
	var state: GameState = _state()
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	state.set_controller(EAST, "BEL")
	assert_true(MoveUnitCommand.new(1, SOUTH).apply(state))
	var seen: Array[Dictionary] = []
	for i: int in 70:
		seen.append_array(state.tick())
	assert_eq(state.controller_of(SOUTH), "BEL")
	assert_eq(state.owner_of(SOUTH), "NLD", "occupied, not annexed")
	assert_true(seen.has({"type": "controller_changed", "province": SOUTH}))


func test_entering_your_own_occupied_province_liberates_it() -> void:
	var state: GameState = _state()
	state.set_controller(SOUTH, "BEL")
	SpawnUnitCommand.new("NLD", WEST).apply(state)
	MoveUnitCommand.new(1, SOUTH).apply(state)
	for i: int in 70:
		state.tick()
	assert_eq(state.controller_of(SOUTH), "NLD")


func test_no_capitulation_below_half() -> void:
	var state: GameState = _state()
	state.set_controller(WEST, "BEL")
	assert_eq(state.owner_of(NORTH), "NLD", "capital alone: 1 of 5")
	state.set_controller(NORTH, "BEL")
	assert_eq(state.owner_of(NORTH), "NLD", "2 of 5 is less than half")


func test_no_capitulation_without_the_capital() -> void:
	var state: GameState = _state()
	for province: int in [NORTH, SOUTH, EAST]:
		state.set_controller(province, "BEL")
	assert_eq(state.owner_of(EAST), "NLD")


func test_capitulation_at_the_capital_and_half() -> void:
	var state: GameState = _state()
	DeclareWarCommand.new("FRA", "NLD").apply(state)
	SpawnUnitCommand.new("NLD", EAST).apply(state)
	SpawnUnitCommand.new("BEL", WEST).apply(state)
	state.set_controller(WEST, "BEL")
	state.set_controller(NORTH, "FRA")
	watch_signals(state)
	state.set_controller(SOUTH, "BEL")
	assert_eq(state.owner_of(WEST), "BEL")
	assert_eq(state.owner_of(NORTH), "FRA", "each enemy keeps what it holds")
	assert_eq(state.owner_of(SOUTH), "BEL")
	assert_eq(state.owner_of(EAST), "BEL", "the rest goes to whoever holds the capital")
	assert_eq(state.controller_of(EAST), "BEL")
	assert_eq(state.owner_of(ISLAND), "BEL")
	assert_false(state.units.has(1), "Dutch divisions are gone")
	assert_true(state.units.has(2))
	assert_false(state.at_war("BEL", "NLD"))
	assert_true(state.is_defeated("NLD"))


func test_capitulation_reports_country_defeated() -> void:
	var state: GameState = _state()
	state.set_controller(WEST, "BEL")
	state.set_controller(NORTH, "BEL")
	SpawnUnitCommand.new("BEL", WEST).apply(state)
	MoveUnitCommand.new(1, SOUTH).apply(state)
	var seen: Array[Dictionary] = []
	for i: int in 70:
		seen.append_array(state.tick())
	assert_true(seen.has({"type": "country_defeated", "country": "NLD", "by": "BEL"}))
	assert_true(seen.has({"type": "owner_changed", "province": EAST}))


func test_capitals_come_from_the_map() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var state := GameState.create(provinces, ["NLD"] as Array[String])
	assert_eq(provinces.get_province(state.capitals["NLD"])["name"], "Amsterdam")


func test_a_capitulation_mid_march_disbands_marching_divisions_safely() -> void:
	var state: GameState = _state()
	state.set_controller(WEST, "BEL")
	state.set_controller(NORTH, "BEL")
	SpawnUnitCommand.new("BEL", WEST).apply(state)
	SpawnUnitCommand.new("NLD", EAST).apply(state)
	MoveUnitCommand.new(1, SOUTH).apply(state)
	MoveUnitCommand.new(2, NORTH).apply(state)
	for i: int in 70:
		state.tick()
	assert_true(state.is_defeated("NLD"))
	assert_false(state.units.has(2), "the marching Dutch division was disbanded")


func test_a_capitulation_outside_a_tick_ends_its_battles_at_once() -> void:
	var state: GameState = _state()
	state.set_controller(WEST, "BEL")
	state.set_controller(NORTH, "BEL")
	SpawnUnitCommand.new("NLD", SOUTH).apply(state)
	SpawnUnitCommand.new("BEL", WEST).apply(state)
	MoveUnitCommand.new(2, SOUTH).apply(state)
	state.units[2]["progress_km"] = 100.4
	state.tick()
	assert_true(state.battle_at(SOUTH))
	state.set_controller(EAST, "BEL")
	assert_true(state.is_defeated("NLD"))
	assert_false(state.battle_at(SOUTH))
	assert_false(state.in_battle(2))


func test_outcome_is_playing_until_a_side_capitulates() -> void:
	var state: GameState = _state()
	state.player = "BEL"
	assert_eq(state.outcome("BEL"), "playing")
	state.set_controller(WEST, "BEL")
	assert_eq(state.outcome("BEL"), "playing")


func test_beating_every_enemy_is_victory() -> void:
	var state: GameState = _state()
	state.player = "BEL"
	var seen: Array[Dictionary] = []
	state.events.connect(func(list: Array[Dictionary]) -> void: seen.append_array(list))
	for province: int in [WEST, NORTH, SOUTH]:
		state.set_controller(province, "BEL")
	assert_eq(state.outcome("BEL"), "won")
	assert_eq(seen.filter(func(e: Dictionary) -> bool: return e["type"] == "game_over"), [{"type": "game_over", "outcome": "won"}])


func test_no_victory_while_another_war_goes_on() -> void:
	var state: GameState = _state()
	state.player = "BEL"
	DeclareWarCommand.new("BEL", "FRA").apply(state)
	for province: int in [WEST, NORTH, SOUTH]:
		state.set_controller(province, "BEL")
	assert_eq(state.outcome("BEL"), "playing")


func test_capitulating_is_defeat() -> void:
	var state: GameState = _state()
	state.player = "NLD"
	var seen: Array[Dictionary] = []
	state.events.connect(func(list: Array[Dictionary]) -> void: seen.append_array(list))
	for province: int in [WEST, NORTH, SOUTH]:
		state.set_controller(province, "BEL")
	assert_eq(state.outcome("NLD"), "lost")
	assert_true(seen.has({"type": "game_over", "outcome": "lost"}))


func test_no_game_over_without_a_player() -> void:
	var state: GameState = _state()
	var seen: Array[Dictionary] = []
	state.events.connect(func(list: Array[Dictionary]) -> void: seen.append_array(list))
	for province: int in [WEST, NORTH, SOUTH]:
		state.set_controller(province, "BEL")
	assert_false(seen.any(func(e: Dictionary) -> bool: return e["type"] == "game_over"))


## France and Belgium are both at war with the Netherlands, which gives in when South falls to Belgium.
func _before_capitulation() -> GameState:
	var state: GameState = _state()
	DeclareWarCommand.new("FRA", "NLD").apply(state)
	state.set_controller(WEST, "BEL")
	state.set_controller(NORTH, "FRA")
	return state


func test_a_march_turns_back_when_its_next_province_closes() -> void:
	var state: GameState = _before_capitulation()
	SpawnUnitCommand.new("FRA", NORTH).apply(state)
	MoveUnitCommand.new(1, EAST).apply(state)
	for i: int in 10:
		state.tick()
	state.set_controller(SOUTH, "BEL")
	assert_eq(state.controller_of(EAST), "BEL", "closed: France is not at war with Belgium")
	assert_eq(state.units[1]["route"], [])
	assert_eq(state.unit_leg(1)["to"], EAST, "it walks back the way it came")
	var at: float = state.unit_leg(1)["fraction"]
	assert_between(at, 0.05, 0.95, "without a jump")
	for i: int in 11:
		state.tick()
	assert_eq(state.units[1]["province"], NORTH)
	assert_true(state.is_idle(1))
	assert_true(MoveUnitCommand.new(1, NORTH).apply(state))


func test_a_march_stops_before_ground_that_closes_further_on() -> void:
	var state: GameState = _state()
	state.set_controller(NORTH, "BEL")
	SpawnUnitCommand.new("BEL", NORTH).apply(state)
	state.set_route(1, PackedInt32Array([NORTH, EAST, SOUTH]))
	for i: int in 10:
		state.tick()
	var km: float = state.units[1]["progress_km"]
	state.set_controller(SOUTH, "FRA")
	assert_eq(state.units[1]["route"], [EAST])
	assert_eq(state.units[1]["progress_km"], km, "the leg it is on goes on")


func test_an_attack_on_a_province_that_closes_breaks_off() -> void:
	var state: GameState = _state()
	state.set_controller(NORTH, "BEL")
	SpawnUnitCommand.new("BEL", NORTH).apply(state)
	SpawnUnitCommand.new("NLD", EAST).apply(state)
	MoveUnitCommand.new(1, EAST).apply(state)
	for i: int in 45:  # the border is halfway: 64 of 128 km
		state.tick()
	assert_true(state.attacking(1))
	state.set_controller(EAST, "FRA")
	assert_false(state.battle_at(EAST))
	assert_lt(state.units[1]["progress_km"], 0.0)
	for i: int in 80:
		state.tick()
	assert_true(state.is_idle(1))
	assert_eq(state.units[1]["province"], NORTH)


## A Belgian division in South, which has become French like West; Belgium holds only North.
func _left_behind(east: String = "FRA") -> GameState:
	var state: GameState = _state()
	state.set_controller(NORTH, "BEL")
	state.set_controller(EAST, east)
	state.set_controller(WEST, "FRA")
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	assert_true(state.is_idle(1), "at war with the Netherlands, so South is open")
	state.set_controller(SOUTH, "FRA")
	return state


func test_a_unit_left_on_closed_ground_walks_home_across_it() -> void:
	var state: GameState = _left_behind()
	assert_eq(state.units[1]["route"].back(), NORTH)
	assert_false(MoveUnitCommand.new(1, WEST).apply(state), "closed ground is no destination")
	assert_false(MoveUnitCommand.new(1, SOUTH).apply(state), "nor a place to stop")
	for i: int in 20:
		state.tick()
	state.set_controller(ISLAND, "BEL")
	assert_eq(state.units[1]["route"].back(), NORTH, "another change doesn't stop it")
	for i: int in 130:
		state.tick()
	assert_eq(state.units[1]["province"], NORTH)
	assert_true(state.is_idle(1))
	for province: int in [WEST, SOUTH, EAST]:
		assert_eq(state.controller_of(province), "FRA", "it takes nothing on the way")


func test_the_way_home_goes_around_enemies() -> void:
	assert_eq(_left_behind("NLD").units[1]["route"], [WEST, NORTH])
	var state: GameState = _state()
	state.set_controller(NORTH, "BEL")
	state.set_controller(EAST, "FRA")
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	state.set_controller(SOUTH, "FRA")
	assert_eq(state.units[1]["route"], [EAST, NORTH])


func test_the_way_home_ends_at_the_first_own_province() -> void:
	var state: GameState = _state()
	for province: int in [SOUTH, EAST]:
		state.set_controller(province, "BEL")
	SpawnUnitCommand.new("BEL", NORTH).apply(state)
	state.set_controller(NORTH, "FRA")
	assert_eq(state.units[1]["route"], [EAST], "South is nearer as the crow flies, but lies behind it")


func test_the_way_home_leads_through_enemies_when_there_is_no_other() -> void:
	var state: GameState = _state()
	state.set_controller(NORTH, "BEL")
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	state.set_controller(SOUTH, "FRA")
	assert_eq(state.units[1]["route"].back(), NORTH)


func test_a_unit_whose_home_is_lost_on_the_way_picks_another() -> void:
	var state: GameState = _left_behind()
	for i: int in 20:
		state.tick()
	state.set_controller(WEST, "BEL")
	state.set_controller(NORTH, "FRA")
	assert_eq(state.units[1]["route"].back(), WEST)


func test_a_walk_home_survives_save_and_load() -> void:
	var state: GameState = _left_behind()
	for i: int in 20:
		state.tick()
	var copy: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	for i: int in 150:
		state.tick()
		copy.tick()
	assert_eq(copy.to_json(), state.to_json())
	assert_eq(copy.units[1]["province"], NORTH)


func test_nobody_is_left_on_closed_ground_after_poland_falls() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	state.player = "ITA"
	state.ai_enabled = true
	DeclareWarCommand.new("ITA", "POL").apply(state)
	var polish: Array[int] = state.provinces_owned_by("POL")
	var italians: Array[int] = []
	for i: int in 6:
		italians.append(state.add_unit("ITA", polish[i * polish.size() / 6]))
	AssignArmyCommand.new("ITA", italians.slice(0, 3), AssignArmyCommand.NEW_ARMY).apply(state)
	MoveUnitCommand.new(italians[0], polish.back()).apply(state)
	MoveUnitCommand.new(italians[4], state.capitals["POL"]).apply(state)
	for i: int in 30:
		state.tick()
	for province: int in polish:
		state.set_controller(province, "DEU")
	assert_true(state.is_defeated("POL"))
	var walking := 0
	for i: int in 24 * 60:
		state.tick()
		for id: int in state.units:
			if not state.can_enter(state.units[id]["owner"], state.units[id]["province"]):
				walking += 1
				if state.is_idle(id):
					fail_test("division %d stands on closed ground" % id)
					return
	assert_gt(walking, 0)
	for id: int in italians:
		if state.units.has(id):
			assert_eq(state.controller_of(state.units[id]["province"]), "ITA", "home")
