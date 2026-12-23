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
	assert_eq(Offensive.recruits(state, "NLD", "BEL").size(), 3)
	state.set_controller(SOUTH, "BEL")
	assert_eq(Offensive.recruits(state, "NLD", "BEL").size(), 2, "one stays at West, next to it")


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
	assert_eq(Offensive.recruits(state, "NLD", "BEL").size(), 3, "at peace with France, only the capital needs one")
	state.declare_war("FRA", "NLD")
	assert_eq(Offensive.recruits(state, "NLD", "BEL").size(), 1, "two stay for the four French divisions")


func test_an_army_disbands_when_its_aim_has_fallen_and_the_country_defends() -> void:
	var state: GameState = _state()
	state.capitals["BEL"] = EAST
	_tick(state, 24)
	assert_eq(_armies(state).size(), 1)
	state.set_controller(EAST, "NLD")
	assert_true(state.is_defeated("BEL"))
	assert_eq(Offensive.goal(state, "NLD"), "")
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
	assert_eq(Offensive.goal(state, "NLD"), "BEL")
	state.set_controller(EAST, "NLD")
	assert_eq(Offensive.goal(state, "NLD"), "FRA")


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


func test_a_run_on_the_1939_map_is_cheap() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	state.player = "POL"
	state.ai_enabled = true
	var times: Array = []
	for i: int in 24 * 10:
		state.tick()
		if state.hour % Ai.EVERY_HOURS > Offensive.ORDER_HOUR and state.hour % Ai.EVERY_HOURS <= Offensive.ORDER_HOUR + _armies(state, "DEU").size():
			var copy: GameState = GameState.from_dict(state.to_dict(), provinces)
			var start: int = Time.get_ticks_usec()
			Offensive.run(copy)
			times.append(Time.get_ticks_usec() - start)
	times.sort()
	var load_factor: float = HostLoad.factor()
	gut.p("Offensive.run on the 1939 map: median %.2f ms, worst %.2f ms, host load x%.2f" % [times[times.size() / 2] / 1000.0, times[-1] / 1000.0, load_factor])
	assert_gt(times.size(), 40)
	assert_lt(times[times.size() / 2] / 1000.0, 9.0 * load_factor)


func test_an_army_whose_plan_stopped_restores_contact_with_divisions_that_are_cut_off() -> void:
	var state: GameState = _state(0, 0)
	state.set_owner(NORTH, "BEL")
	state.set_owner(SOUTH, "BEL")
	state.set_controller(NORTH, "BEL")
	state.set_controller(SOUTH, "BEL")
	state.set_controller(EAST, "NLD")
	var ids: Array = [state.add_unit("NLD", EAST), state.add_unit("NLD", WEST), state.add_unit("NLD", WEST)]
	AssignArmyCommand.new("NLD", ids).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	SetPlanCommand.new("NLD", 1, [NORTH, SOUTH]).apply(state)
	for i: int in 3:
		state.add_unit("BEL", NORTH)
	Offensive.restore_contact(state, "NLD")
	assert_eq(state.armies[1]["plan"], [NORTH, SOUTH], "contact may be back by itself")
	state.units[ids[0]]["cut_off"] = GameState.CUT_OFF_NEWS
	state.armies[1]["attacking"] = true
	Offensive.restore_contact(state, "NLD")
	assert_eq(state.armies[1]["plan"], [NORTH, SOUTH], "a running plan goes on")
	state.armies[1]["attacking"] = false
	Offensive.restore_contact(state, "NLD")
	assert_true(state.armies[1]["attacking"])
	assert_eq(state.armies[1]["plan"], [SOUTH, NORTH], "nobody is in South, and three are in North")
	SetPlanCommand.new("NLD", 1, [NORTH]).apply(state)
	state.armies[1]["attacking"] = false
	for i: int in 3:
		state.add_unit("BEL", SOUTH)
	Offensive.restore_contact(state, "NLD")
	assert_eq(state.armies[1]["plan"], [NORTH], "too strong now, so the plan goes on")
