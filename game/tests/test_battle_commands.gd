extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4


## A battle for South, which is Belgian like East: Dutch divisions from West attack the Belgian ones there.
func _battle(attackers: int, defenders: int) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String], 1)
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	for province: int in [SOUTH, EAST]:
		state.set_owner(province, "BEL")
		state.set_controller(province, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	for i: int in attackers:
		var id: int = state.add_unit("NLD", WEST)
		state.set_route(id, PackedInt32Array([WEST, SOUTH]))
		state.units[id]["progress_km"] = state.distance_km(WEST, SOUTH)
	for i: int in defenders:
		state.add_unit("BEL", SOUTH)
	state.tick()
	assert_true(state.battle_at(SOUTH))
	return state


func test_attackers_retreat_to_where_they_came_from() -> void:
	var state: GameState = _battle(2, 1)
	var seen: Array[Dictionary] = []
	state.events.connect(func(list: Array[Dictionary]) -> void: seen.append_array(list))
	assert_true(RetreatCommand.new("NLD", SOUTH).apply(state))
	assert_false(state.battle_at(SOUTH))
	var ended: Array = seen.filter(func(e: Dictionary) -> bool: return e["type"] == "battle_ended")
	assert_eq(ended.size(), 1)
	assert_false(ended[0]["won"])
	assert_gt(ended[0]["losses"]["NLD"], 0.0)
	for i: int in 24 * 4:
		state.tick()
	for id: int in [1, 2]:
		assert_eq(state.units[id]["province"], WEST)
		assert_true(state.is_idle(id))


func test_defenders_retreat_out_of_the_fight_and_lose_the_province() -> void:
	var state: GameState = _battle(1, 1)
	assert_true(RetreatCommand.new("BEL", SOUTH).apply(state))
	assert_false(state.in_battle(2))
	assert_false(state.battle_at(SOUTH))
	assert_eq(state.unit_leg(2), {"from": EAST, "to": SOUTH, "fraction": 1.0}, "it starts from South")
	var strength: float = state.units[2]["strength"]
	state.tick()
	assert_eq(state.controller_of(SOUTH), "NLD")
	for i: int in 24 * 4:
		state.tick()
	assert_eq(state.units[2]["province"], EAST)
	assert_true(state.is_idle(2))
	assert_gte(state.units[2]["strength"], strength, "nobody shoots at it on the way")


## South is attacked while its defender is on the road, at 30 km from South.
func _caught_on_the_road(walking_back_from: int, towards: int) -> GameState:
	var state: GameState = _battle(1, 1)
	state.units[2]["route"] = [] if towards == 0 else [towards]
	state.units[2]["back_from"] = walking_back_from
	state.units[2]["progress_km"] = -30.0 if towards == 0 else 30.0
	return state


func _place(state: GameState, unit: int) -> Vector2:
	var at: Callable = func(p: int) -> Vector2: return state._provinces.get_province(p)["position_km"]
	var leg: Dictionary = state.unit_leg(unit)
	return at.call(leg["from"]).lerp(at.call(leg["to"]), leg["fraction"])


func test_a_defender_on_the_road_retreats_from_where_it_is() -> void:
	for road: Array in [[0, WEST], [WEST, 0], [EAST, 0], [0, EAST]]:
		var state: GameState = _caught_on_the_road(road[0], road[1])
		var before: Vector2 = _place(state, 2)
		assert_true(RetreatCommand.new("BEL", SOUTH).apply(state))
		assert_eq(state.units[2]["province"], EAST)
		assert_lt(_place(state, 2).distance_to(before), 0.01, "road %s: no jump" % [road])
		state = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
		var hours: int = state.eta_hours(2)
		for i: int in hours:
			var last: Vector2 = _place(state, 2)
			state.tick()
			assert_lt(_place(state, 2).distance_to(last), 40.0 / 24.0 + 0.01, "road %s" % [road])
		assert_true(state.is_idle(2))


func test_a_second_retreat_goes_on_from_where_the_division_is() -> void:
	# 30 km towards West it fell back on East, and then again: on South, or on North by way of East.
	for to: int in [SOUTH, NORTH]:
		var state: GameState = _caught_on_the_road(0, WEST)
		state.set_controller(NORTH, "BEL")
		var there: Vector2 = _place(state, 2)
		state.fall_back(2, EAST)
		state.units.erase(1)  # nobody comes after it
		var before: int = state.eta_hours(2)
		state.fall_back(2, to)
		assert_lt(_place(state, 2).distance_to(there), 0.01, "to %d: no jump" % to)
		assert_eq(state.units[2]["province"], to)
		if to == SOUTH:
			assert_eq(state.eta_hours(2), 18, "30 km at 40 a day")
		else:
			assert_eq(state.eta_hours(2), ceili((30.0 + state.distance_km(SOUTH, EAST) + state.distance_km(EAST, NORTH)) / (40.0 / 24.0)))
			assert_gt(state.eta_hours(2), before)
		state = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
		for i: int in state.eta_hours(2):
			var last: Vector2 = _place(state, 2)
			state.tick()
			assert_lt(_place(state, 2).distance_to(last), 40.0 / 24.0 + 0.01, "to %d" % to)
		assert_true(state.is_idle(2))


## A Belgian division from South, on the road to West at 30 km, that falls back on these provinces one after another.
func _fallen_back(terrain: Dictionary[int, String], unit_type: String, refuges: Array[int]) -> GameState:
	var state: GameState = _caught_on_the_road(0, WEST)
	for province: int in terrain:
		state._provinces.get_province(province)["terrain"] = terrain[province]
	state.units[2]["type"] = unit_type
	state.units.erase(1)  # nobody comes after it
	for province: int in refuges:
		state.fall_back(2, province)
	return GameState.from_json(state.to_json(), state._provinces)


func test_a_retreat_walks_each_part_of_its_road_at_the_speed_of_that_part() -> void:
	for case: Array in [
		[{SOUTH: "forest"}, "infantry", [EAST]],
		[{EAST: "hills"}, "infantry", [EAST]],
		[{SOUTH: "forest"}, "armour", [EAST, NORTH]],
		[{SOUTH: "hills", EAST: "forest", NORTH: "mountains"}, "armour", [EAST, NORTH]],
		[{SOUTH: "forest", EAST: "mountains"}, "infantry", [EAST, SOUTH]],
	]:
		var terrain: Dictionary[int, String] = {}
		terrain.assign(case[0])
		var refuges: Array[int] = []
		refuges.assign(case[2])
		var state: GameState = _fallen_back(terrain, case[1], refuges)
		# [km, km an hour] of each part, with the speeds of ADR-022.
		var parts: Array = [[30.0, state._speed_into(case[1], SOUTH)]]
		if refuges.back() != SOUTH:
			var from: int = SOUTH
			for to: int in refuges:
				parts.append([state.distance_km(from, to), state._speed_into(case[1], to)])
				from = to
		var hours: float = parts.reduce(func(sum: float, part: Array) -> float: return sum + part[0] / part[1], 0.0)
		assert_eq(state.eta_hours(2), ceili(hours), "%s" % [case])
		for hour: int in range(1, ceili(hours)):
			state.tick()
			var left: float = hours - hour
			var km: float = 0.0
			for i: int in range(parts.size() - 1, -1, -1):
				km += minf(left, parts[i][0] / parts[i][1]) * parts[i][1]
				left = maxf(0.0, left - parts[i][0] / parts[i][1])
			assert_almost_eq(-state.units[2]["progress_km"], km, 0.001, "%s, hour %d" % [case, hour])
			assert_eq(state.eta_hours(2), ceili(hours) - hour, "%s, hour %d" % [case, hour])
		assert_false(state.is_idle(2), "%s: not there an hour early" % [case])
		state.tick()
		assert_true(state.is_idle(2), "%s" % [case])


func test_a_retreat_is_drawn_and_marches_on_at_the_speed_of_the_road_it_is_on() -> void:
	var state: GameState = _fallen_back({SOUTH: "forest"}, "infantry", [EAST])
	var km: float = state.distance_km(SOUTH, WEST)
	assert_almost_eq(state.unit_leg(2, 0.5)["fraction"] as float, (30.0 - 0.5 * 40.0 / 24.0 * 0.8) / km, 0.0001)
	var back: float = 30.0 / (40.0 / 24.0 * 0.8) + state.route_hours("infantry", [SOUTH, EAST])
	assert_almost_eq(state.hours_to(2, NORTH), back + state.attack_hours("infantry", [EAST, NORTH]), 0.0001)
	state.set_route(2, PackedInt32Array([EAST, NORTH]))
	var hours: int = ceili(back + state.route_hours("infantry", [EAST, NORTH]))
	assert_eq(state.eta_hours(2), hours)
	for i: int in hours - 1:
		state.tick()
	assert_eq(state.units[2]["province"], EAST, "not there an hour early")
	state.tick()
	assert_eq(state.units[2]["province"], NORTH)


func test_breaking_off_walks_back_at_the_speed_of_the_province_it_goes_back_to() -> void:
	var state: GameState = _battle(1, 1)
	state._provinces.get_province(WEST)["terrain"] = "hills"
	state._provinces.get_province(SOUTH)["terrain"] = "forest"
	state.units[1]["progress_km"] = 60.0
	assert_true(RetreatCommand.new("NLD", SOUTH).apply(state))
	var old: Dictionary = JSON.parse_string(state.to_json())
	old["units"]["1"].erase("back_over")
	state = GameState.from_dict(old, state._provinces)  # a save from before ADR-030
	assert_eq(state.eta_hours(1), 48, "60 km at 30 a day")
	state.tick()
	assert_almost_eq(state.units[1]["progress_km"] as float, -58.75, 0.0001)


func test_no_retreat_without_an_own_province_next_door() -> void:
	var state: GameState = _battle(1, 1)
	state.set_controller(EAST, "NLD")
	assert_false(RetreatCommand.new("BEL", SOUTH).apply(state))
	assert_true(state.in_battle(2))
	assert_false(RetreatCommand.new("NLD", EAST).apply(state), "no battle there")


func test_a_retreat_leaves_the_front_and_the_plan_pauses_without_anyone_left() -> void:
	var state: GameState = _battle(2, 1)
	AssignArmyCommand.new("NLD", [1, 2]).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	SetPlanCommand.new("NLD", 1, [SOUTH]).apply(state)
	RunPlanCommand.new("NLD", 1, true).apply(state)
	assert_true(RetreatCommand.new("NLD", SOUTH).apply(state))
	assert_eq(state.armies[1]["detached"], [1, 2])
	for i: int in Ai.EVERY_HOURS:
		state.tick()
	assert_false(state.armies[1]["attacking"], "nobody left to attack")
	assert_eq(state.armies[1]["plan"], [SOUTH], "it can go on later")


func test_a_plan_goes_on_with_the_divisions_it_has_left() -> void:
	var state: GameState = _battle(1, 1)
	state.units[2]["strength"] = 70.0  # not hopeless for the one attacker
	for i: int in 3:
		state.add_unit("NLD", WEST)
	AssignArmyCommand.new("NLD", [1, 3, 4, 5]).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	SetPlanCommand.new("NLD", 1, [SOUTH]).apply(state)
	RunPlanCommand.new("NLD", 1, true).apply(state)
	assert_true(RetreatCommand.new("NLD", SOUTH).apply(state))
	for i: int in 24 * 6:
		state.tick()
	assert_eq(state.controller_of(SOUTH), "NLD")
	assert_eq(state.armies[1]["detached"], [1])


func test_reinforce_sends_the_nearest_idle_divisions_outside_armies() -> void:
	var state: GameState = _battle(1, 1)
	var far: int = state.add_unit("NLD", NORTH)
	var in_army: int = state.add_unit("NLD", WEST)
	var near: int = state.add_unit("NLD", WEST)
	AssignArmyCommand.new("NLD", [in_army]).apply(state)
	assert_eq(ReinforceCommand.choose(state, "NLD", SOUTH).keys(), [near, far], "the shortest march first")
	assert_true(ReinforceCommand.new("NLD", SOUTH).apply(state))
	assert_eq(state.units[near]["route"], [SOUTH])
	assert_eq(state.units[far]["route"], [WEST, SOUTH], "over own ground")
	assert_eq(state.units[in_army]["route"], [])
	assert_false(ReinforceCommand.new("NLD", SOUTH).apply(state), "nobody left to send")


func test_defenders_are_reinforced_over_own_ground() -> void:
	var state: GameState = _battle(3, 1)
	var helper: int = state.add_unit("BEL", EAST)
	assert_true(ReinforceCommand.new("BEL", SOUTH).apply(state))
	assert_eq(state.units[helper]["route"], [SOUTH])
	assert_eq(Odds.at(state, SOUTH, "BEL")["defenders"].keys(), [4, helper], "it counts from when it arrives")


func test_reinforce_stops_at_good_odds() -> void:
	var state: GameState = _battle(3, 1)
	for i: int in 5:
		state.add_unit("NLD", WEST)
	assert_eq(ReinforceCommand.choose(state, "NLD", SOUTH).size(), 1, "good already")
	state = _battle(1, 4)
	for i: int in 5:
		state.add_unit("NLD", WEST)
	assert_eq(ReinforceCommand.choose(state, "NLD", SOUTH).size(), ReinforceCommand.MAX_SENT)


func test_the_losses_of_a_battle_survive_a_save() -> void:
	var state: GameState = _battle(1, 1)
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.battle(SOUTH), state.battle(SOUTH))
	assert_gt(loaded.battle(SOUTH)["losses"]["NLD"], 0.0)


func test_reinforce_does_not_count_on_divisions_that_come_too_late() -> void:
	var state: GameState = _battle(2, 1)
	state._provinces.get_province(SOUTH)["terrain"] = "mountains"
	assert_eq(Odds.at(state, SOUTH, "NLD")["odds"], "even")
	for i: int in 4:
		state.add_unit("NLD", WEST)
	assert_gt(state.hours_to(4, SOUTH), Odds.at(state, SOUTH, "NLD")["hours"], "they come too late")
	assert_eq(ReinforceCommand.choose(state, "NLD", SOUTH).size(), ReinforceCommand.MAX_SENT)


func test_defenders_in_a_province_another_country_controls_are_reinforced() -> void:
	var state: GameState = _battle(3, 1)
	state.set_controller(SOUTH, "NLD")
	var helper: int = state.add_unit("BEL", EAST)
	assert_true(ReinforceCommand.new("BEL", SOUTH).apply(state))
	assert_eq(state.units[helper]["route"], [SOUTH])
	assert_eq(Odds.at(state, SOUTH, "BEL")["defenders"].keys(), [4, helper])


func test_orders_given_together_go_out_as_one_list_of_events() -> void:
	var state: GameState = _battle(3, 1)
	var lists: Array = []
	state.events.connect(func(list: Array[Dictionary]) -> void: lists.append(list))
	assert_true(RetreatCommand.new("NLD", SOUTH).apply(state))
	assert_eq(lists.size(), 1)
	assert_eq(lists[0].filter(func(e: Dictionary) -> bool: return e["type"] == "unit_ordered").size(), 3)
	state.together(func() -> void: pass)
	assert_eq(lists.size(), 1, "nothing happened")
