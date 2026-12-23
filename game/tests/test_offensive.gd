extends GutTest
## Computer countries with a war aim attack with armies and plans (ADR-043).

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4


## Dutch West (the capital), North and South; Belgian East borders North and South. The Netherlands is after Belgium.
func _state(dutch: int = 5, belgian: int = 1) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL", "FRA"] as Array[String], 1)
	state.fog = false
	state.capitals["NLD"] = WEST
	state.set_owner(EAST, "BEL")
	state.set_controller(EAST, "BEL")
	state.ai_enabled = true
	state.player = "BEL"
	state.aims = {"NLD": [{"against": ["BEL"]}]}
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	for i: int in dutch:
		state.add_unit("NLD", WEST)
	for i: int in belgian:
		state.add_unit("BEL", EAST)
	return state


func _tick(state: GameState, hours: int) -> void:
	for i: int in hours:
		state.tick()


func _armies(state: GameState, country: String = "NLD") -> Array:
	return state.armies.values().filter(func(a: Dictionary) -> bool: return a["owner"] == country)


func test_a_country_with_an_aim_attacks_by_plan_and_keeps_its_capital_held() -> void:
	var state: GameState = _state()
	_tick(state, 24)
	assert_eq(_armies(state).size(), 1)
	assert_eq(_armies(state)[0]["front"], "BEL")
	assert_eq(_armies(state)[0]["plan"], [EAST])
	assert_true(_armies(state)[0]["attacking"])
	for i: int in 24 * 20:
		state.tick()
		assert_true(state.units.values().any(func(u: Dictionary) -> bool: return u["owner"] == "NLD" and u["province"] == WEST and u["route"].is_empty()), "hour %d" % state.hour)
		if state.controller_of(EAST) == "NLD":
			break
	assert_eq(state.controller_of(EAST), "NLD")


func test_without_an_aim_or_as_the_player_nobody_attacks() -> void:
	for prepare: Callable in [func(s: GameState) -> void: s.aims = {}, func(s: GameState) -> void: s.player = "NLD"]:
		var state: GameState = _state()
		prepare.call(state)
		_tick(state, 24 * 10)
		assert_eq(state.armies, {} as Dictionary[int, Dictionary])
		assert_eq(state.controller_of(EAST), "BEL")


func test_divisions_stay_home_to_take_back_own_ground() -> void:
	var state: GameState = _state(4)
	assert_eq(Offensive.recruits(state, "NLD", ["BEL"]).size(), 3)
	state.set_controller(SOUTH, "BEL")
	assert_eq(Offensive.recruits(state, "NLD", ["BEL"]).size(), 2, "one stays at West, next to it")


func test_it_waits_at_poor_odds() -> void:
	var state: GameState = _state(3, 5)
	_tick(state, 24 * 5)
	assert_eq(state.battle_provinces(), [] as Array[int])
	assert_eq(state.units.size(), 8)


func test_it_keeps_guards_for_its_other_enemies() -> void:
	var state: GameState = _state(4)
	state.set_owner(SOUTH, "FRA")
	state.set_controller(SOUTH, "FRA")
	for i: int in 4:
		state.add_unit("FRA", SOUTH)
	assert_eq(Offensive.recruits(state, "NLD", ["BEL"]).size(), 3, "at peace with France, only the capital needs one")
	state.declare_war("FRA", "NLD")
	assert_eq(Offensive.recruits(state, "NLD", ["BEL"]).size(), 1, "two stay for the four French divisions")


func test_an_army_disbands_when_its_aim_has_fallen_and_the_country_defends() -> void:
	var state: GameState = _state()
	state.capitals["BEL"] = EAST
	_tick(state, 24)
	assert_eq(_armies(state).size(), 1)
	state.set_controller(EAST, "NLD")
	assert_true(state.is_defeated("BEL"))
	assert_eq(Offensive.goals(state, "NLD"), [])
	_tick(state, 24)
	assert_eq(_armies(state), [])


func test_an_aim_waits_until_the_ones_before_it_have_fallen() -> void:
	var state: GameState = _state()
	state.capitals["BEL"] = EAST
	state.capitals["FRA"] = SOUTH
	state.set_owner(SOUTH, "FRA")
	state.set_controller(SOUTH, "FRA")
	state.declare_war("FRA", "NLD")
	state.aims = {"NLD": [{"against": ["BEL"]}, {"against": ["FRA"]}]}
	assert_eq(Offensive.goals(state, "NLD"), ["BEL"])
	state.set_controller(EAST, "NLD")
	assert_eq(Offensive.goals(state, "NLD"), ["FRA"])


func test_two_countries_of_a_step_are_attacked_at_once_but_no_ally() -> void:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL", "FRA", "DEU", "GBR"] as Array[String])
	state.aims = {"NLD": [{"against": ["BEL", "FRA", "DEU"]}, {"against": ["GBR"]}]}
	assert_eq(Offensive.goals(state, "NLD"), ["BEL", "FRA"])
	for other: String in ["NLD", "BEL", "FRA"]:
		state.declare_war(other, "GBR")
	assert_eq(Offensive.goals(state, "NLD"), ["DEU"])


## Dutch West, next to Belgian North and French South; no wars.
func _neutrals(player: String) -> GameState:
	var state: GameState = _state(0, 0)
	state._wars.clear()
	state._find_allies()
	for pair: Array in [[NORTH, "BEL"], [SOUTH, "FRA"]]:
		state.set_owner(pair[0], pair[1])
		state.set_controller(pair[0], pair[1])
	state.aims = {"NLD": [{"against": ["BEL", "FRA"]}]}
	state.player = player
	state.news.clear()
	for i: int in 9:
		state.add_unit("NLD", WEST)
	return state


func test_neutral_countries_of_a_step_are_attacked_on_the_same_day_by_an_army_each() -> void:
	var state: GameState = _neutrals("BEL")
	_tick(state, 24)
	assert_eq(_armies(state).map(func(a: Dictionary) -> String: return a["front"]), ["BEL", "FRA"])
	assert_eq(_armies(state).map(func(a: Dictionary) -> int: return a["units"].size()), [4, 4], "one stays in the capital")
	assert_eq(state._wars, {} as Dictionary, "the armies form first")
	_tick(state, 24)
	assert_eq(state.news.map(func(n: Dictionary) -> Array: return [n["type"], n["target"], n["hour"]]), [["war", "BEL", 25], ["war", "FRA", 25]])
	_tick(state, 24 * 10)
	assert_eq([state.controller_of(NORTH), state.controller_of(SOUTH)], ["NLD", "NLD"])


func test_a_lone_army_splits_up_once_it_has_divisions_for_more() -> void:
	var state: GameState = _state(3)
	_tick(state, 24)
	assert_eq(_armies(state).size(), 1)
	state.set_controller(EAST, "BEL")
	for i: int in 6:
		state.add_unit("BEL", EAST)  # it can't attack
		state.add_unit("NLD", WEST)
	_tick(state, 48)
	assert_eq(_armies(state).map(func(a: Dictionary) -> int: return a["units"].size()), [4, 4])
	assert_eq(_armies(state).map(func(a: Dictionary) -> int: return a["stretch"].size()), [1, 1])


func test_nobody_is_attacked_by_itself_when_the_attacker_is_the_player() -> void:
	var state: GameState = _neutrals("NLD")
	_tick(state, 24 * 10)
	assert_eq([state._wars.size(), state.armies.size()], [0, 0])


func test_germany_attacks_on_the_real_dates_once_poland_has_fallen() -> void:
	var state: GameState = _world("NLD")
	_tick(state, 24)
	for province: int in state.provinces_owned_by("POL"):
		state.set_controller(province, "DEU")
	assert_true(state.is_defeated("POL"))
	_tick(state, 24 * 3)
	assert_eq(_armies(state, "DEU"), [], "it only defends until the armies gather")
	state.hour = 24 * 195
	var wars: Array = []
	while state.hour < 24 * 253:
		state.tick()
		if state.hour == 24 * 251:
			var there: Array = state.sight("NLD").divisions(state.provinces_controlled_by("DEU").filter(func(p: int) -> bool: return state._provinces.get_province(p)["name"] == "Düsseldorf")[0])
			assert_false(there.is_empty(), "the player sees them gather")
	wars = state.news.filter(func(n: Dictionary) -> bool: return n["type"] == "war").map(func(n: Dictionary) -> Array: return [n["target"], n["hour"]])
	assert_eq(wars, [["DNK", 221 * 24 + 1], ["NLD", 252 * 24 + 1], ["BEL", 252 * 24 + 1], ["LUX", 252 * 24 + 1]])
	assert_true(state.units.values().any(func(u: Dictionary) -> bool: return u["owner"] == "DEU" and u["province"] == state.capitals["DEU"]))


func test_a_date_holds_up_the_aims_after_it_but_no_war_that_is_there() -> void:
	var state: GameState = _neutrals("BEL")
	state._countries.append("DEU")
	state.aims = {"NLD": [{"against": ["BEL"], "date": 100 * 24, "divisions": 2}, {"against": ["FRA"], "date": 120 * 24}, {"against": ["DEU"]}]}
	assert_eq(Offensive.goals(state, "NLD"), [])
	state.hour = 55 * 24
	assert_eq(Offensive.goals(state, "NLD"), ["BEL"], "its armies gather")
	state.hour = 75 * 24
	assert_eq(Offensive.goals(state, "NLD"), ["FRA", "DEU", "BEL"], "two main ones and one on the side")
	state.hour = 0
	state.declare_war("FRA", "NLD")
	assert_eq(Offensive.goals(state, "NLD"), ["FRA"])


func test_an_attack_on_the_side_gets_its_share_and_waits_for_the_date() -> void:
	var state: GameState = _neutrals("BEL")
	state.aims = {"NLD": [{"against": ["BEL"], "date": 20 * 24, "divisions": 2}, {"against": ["FRA"], "date": 20 * 24}]}
	_tick(state, 24 * 20)
	assert_eq(_armies(state).map(func(a: Dictionary) -> Array: return [a["front"], a["units"].size()]), [["FRA", 3], ["FRA", 3], ["BEL", 2]])
	assert_eq(state._wars, {} as Dictionary)
	_tick(state, 24)
	assert_eq(state.news.map(func(n: Dictionary) -> int: return n["hour"]), [481, 481])


func test_divisions_that_come_free_spread_over_the_enemies() -> void:
	var state: GameState = _neutrals("BEL")
	_tick(state, 24)
	for i: int in 6:
		state.add_unit("NLD", WEST)
	_tick(state, 24)
	assert_eq([Offensive._against(state, "NLD", "BEL"), Offensive._against(state, "NLD", "FRA")], [7, 7])


func test_a_country_joins_another_once_that_one_has_its_first_aim() -> void:
	var state: GameState = _neutrals("BEL")
	state.capitals["FRA"] = SOUTH
	state.aims = {"BEL": [{"against": ["FRA"]}], "NLD": [{"against": ["DEU"], "date": 0, "with": "BEL"}]}
	state._countries.append("DEU")
	assert_eq(Offensive.goals(state, "NLD"), [])
	state.set_owner(SOUTH, "BEL")
	assert_eq(Offensive.goals(state, "NLD"), ["DEU"], "though Belgium is the player's")
	_tick(state, 25)
	assert_true(state.at_war("NLD", "DEU"), "without a border there is nothing to wait for")
	state.declare_war("NLD", "BEL")
	state._wars.erase("DEU|NLD")
	assert_eq(Offensive.goals(state, "NLD"), [], "not next to its enemy")


func test_an_order_of_the_player_gives_the_computers_armies_no_extra_turn() -> void:
	var state: GameState = _state()
	_tick(state, 3)
	state.add_unit("BEL", EAST)
	AssignArmyCommand.new("BEL", [6, 7]).apply(state)
	var before: Dictionary = state.to_dict()
	assert_true(state.is_idle(1) or state.is_idle(2))
	SetFrontCommand.new("BEL", state.army_of(6), "NLD").apply(state)
	for id: int in [1, 2, 3, 4, 5]:
		assert_eq(state.units[id], before["units"][id])


func test_aims_and_armies_survive_a_save_and_older_saves_have_no_aims() -> void:
	var state: GameState = _state()
	_tick(state, 30)
	var saved: Dictionary = state.to_dict()
	var loaded: GameState = GameState.from_dict(saved.duplicate(true), state._provinces)
	loaded.capitals["NLD"] = WEST  # the fixture has no capital cities
	loaded.fog = false
	_tick(state, 72)
	_tick(loaded, 72)
	assert_eq(loaded.to_json(), state.to_json())
	saved.erase("aims")
	assert_eq(GameState.from_dict(saved, state._provinces).aims, {})


func _world(player: String) -> GameState:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	state.player = player
	state.ai_enabled = true
	return state


func test_a_run_on_the_1939_map_is_cheap() -> void:
	var state: GameState = _world("POL")
	var times: Array = []
	for i: int in 24 * 10:
		state.tick()
		if state.hour % Ai.EVERY_HOURS > Offensive.ORDER_HOUR and state.hour % Ai.EVERY_HOURS <= Offensive.ORDER_HOUR + _armies(state, "DEU").size():
			var copy: GameState = GameState.from_dict(state.to_dict(), state._provinces)
			var start: int = Time.get_ticks_usec()
			Offensive.run(copy)
			times.append(Time.get_ticks_usec() - start)
	times.sort()
	var load_factor: float = HostLoad.factor()
	gut.p("Offensive.run on the 1939 map: median %.2f ms, worst %.2f ms, host load x%.2f" % [times[times.size() / 2] / 1000.0, times[-1] / 1000.0, load_factor])
	assert_gt(times.size(), 40)
	assert_lt(times[times.size() / 2] / 1000.0, 9.0 * load_factor)
