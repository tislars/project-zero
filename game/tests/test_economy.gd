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


## The Dutch earn 2 manpower a day and have this many divisions and manpower.
func _with_army(divisions: int, manpower: float = 0.0) -> GameState:
	var state: GameState = _state()
	state.player = "NLD"
	state.stockpiles["NLD"] = {"manpower": manpower, "steel": 0.0, "oil": 0.0}
	for i: int in divisions:
		state.add_unit("NLD", WEST)
	return state


func _run(state: GameState, days: float) -> void:
	for i: int in int(days * 24):
		state.tick()


func test_a_full_division_costs_a_manpower_a_day_and_a_weakened_one_less() -> void:
	var state: GameState = _with_army(2)
	assert_eq(state.upkeep("NLD"), 2.0)
	state.units[1]["strength"] = 50.0
	assert_eq(state.upkeep("NLD"), 1.5)
	assert_eq(state.net_income("NLD"), {"manpower": 0.5, "steel": 3.0, "oil": 3.0})
	assert_eq(state.keeps("NLD"), 2)
	assert_eq(state.upkeep("BEL"), 0.0)


func test_the_stock_pays_for_what_the_income_does_not() -> void:
	var state: GameState = _with_army(5, 10.0)
	_run(state, 1)
	assert_eq(state.stockpile("NLD")["manpower"], 7.0)
	assert_eq(state.units[1]["strength"], 100.0)


func test_a_stock_holds_thirty_days_of_income_and_what_is_above_that_stays() -> void:
	var state: GameState = _state()
	state.stockpiles["NLD"] = {"manpower": 59.0, "steel": 500.0, "oil": 0.0}
	_run(state, 3)
	assert_eq(state.stockpile("NLD"), {"manpower": 60.0, "steel": 500.0, "oil": 9.0})
	assert_true(state.is_full("NLD", "steel"))
	assert_false(state.is_full("NLD", "oil"))
	assert_false(state.is_full("BEL", "oil"), "nothing is not a full stock")


func test_a_well_filled_stock_that_goes_down_is_not_full() -> void:
	assert_true(_with_army(1, 1000.0).is_full("NLD", "manpower"))
	assert_false(_with_army(5, 1000.0).is_full("NLD", "manpower"), "more divisions than it can keep")


func test_without_manpower_an_army_weakens_until_it_can_be_kept() -> void:
	var state: GameState = _with_army(4)
	state.units[1]["strength"] = 40.0
	state.units[2]["strength"] = 31.0
	assert_true(state.is_short("NLD"))
	_run(state, 10)
	assert_almost_eq(state.units[3]["strength"], 90.0, 0.01, "1 a day")
	assert_almost_eq(state.units[1]["strength"], 30.0, 0.01)
	assert_almost_eq(state.units[2]["strength"], 30.0, 0.01, "and no further")
	assert_eq(state.stockpile("NLD")["manpower"], 0.0)
	_run(state, 60)
	assert_eq(state.units.size(), 4, "none disappears")
	assert_almost_eq(state.upkeep("NLD"), 2.0, 0.1, "as much as the country earns")


func test_an_army_that_can_be_kept_recovers_with_an_empty_stock() -> void:
	var state: GameState = _with_army(2)
	state.units[1]["strength"] = 50.0
	assert_false(state.is_short("NLD"))
	_run(state, 1)
	assert_almost_eq(state.units[1]["strength"], 54.0, 0.01)


func test_lost_ground_keeps_fewer_divisions() -> void:
	var state: GameState = _with_army(2)
	assert_false(state.is_short("NLD"))
	state.imports["NLD"] = {"manpower": 1.0}
	state.set_controller(WEST, "BEL")
	assert_eq(state.keeps("NLD"), 1)
	assert_true(state.is_short("NLD"))


func test_the_player_hears_that_manpower_runs_out_and_that_it_has_once_a_month() -> void:
	var state: GameState = _with_army(4, 24.0)
	var heard: Array = []
	state.events.connect(func(list: Array[Dictionary]) -> void:
		heard.append_array(list.filter(func(e: Dictionary) -> bool: return e["type"].begins_with("manpower"))))
	_run(state, 1)
	assert_eq(heard, [], "for 11 days")
	_run(state, 2)
	assert_eq(heard.map(func(e: Dictionary) -> Array: return [e["type"], e["days"], e["divisions"], e["keeps"]]), [["manpower_low", 10, 4, 2]])
	_run(state, 25)
	assert_eq(heard.slice(1).map(func(e: Dictionary) -> String: return e["type"]), ["manpower_out"])
	assert_eq(state.news.map(func(n: Dictionary) -> int: return n["hour"]), [48, 12 * 24])
	var loaded: GameState = GameState.from_json(state.to_json(), state._provinces)
	_run(state, 40)
	_run(loaded, 40)
	assert_eq(loaded.stockpiles, state.stockpiles)
	assert_eq(loaded.news, state.news)
	assert_eq(loaded.units, state.units)
