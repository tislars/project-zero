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
