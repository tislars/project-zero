extends GutTest
## Armoured cars enter an enemy province without a battle, show what is there and may be caught (ADR-041).

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5


## The Netherlands holds West and North, Belgium South and East, at war. South is next to West, East next to North and
## South. Unit 1 is a Dutch armoured car in West; then the Dutch divisions in West and the Belgian ones in South.
func _state(theirs: Array = [], mine: Array = [], p_seed: int = 1) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL", "FRA"] as Array[String], p_seed)
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	for province: int in [SOUTH, EAST, ISLAND]:
		state.set_owner(province, "BEL")
		state.set_controller(province, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	state.add_unit("NLD", WEST, "armoured_car")
	for unit_type: String in mine:
		state.add_unit("NLD", WEST, unit_type)
	for unit_type: String in theirs:
		state.add_unit("BEL", SOUTH, unit_type)
	return state


func _tick(state: GameState, hours: int) -> void:
	for i: int in hours:
		state.tick()


## Puts the car in a province as if it had just driven in from another.
func _put(state: GameState, province: int = SOUTH, from: int = WEST, unit: int = 1) -> void:
	state.units[unit]["province"] = province
	state.units[unit]["back_from"] = from
	state._sights.clear()


## Hours until something is true, at most this many.
func _until(state: GameState, done: Callable, most: int = 24 * 30) -> int:
	for i: int in most:
		if done.call():
			return i
		state.tick()
	fail_test("not within %d hours" % most)
	return most


func test_scouts_enter_without_a_battle_and_take_no_ground() -> void:
	var state: GameState = _state(["infantry"])
	assert_true(MoveUnitCommand.new(1, SOUTH).apply(state))
	watch_signals(state)
	for i: int in 31:
		state.tick()
		assert_false(state.battle_at(SOUTH))
	assert_eq([state.units[1]["province"], state.units[1]["route"], state.units[1]["progress_km"]], [SOUTH, [], 0.0])
	assert_eq(state.controller_of(SOUTH), "BEL")
	assert_true(state.scouting(1))
	assert_false(state.in_battle(1) or state.in_battle(2))
	assert_true(state.is_idle(2), "the enemy goes on as before")


func test_scouts_take_no_empty_province_either() -> void:
	var state: GameState = _state()
	MoveUnitCommand.new(1, SOUTH).apply(state)
	_tick(state, 24 * 5)
	assert_eq([state.units[1]["province"], state.units[1]["strength"], state.controller_of(SOUTH)], [SOUTH, 100.0, "BEL"])


func test_scouts_go_one_province_beyond_friendly_ground() -> void:
	var state: GameState = _state()
	assert_true(MoveUnitCommand.new(1, EAST).apply(state), "over North")
	assert_eq(state.units[1]["route"], [NORTH, EAST])
	state.set_controller(NORTH, "BEL")
	assert_eq(state.units[1]["route"], [NORTH], "now East is two away")
	state.set_route(1, PackedInt32Array([WEST]))
	assert_false(MoveUnitCommand.new(1, EAST).apply(state))
	assert_true(MoveUnitCommand.new(1, SOUTH).apply(state))


func test_scouts_may_go_on_to_the_next_province() -> void:
	var state: GameState = _state()
	_put(state)
	assert_true(MoveUnitCommand.new(1, EAST).apply(state))
	assert_eq(state.units[1]["route"], [EAST])


func test_scouts_show_everything_in_their_province_and_roughly_what_is_behind_it() -> void:
	var state: GameState = _state(["infantry", "armour"])
	state.set_controller(NORTH, "BEL")
	state.declare_war("FRA", "BEL")
	state.add_unit("BEL", EAST)
	assert_eq([state.sight("NLD").level(SOUTH), state.sight("NLD").level(EAST)], [Sight.ROUGH, Sight.NONE])
	_put(state)
	for country: String in ["NLD", "FRA"]:
		assert_eq([state.sight(country).level(SOUTH), state.sight(country).level(EAST)], [Sight.FULL, Sight.ROUGH], country)
		assert_eq(state.sight(country).divisions(SOUTH), [2, 3], country)
		assert_eq(state.sight(country).size(EAST), 2, country)
	assert_true(state.sight("BEL").sees(1), "and they are seen themselves")
	assert_eq(state.sight("BEL").divisions(SOUTH), [2, 3], "but they don't count there")


## The share of these games in which the car was caught within a day.
func _caught_within_a_day(theirs: Array) -> float:
	var caught := 0
	for p_seed: int in 400:
		var state: GameState = _state(theirs, [], p_seed)
		_put(state)
		_tick(state, 24)
		if state.units[1]["province"] != SOUTH:
			caught += 1
	return caught / 400.0


func test_more_divisions_catch_scouts_sooner() -> void:
	assert_almost_eq(_caught_within_a_day(["infantry"]), 0.34, 0.07)
	assert_almost_eq(_caught_within_a_day(["infantry", "infantry"]), 0.59, 0.07)
	assert_almost_eq(_caught_within_a_day(["infantry", "infantry", "infantry"]), 0.76, 0.07)


func test_the_chance_to_be_caught_every_six_hours() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry", "infantry", "infantry", "infantry", "armoured_car"])
	var chances: Array = [[], [2], [2, 3, 4], [2, 3, 4, 5, 6, 7], [8], [2, 8]].map(state.catch_chance)
	for i: int in chances.size():
		assert_almost_eq(chances[i] as float, [0.0, 0.1, 0.3, 0.5, 0.2, 0.4][i], 0.0001)


func test_caught_scouts_lose_strength_and_drive_back_the_way_they_came() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry"])
	MoveUnitCommand.new(1, SOUTH).apply(state)
	_tick(state, 31)
	var events: Array = []
	state.events.connect(func(list: Array) -> void: events.append_array(list.filter(func(e: Dictionary) -> bool: return e["type"] == "scouts_caught")))
	_until(state, func() -> bool: return state.units[1]["strength"] < 100.0)
	assert_eq(events, [{"type": "scouts_caught", "unit": 1, "country": "NLD", "province": SOUTH, "lost": false}])
	assert_eq(state.units[1]["strength"], 60.0)
	assert_eq(state.unit_leg(1), {"from": WEST, "to": SOUTH, "fraction": 1.0}, "still where they were")
	assert_eq(state.sight("NLD").level(SOUTH), Sight.ROUGH)
	_tick(state, 1)
	assert_almost_eq(state.unit_leg(1)["fraction"] as float, 1.0 - 80.0 / 24.0 / state.distance_km(WEST, SOUTH), 0.0001)
	_tick(state, 30)
	assert_eq([state.units[1]["province"], state.units[1]["progress_km"]], [WEST, 0.0])
	assert_true(state.is_idle(1))


func test_caught_on_the_road_they_turn_round_where_they_are() -> void:
	var state: GameState = _state(["infantry"])
	_put(state)
	MoveUnitCommand.new(1, EAST).apply(state)
	_tick(state, 5)
	var before: Dictionary = state.unit_leg(1)
	state.fall_back(1, state.way_back(1))
	var after: Dictionary = state.unit_leg(1)
	assert_eq([after["from"], after["to"]], [SOUTH, EAST])
	assert_almost_eq(after["fraction"] as float, before["fraction"] as float, 0.0001)
	_tick(state, 40)
	assert_eq(state.units[1]["province"], WEST)


func test_the_way_back_is_to_where_they_came_from_or_else_the_nearest_friendly_province() -> void:
	var state: GameState = _state()
	state.set_controller(SOUTH, "NLD")
	_put(state, EAST, NORTH)
	assert_eq(state.way_back(1), NORTH)
	_put(state, EAST, SOUTH)
	assert_eq(state.way_back(1), SOUTH)
	state.set_controller(SOUTH, "BEL")
	assert_eq(state.way_back(1), NORTH)


func test_a_third_catch_is_the_end() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry"])
	var events: Array = []
	state.events.connect(func(list: Array) -> void: events.append_array(list.filter(func(e: Dictionary) -> bool: return e["type"] == "scouts_caught")))
	for i: int in 3:
		if state.units[1]["progress_km"] == 0.0:
			_put(state)
		_until(state, func() -> bool: return events.size() > i)
		if i < 2:
			assert_eq(state.units[1]["strength"], 60.0 - 40.0 * i)
			state.units[1]["progress_km"] = 0.0
	assert_false(state.units.has(1))
	assert_true(events[2]["lost"])


func test_scouts_caught_in_the_same_hour_as_others() -> void:
	for p_seed: int in 20:
		var state: GameState = _state(["infantry", "infantry", "infantry", "infantry", "infantry"], ["armoured_car", "armoured_car"], p_seed)
		for id: int in [1, 2, 3]:
			_put(state, SOUTH, WEST, id)
			state.units[id]["strength"] = 30.0
		_tick(state, 6)
		for id: int in state.units.keys().filter(state.is_scout):
			assert_true(state.scouting(id), "caught at 30 strength they are gone")


func test_scouts_at_no_risk_leave_the_luck_of_the_game_alone() -> void:
	var with_scouts: GameState = _state()
	var without: GameState = _state()
	_put(with_scouts)
	_tick(with_scouts, 48)
	_tick(without, 48)
	assert_eq(with_scouts._rng.state, without._rng.state)


func test_scouts_do_not_recover_on_enemy_ground() -> void:
	var state: GameState = _state()
	_put(state)
	state.units[1]["strength"] = 50.0
	_tick(state, 24)
	assert_eq(state.units[1]["strength"], 50.0)


func test_attacked_at_home_they_defend() -> void:
	var state: GameState = _state(["infantry"])
	MoveUnitCommand.new(2, WEST).apply(state)
	_until(state, func() -> bool: return state.battle_at(WEST))
	assert_eq(state.battle(WEST)["defenders"], [1])


func test_scouts_stay_out_of_a_battle_around_them() -> void:
	var state: GameState = _state(["infantry"], ["armour", "armour"])
	_put(state)
	for id: int in [2, 3]:
		MoveUnitCommand.new(id, SOUTH).apply(state)
	_until(state, func() -> bool: return state.battle_at(SOUTH))
	assert_eq([state.battle(SOUTH)["attackers"], state.battle(SOUTH)["defenders"]], [[2, 3], [4]])
	state._rng.seed = 5
	_until(state, func() -> bool: return state.controller_of(SOUTH) == "NLD")
	if state.units[1]["province"] == SOUTH:
		assert_false(state.scouting(1), "this is their own ground now")


func test_enemy_scouts_do_not_block_the_road_or_hold_the_ground() -> void:
	var state: GameState = _state([], ["infantry"])
	state.add_unit("BEL", SOUTH, "armoured_car")
	_put(state, NORTH, EAST, 3)
	assert_true(state.scouting(3))
	MoveUnitCommand.new(2, NORTH).apply(state)
	_until(state, func() -> bool: return state.is_idle(2))
	assert_eq([state.units[2]["province"], state.battle_provinces()], [NORTH, [] as Array[int]])


func test_scouts_walk_home_when_the_ground_behind_them_falls() -> void:
	var state: GameState = _state()
	_put(state, EAST, NORTH)
	state.set_controller(NORTH, "BEL")
	assert_eq(state.units[1]["route"], [SOUTH, WEST])
	_tick(state, 24 * 4)
	assert_eq([state.units[1]["province"], state.units[1]["route"]], [WEST, []])
	assert_eq([state.controller_of(NORTH), state.controller_of(SOUTH)], ["BEL", "BEL"])


func test_scouts_hold_no_ground_of_an_ally_that_capitulates() -> void:
	var state: GameState = _state()
	state._hold_allied_ground([SOUTH])
	_put(state)
	state._hold_allied_ground([SOUTH])
	assert_eq(state.controller_of(SOUTH), "BEL")


## What an hour of shelling South by a Dutch battery costs the division there, on average, once it is under way.
func _shell_damage(prepare: Callable) -> float:
	var state: GameState = _state(["infantry"], ["artillery"])
	prepare.call(state)
	MoveUnitCommand.new(2, SOUTH).apply(state)
	_tick(state, 5)
	return (100.0 - state.units[3]["strength"]) / 5.0


func test_shells_do_half_the_damage_without_scouts() -> void:
	var blind: float = _shell_damage(func(_state: GameState) -> void: pass)
	var scouted: float = _shell_damage(func(state: GameState) -> void: _put(state))
	assert_almost_eq(blind * 2.0, scouted, 0.0001)
	assert_between(scouted, 3.2 * 0.8, 3.2 * 1.2)


func test_an_allys_scouts_do_for_the_guns() -> void:
	var scouted: float = _shell_damage(func(state: GameState) -> void:
		state.declare_war("FRA", "BEL")
		_put(state)
		state.units[1]["owner"] = "FRA")
	assert_between(scouted, 3.2 * 0.8, 3.2 * 1.2)


func test_guns_along_with_an_attack_need_no_scouts() -> void:
	var state: GameState = _state(["infantry"], ["artillery", "infantry"])
	MoveUnitCommand.new(2, SOUTH).apply(state)
	state.units[3]["route"] = [SOUTH]
	state.units[3]["progress_km"] = state.border_km(WEST, SOUTH)
	state._update_battles()
	state.tick()
	assert_between(100.0 - state.units[4]["strength"], 6.4 * 0.8, 6.4 * 1.2)


func test_scouts_are_saved_and_come_back_the_same() -> void:
	var state: GameState = _state(["infantry", "infantry"])
	MoveUnitCommand.new(1, SOUTH).apply(state)
	_tick(state, 33)
	var loaded: GameState = GameState.from_dict(state.to_dict(), ProvinceIndex.load_from(FIXTURE))
	assert_true(loaded.scouting(1))
	_tick(state, 72)
	_tick(loaded, 72)
	assert_eq(loaded.to_json(), state.to_json())
	assert_lt(state.units[1]["strength"], 100.0, "caught in the meantime")


func test_the_odds_leave_scouts_out() -> void:
	var state: GameState = _state(["infantry"], ["infantry"])
	state.fog = false
	var forecast: Dictionary = Odds.choices(state, [1, 2])[SOUTH]
	assert_eq(forecast["attackers"].keys(), [2])
	var alone: Dictionary = Odds.choices(state, [1])[SOUTH]
	assert_eq(alone["odds"], "scout")
	assert_almost_eq(alone["caught"] as float, 0.344, 0.001)
	_put(state)
	assert_true(Odds.at(state, SOUTH, "NLD").is_empty())
	assert_eq(Odds.garrison(state, SOUTH, "BEL"), [] as Array)


func test_the_chance_shown_before_sending_goes_by_what_is_known() -> void:
	var state: GameState = _state(["infantry"])
	var forecast: Dictionary = Odds.choices(state, [1])[SOUTH]
	assert_true(forecast["estimate"])
	assert_almost_eq(forecast["caught"] as float, 0.59, 0.001, "1 or 2 divisions")


func test_plans_and_fronts_leave_scouts_alone() -> void:
	var state: GameState = _state([], ["infantry", "infantry"])
	AssignArmyCommand.new("NLD", [1, 2, 3]).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	assert_eq(Fronts.assault(state, state.armies[1]), [2, 3] as Array[int])
	SetPlanCommand.new("NLD", 1, [SOUTH]).apply(state)
	RunPlanCommand.new("NLD", 1, true).apply(state)
	_tick(state, 24)
	assert_eq([state.units[1]["province"], state.units[1]["route"]], [WEST, []])


func test_reinforcements_are_never_scouts() -> void:
	var state: GameState = _state(["infantry", "infantry"], ["infantry"])
	state.set_route(2, PackedInt32Array([WEST, SOUTH]))
	_until(state, func() -> bool: return state.battle_at(SOUTH))
	assert_eq(ReinforceCommand.choose(state, "NLD", SOUTH), {})
