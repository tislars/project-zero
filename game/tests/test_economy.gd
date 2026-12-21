extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3


## All fixture provinces are Dutch. West yields 2 manpower and 3 steel a day, North 1 oil.
func _state() -> GameState:
	var provinces := ProvinceIndex.load_from(FIXTURE)
	provinces.get_province(WEST)["resources"] = {"manpower": 2.0, "steel": 3.0}
	provinces.get_province(NORTH)["resources"] = {"oil": 1.0}
	var state := GameState.create(provinces, ["NLD", "BEL"] as Array[String])
	state.imports["NLD"] = {"oil": 2.0}
	return state


func test_income_is_controlled_yield_plus_imports() -> void:
	var state: GameState = _state()
	assert_eq(state.daily_income("NLD"), {"manpower": 2.0, "steel": 3.0, "oil": 3.0})
	assert_eq(state.daily_income("BEL"), {"manpower": 0.0, "steel": 0.0, "oil": 0.0})
	state.imports["BEL"] = {"manpower": 3.0, "steel": 2.0}
	assert_eq(state.daily_income("BEL"), {"manpower": 3.0, "steel": 2.0, "oil": 0.0})


func test_occupied_provinces_yield_half() -> void:
	var state: GameState = _state()
	state.set_controller(WEST, "BEL")
	assert_eq(state.daily_income("BEL"), {"manpower": 1.0, "steel": 1.5, "oil": 0.0})
	assert_eq(state.daily_income("NLD"), {"manpower": 0.0, "steel": 0.0, "oil": 3.0})


func test_income_is_credited_once_a_day() -> void:
	var state: GameState = _state()
	var seen: Array[Dictionary] = []
	for i: int in 23:
		seen.append_array(state.tick())
	assert_eq(state.stockpile("NLD"), {"manpower": 0.0, "steel": 0.0, "oil": 0.0})
	seen.append_array(state.tick())
	assert_eq(state.stockpile("NLD"), {"manpower": 2.0, "steel": 3.0, "oil": 3.0})
	assert_eq(seen.filter(func(e: Dictionary) -> bool: return e["type"] == "resources_changed"), [{"type": "resources_changed"}])
	for i: int in 24:
		state.tick()
	assert_eq(state.stockpile("NLD")["steel"], 6.0)


func test_stockpiles_and_imports_survive_a_save() -> void:
	var state: GameState = _state()
	for i: int in 30:
		state.tick()
	var loaded: GameState = GameState.from_json(state.to_json(), state._provinces)
	assert_eq(loaded.stockpile("NLD"), state.stockpile("NLD"))
	for i: int in 24:
		state.tick()
		loaded.tick()
	assert_eq(loaded.to_json(), state.to_json())


func _state_1939() -> GameState:
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(ProvinceIndex.load_from("res://data/provinces.json"), tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	return state


func test_every_1939_country_can_build_infantry_every_ten_days() -> void:
	var state: GameState = _state_1939()
	var cost: Dictionary = state.unit_types["infantry"]["cost"]
	for country: String in state.country_tags():
		var income: Dictionary = state.daily_income(country)
		for resource: String in cost:
			assert_gte(income[resource] * 10.0, float(cost[resource]), "%s: %s" % [country, resource])


func test_scenario_sets_imports_and_stockpiles() -> void:
	var state: GameState = _state_1939()
	assert_eq(state.stockpile("DEU"), {"manpower": 200.0, "steel": 100.0, "oil": 70.0})
	assert_eq(state.imports["DEU"]["oil"], 5.0)
	assert_eq(state.imports["IRL"]["oil"], 1.0, "the default import")
	var nld: Dictionary = state.stockpile("NLD")
	var income: Dictionary = state.daily_income("NLD")
	assert_almost_eq(nld["manpower"], maxf(3.0 * income["manpower"], 60.0), 0.001, "3 days of income, at least two infantry")
	assert_almost_eq(nld["steel"], maxf(3.0 * income["steel"], 30.0), 0.001)
	assert_almost_eq(nld["oil"], 3.0 * income["oil"], 0.001)
