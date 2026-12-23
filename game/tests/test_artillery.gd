extends GutTest
## Artillery shells the next province from its own (ADR-035).

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5
const LIMIT := GameState.SHELLING_LIMIT


## Dutch divisions in West, Belgian ones in South, at war; East is Belgian too, North Dutch.
func _state(mine: Array, theirs: Array, terrain: Variant = null, p_seed: int = 1) -> GameState:
	var index := ProvinceIndex.load_from(FIXTURE)
	index.get_province(SOUTH)["terrain"] = terrain
	var state := GameState.create(index, ["NLD", "BEL"] as Array[String], p_seed)
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	state.fog = false
	for province: int in [SOUTH, EAST]:
		state.set_owner(province, "BEL")
		state.set_controller(province, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	for unit_type: String in mine:
		state.add_unit("NLD", WEST, unit_type)
	for unit_type: String in theirs:
		state.add_unit("BEL", SOUTH, unit_type)
	return state


func _tick(state: GameState, hours: int) -> void:
	for i: int in hours:
		state.tick()


func _order(state: GameState, unit: int, province: int) -> bool:
	return MoveUnitCommand.new(unit, province).apply(state)


func _to_border(state: GameState, unit: int, from: int, to: int) -> void:
	state.set_route(unit, PackedInt32Array([from, to]))
	state.units[unit]["progress_km"] = state.border_km(from, to)
	state._update_battles()


func _is_shelling(state: GameState, unit: int) -> bool:
	return state.shells(unit) != 0


func test_an_attack_order_makes_the_guns_shell_from_where_they_stand() -> void:
	var state: GameState = _state(["artillery"], ["infantry"])
	assert_true(_order(state, 1, SOUTH))
	assert_eq([state.units[1]["province"], state.units[1]["route"], state.shells(1)], [WEST, [], SOUTH])
	assert_false(state.is_idle(1), "it has a task")
	assert_false(state.in_battle(1))
	state.tick()
	assert_between(100.0 - state.units[2]["strength"], 1.6 * 0.8, 1.6 * 1.2, "4 × 4 ÷ (4 × 1.25), random 0.8–1.2, half without scouts")
	assert_eq(state.units[1]["strength"], 100.0, "nothing shoots back")
	assert_false(state.battle_at(SOUTH), "shelling is no battle")
	_tick(state, 24 * 5)
	assert_eq(state.units[1]["province"], WEST)
	assert_eq(state.controller_of(SOUTH), "BEL")


func test_shelling_alone_wears_down_to_the_limit_and_no_further() -> void:
	for case: Array in [[["infantry"], 19], [["infantry", "infantry"], 38]]:
		var state: GameState = _state(["artillery"], case[0])
		_order(state, 1, SOUTH)
		var hours := 0
		while state.units[2]["strength"] > LIMIT and hours < 100:
			state.tick()
			hours += 1
		assert_between(hours, case[1] - 3, case[1] + 3, "%s" % [case[0]])
		_tick(state, 48)
		assert_eq(state.units[2]["strength"], LIMIT, "it doesn't recover either")
		assert_true(_is_shelling(state, 1), "the guns go on")


func test_a_division_below_the_limit_loses_nothing_and_does_not_recover() -> void:
	var state: GameState = _state(["artillery"], ["infantry"])
	state.units[2]["strength"] = 40.0
	_order(state, 1, SOUTH)
	_tick(state, 24)
	assert_eq(state.units[2]["strength"], 40.0)
	_order(state, 1, WEST)
	_tick(state, 24)
	assert_almost_eq(state.units[2]["strength"], 44.0, 0.001, "it recovers once the guns stop")


func test_guns_recover_while_they_shell() -> void:
	var state: GameState = _state(["artillery"], ["infantry"])
	state.units[1]["strength"] = 50.0
	_order(state, 1, SOUTH)
	_tick(state, 6)
	assert_almost_eq(state.units[1]["strength"], 51.0, 0.001)


func test_terrain_weakens_the_shells() -> void:
	for case: Array in [["hills", 0.8], ["forest", 0.7], ["city", 0.6], ["mountains", 0.3]]:
		var plains: GameState = _state(["artillery"], ["infantry"])
		var state: GameState = _state(["artillery"], ["infantry"], case[0])
		for s: GameState in [plains, state]:
			_order(s, 1, SOUTH)
			s.tick()
		assert_almost_eq(100.0 - state.units[2]["strength"], (100.0 - plains.units[2]["strength"]) * case[1], 0.0001, case[0])


func test_only_enemy_guns_in_the_shelled_province_shoot_back() -> void:
	var state: GameState = _state(["artillery", "infantry"], ["artillery", "infantry", "armour"])
	state.add_unit("BEL", EAST, "artillery")
	_order(state, 1, SOUTH)
	assert_eq(state.gunfire(), {1: SOUTH, 3: WEST})
	_tick(state, 5)
	assert_lt(state.units[1]["strength"], 100.0, "the guns are hit")
	assert_eq(state.units[2]["strength"], 100.0, "the division next to them isn't")
	assert_eq(state.shells(3), 0, "shooting back is no order")
	_tick(state, 24 * 4)
	assert_eq(state.units[1]["strength"], LIMIT, "within the same limit")
	_order(state, 1, WEST)
	var strength: float = state.units[1]["strength"]
	_tick(state, 6)
	assert_gt(state.units[1]["strength"], strength, "silence on both sides")


func test_guns_next_door_join_an_attack_without_the_limit_and_unharmed() -> void:
	var state: GameState = _state(["artillery", "infantry", "infantry"], ["infantry", "artillery"])
	for id: int in [2, 3]:
		_to_border(state, id, WEST, SOUTH)
	_order(state, 1, SOUTH)
	var alone: GameState = _state(["infantry", "infantry"], ["infantry", "artillery"])
	for id: int in [1, 2]:
		_to_border(alone, id, WEST, SOUTH)
	state.tick()
	alone.tick()
	# 8 of attack becomes 12, with the same luck: the guns take no draw of their own.
	assert_almost_eq(100.0 - state.units[4]["strength"], (100.0 - alone.units[3]["strength"]) * 1.5, 0.0001)
	assert_eq(state.units[2]["strength"], alone.units[1]["strength"], "the defenders' fire is the same")
	assert_eq(state.battle(SOUTH)["attackers"], [2, 3])
	assert_false(state.in_battle(1))
	var lowest := 100.0
	for i: int in 100:
		state.tick()
		if not state.units.has(4):
			break
		lowest = state.units[4]["strength"]
	assert_lt(lowest, LIMIT)
	assert_eq(state.units[1]["strength"], 100.0)


func test_the_guns_stop_when_the_last_enemy_is_gone_and_stay() -> void:
	var state: GameState = _state(["artillery", "armour", "armour"], ["infantry"])
	for id: int in [1, 2, 3]:
		_order(state, id, SOUTH)
	_tick(state, 24 * 4)
	assert_eq(state.controller_of(SOUTH), "NLD")
	assert_eq(state.units[1]["province"], WEST)
	assert_eq(state.units[1]["shelling"], 0)
	assert_true(state.is_idle(1))


func test_a_new_order_ends_the_shelling() -> void:
	var state: GameState = _state(["artillery"], ["infantry"])
	_order(state, 1, SOUTH)
	assert_true(_order(state, 1, NORTH))
	assert_eq([state.units[1]["shelling"], state.units[1]["route"]], [0, [NORTH]])


func test_peace_ends_the_shelling() -> void:
	var state: GameState = _state(["artillery"], ["infantry"])
	_order(state, 1, SOUTH)
	state._wars.clear()
	assert_eq(state.shells(1), 0, "not one more shot")
	state.tick()
	assert_eq(state.units[2]["strength"], 100.0)
	assert_eq(state.units[1]["shelling"], 0)


func test_the_shelling_ends_when_the_province_changes_hands() -> void:
	var state: GameState = _state(["artillery"], ["infantry"])
	_order(state, 1, SOUTH)
	state.units.erase(2)
	state.set_controller(SOUTH, "NLD")
	state.tick()
	assert_eq(state.units[1]["shelling"], 0)
	assert_true(state.is_idle(1))


func test_guns_under_attack_defend_themselves_and_shell_on_afterwards() -> void:
	var state: GameState = _state(["artillery", "infantry", "infantry"], ["infantry", "infantry"])
	_order(state, 1, SOUTH)
	_to_border(state, 4, SOUTH, WEST)
	state.tick()
	assert_true(state.in_battle(1))
	assert_eq(state.gunfire(), {})
	assert_eq(state.units[5]["strength"], 100.0, "no shells next door")
	for i: int in 24 * 5:
		if not state.units.has(4):
			break
		state.tick()
	assert_true(state.units.has(1))
	assert_eq(state.shells(1), SOUTH)


func test_guns_that_are_reached_lose_to_one_infantry_division() -> void:
	var state: GameState = _state(["artillery"], ["infantry"])
	var expected: Dictionary = Odds.forecast(state, WEST, {2: 0}, {1: 0})
	assert_true(expected["won"])
	assert_almost_eq(expected["attackers_left"], 0.6, 0.03)
	_to_border(state, 2, SOUTH, WEST)
	_tick(state, 24 * 5)
	assert_false(state.units.has(1))
	assert_eq(state.controller_of(WEST), "BEL")


func test_retreating_guns_forget_their_target() -> void:
	var state: GameState = _state(["artillery"], ["infantry"])
	_order(state, 1, SOUTH)
	_to_border(state, 2, SOUTH, WEST)
	state.tick()
	assert_true(RetreatCommand.new("NLD", WEST).apply(state))
	assert_eq(state.units[1]["shelling"], 0)
	assert_eq(state.units[1]["province"], NORTH)


func test_guns_further_away_march_next_to_the_target_over_own_ground_first() -> void:
	var state: GameState = _state([], ["infantry"])
	var guns: int = state.add_unit("NLD", NORTH, "artillery")
	assert_true(_order(state, guns, SOUTH))
	assert_eq(state.units[guns]["route"], [WEST])
	assert_eq([state.shells(guns), state.units[guns]["shelling"]], [0, SOUTH], "not from the road")
	_tick(state, state.eta_hours(guns))
	assert_eq(state.units[guns]["province"], WEST)
	assert_eq(state.shells(guns), SOUTH)
	assert_lt(state.units[1]["strength"], 100.0)


func test_a_leg_underway_is_finished_before_the_guns_shell() -> void:
	var state: GameState = _state(["artillery"], [])
	state.add_unit("BEL", EAST)
	_order(state, 1, NORTH)
	_tick(state, 10)
	assert_true(_order(state, 1, EAST), "North is next to East")
	assert_eq(state.units[1]["route"], [NORTH])
	_tick(state, state.eta_hours(1))
	assert_eq(state.shells(1), EAST)


func test_guns_never_take_ground() -> void:
	var state: GameState = _state(["artillery"], [])
	assert_false(_order(state, 1, SOUTH), "nobody there to shell")
	assert_true(state.is_idle(1))
	var away: int = state.add_unit("NLD", NORTH, "artillery")
	assert_true(_order(state, away, SOUTH), "but it moves up")
	_tick(state, 24 * 6)
	assert_eq(state.units[away]["province"], WEST)
	assert_true(state.is_idle(away))
	assert_eq(state.controller_of(SOUTH), "BEL")


func test_guns_turn_round_when_the_enemy_takes_the_province_they_march_to() -> void:
	var state: GameState = _state(["artillery"], [])
	_order(state, 1, NORTH)
	_tick(state, 10)
	state.set_controller(NORTH, "BEL")
	assert_eq(state.units[1]["route"], [])
	_tick(state, 24)
	assert_eq([state.units[1]["province"], state.units[1]["progress_km"], state.controller_of(NORTH)], [WEST, 0.0, "BEL"])


func test_guns_turn_round_before_a_province_enemies_stand_in() -> void:
	var state: GameState = _state(["artillery"], [])
	state.add_unit("BEL", NORTH)
	state.set_route(1, PackedInt32Array([WEST, NORTH]))
	for i: int in 24 * 8:
		state.tick()
		assert_false(state.attacking(1))
	assert_eq(state.units[1]["province"], WEST)


func test_the_target_is_saved_and_older_saves_load() -> void:
	var state: GameState = _state(["artillery"], ["infantry", "artillery"])
	_order(state, 1, SOUTH)
	_tick(state, 3)
	var loaded: GameState = GameState.from_dict(state.to_dict(), ProvinceIndex.load_from(FIXTURE))  # exact, unlike JSON
	assert_eq(loaded.shells(1), SOUTH)
	_tick(state, 30)
	_tick(loaded, 30)
	assert_eq(loaded.to_json(), state.to_json())
	var old: Dictionary = JSON.parse_string(state.to_json())
	for unit: Dictionary in old["units"].values():
		unit.erase("shelling")
	assert_eq(GameState.from_dict(old, ProvinceIndex.load_from(FIXTURE)).units[1]["shelling"], 0)


func test_odds_count_the_guns_that_are_ordered_along() -> void:
	var state: GameState = _state(["infantry", "infantry", "artillery"], ["infantry", "infantry"])
	var without: Dictionary = Odds.choices(state, [1, 2])[SOUTH]
	var with_guns: Dictionary = Odds.choices(state, [1, 2, 3])[SOUTH]
	assert_false(without["won"])
	assert_true(with_guns["won"])
	assert_almost_eq(with_guns["attackers_left"], 0.48, 0.03)
	assert_eq([with_guns["attackers"].keys(), with_guns["guns"]], [[1, 2], {3: 0}])
	assert_eq(Odds.choices(state, [3])[SOUTH]["odds"], "shell", "alone they only shell")
	for id: int in [1, 2, 3]:
		_order(state, id, SOUTH)
	assert_eq(Odds.at(state, SOUTH, "NLD")["guns"], {3: 0})
	assert_eq(Odds.at(state, SOUTH, "NLD")["won"], true)


func test_odds_match_simulated_battles_with_guns() -> void:
	for terrain: Variant in [null, "hills", "city"]:
		var ahead: GameState = _state(["infantry", "infantry", "infantry", "artillery"], ["infantry"], terrain)
		var expected: Dictionary = Odds.choices(ahead, [1, 2, 3, 4])[SOUTH]
		for p_seed: int in range(1, 6):
			var state: GameState = _state(["infantry", "infantry", "infantry", "artillery"], ["infantry"], terrain, p_seed)
			for id: int in [1, 2, 3]:
				_to_border(state, id, WEST, SOUTH)
			_order(state, 4, SOUTH)
			var hours := 0
			while state.battle_at(SOUTH):
				state.tick()
				hours += 1
			assert_almost_eq(float(hours), float(expected["hours"]), expected["hours"] * 0.2 + 1.0, "%s, seed %d" % [terrain, p_seed])


func test_guns_on_their_way_join_the_odds_when_they_arrive() -> void:
	var state: GameState = _state(["infantry", "infantry"], ["infantry"])
	var guns: int = state.add_unit("NLD", NORTH, "artillery")
	_order(state, guns, SOUTH)
	_to_border(state, 1, WEST, SOUTH)
	assert_eq(Odds.at(state, SOUTH, "NLD")["guns"], {guns: state.eta_hours(guns)})


## All Dutch divisions in one army facing Belgium, standing where they are, with a plan.
func _plan(state: GameState, targets: Array) -> void:
	var mine: Array = state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == "NLD")
	AssignArmyCommand.new("NLD", mine).apply(state)
	state.armies[1]["front"] = "BEL"
	assert_true(SetPlanCommand.new("NLD", 1, targets).apply(state))


func _start(state: GameState) -> void:
	assert_true(RunPlanCommand.new("NLD", 1, true).apply(state))


func test_a_plan_moves_its_guns_up_to_shell_the_target() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry"], ["infantry"])
	var guns: int = state.add_unit("NLD", NORTH, "artillery")
	_plan(state, [SOUTH])
	_start(state)
	assert_eq([state.units[guns]["route"], state.units[guns]["shelling"]], [[WEST], SOUTH])
	assert_eq(state.units[1]["route"], [SOUTH], "good odds don't wait for slow guns")


func test_a_plan_shells_first_when_that_makes_the_odds_good() -> void:
	var state: GameState = _state(["infantry", "infantry", "artillery"], ["infantry", "infantry"], "hills")
	_plan(state, [SOUTH])
	_start(state)
	assert_true(state.armies[1]["attacking"])
	assert_eq([state.shells(3), state.units[1]["route"]], [SOUTH, []], "the attack waits")
	assert_eq(state.armies[1]["waits"], [3], "for its guns")
	var hours := 0
	while state.units[1]["route"].is_empty() and hours < 24 * 5:
		state.tick()
		hours += 1
	assert_eq(state.units[1]["route"], [SOUTH])
	assert_eq(state.shells(3), SOUTH, "the guns go on during the attack")
	_tick(state, 24 * 5)
	assert_eq(state.controller_of(SOUTH), "NLD")


func test_the_guns_of_a_plan_follow_to_the_next_target_and_never_march_in() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry", "infantry", "artillery"], ["infantry"])
	for i: int in 4:
		state.add_unit("BEL", EAST)
	_plan(state, [SOUTH, EAST])
	_start(state)
	var shelled: Dictionary = {}
	var alone := 0
	for i: int in 24 * 25:
		state.tick()
		shelled[state.shells(5)] = true
		var here: int = state.units[5]["province"]
		assert_false(state.attacking(5))
		assert_eq(state.controller_of(here), "NLD")
		var beside: bool = Fronts.posts(state, "NLD").has(here)
		alone = alone + 1 if not beside and state.units[5]["route"].is_empty() and state.armies[1]["front"] != "" else 0
		assert_lt(alone, RuleCheck.MAX_ALONE_HOURS)
	assert_eq(state.controller_of(EAST), "NLD")
	assert_true(shelled.has(SOUTH) and shelled.has(EAST), "%s" % shelled)


func test_guns_do_not_hold_a_province_for_the_other_divisions() -> void:
	var state: GameState = _state(["infantry", "artillery", "artillery", "artillery"], ["infantry"])
	state.add_unit("NLD", NORTH)
	for i: int in 2:
		state.add_unit("BEL", EAST)
	_plan(state, [])
	Fronts.run(state)
	assert_eq(state.units[1]["route"], [], "it stays with the guns")


func test_guns_without_another_division_go_back_to_one() -> void:
	for shelling: int in [0, EAST]:
		for attacking: bool in [false, true]:
			var state: GameState = _state(["infantry", "infantry"], [])
			var gun: int = state.add_unit("NLD", SOUTH, "artillery")
			state.set_controller(SOUTH, "NLD")
			for i: int in 9:
				state.add_unit("BEL", EAST)
			_plan(state, [EAST])
			state.units[gun]["shelling"] = shelling
			state.armies[1]["attacking"] = attacking
			Fronts.run(state)
			var post: Array = state.units[gun]["route"].slice(-1) if not state.units[gun]["route"].is_empty() else [SOUTH]
			assert_true(range(1, 3).any(func(id: int) -> bool: return (state.units[id]["route"].slice(-1) if not state.units[id]["route"].is_empty() else [WEST]) == post), "shelling %d, attacking %s" % [shelling, attacking])
			state.units.erase(1)
			state.units.erase(2)
			state.armies[1]["units"] = [gun]
			state.add_unit("NLD", WEST)
			state.set_route(gun, PackedInt32Array([SOUTH]))
			Fronts.run(state)
			assert_eq(state.units[gun]["route"], [WEST], "to a division outside the army")
			state.set_route(gun, PackedInt32Array([SOUTH]))
			state.armies[1]["detached"] = [gun]
			Fronts.run(state)
			assert_eq(state.units[gun]["route"], [], "not when ordered by hand")


func test_a_scout_is_no_company_for_guns() -> void:
	var state: GameState = _state(["infantry"], [])
	state.set_controller(SOUTH, "NLD")
	var gun: int = state.add_unit("NLD", SOUTH, "artillery")
	state.add_unit("NLD", SOUTH, "armoured_car")
	for i: int in 3:
		state.add_unit("BEL", EAST)
	_plan(state, [])
	state.armies[1]["detached"] = [1]  # the infantry stays in West
	Fronts.run(state)
	assert_eq(state.units[gun]["route"], [WEST])


func test_guns_wait_for_a_division_that_is_there_before_they_could_be_with_another() -> void:
	for days: float in [0.4, 2.0, 5.0]:  # the guns need 3.3 days to West
		var state: GameState = _state(["infantry"], [])
		state.set_controller(SOUTH, "NLD")
		var gun: int = state.add_unit("NLD", SOUTH, "artillery")
		for i: int in 3:
			state.add_unit("BEL", EAST)
		_plan(state, [])
		state.add_unit("NLD", WEST)  # not in the army, so it stays
		state.units[1]["province"] = NORTH
		state.set_route(1, PackedInt32Array([NORTH, WEST, SOUTH]))
		state.units[1]["progress_km"] = state.distance_km(NORTH, WEST) + state.distance_km(WEST, SOUTH) - 40.0 * days
		Fronts.run(state)
		assert_eq(state.units[gun]["route"], [] if days < 3.0 else [WEST], "%.1f days" % days)


func test_guns_set_out_for_a_target_when_a_division_is_there_before_them() -> void:
	for from: int in [WEST, NORTH]:  # 2.5 and 5.7 days from South; the guns need 3.3 from West
		var state: GameState = _state([], [])
		state.set_controller(SOUTH, "NLD")
		var gun: int = state.add_unit("NLD", WEST, "artillery")
		state.add_unit("BEL", EAST)
		for i: int in 3:
			state.set_route(state.add_unit("NLD", from), PackedInt32Array([WEST, SOUTH] if from == WEST else [NORTH, WEST, SOUTH]))
		_plan(state, [EAST])
		state.armies[1]["attacking"] = true
		Fronts.run(state)
		assert_eq(state.units[gun]["route"], [SOUTH] if from == WEST else [], "from %d" % from)


## The guns are in South, next to East; the infantry stands in North, next to it too, and nobody is on the way to South.
func test_guns_beside_the_target_stay_alone_only_for_an_attack_now_or_once_they_have_shelled() -> void:
	for defenders: int in [1, 4, 9]:
		var state: GameState = _state([], [])
		state.set_controller(SOUTH, "NLD")
		var gun: int = state.add_unit("NLD", SOUTH, "artillery")
		for i: int in 4:
			state.add_unit("NLD", NORTH)
		for i: int in defenders:
			state.add_unit("BEL", EAST)
		_plan(state, [EAST])
		state.armies[1]["attacking"] = true
		Fronts.run(state)
		assert_eq(state.attacking(2) or state.units[2]["route"].slice(-1) == [EAST], defenders == 1)
		assert_eq([state.units[gun]["shelling"], state.units[gun]["route"].is_empty()], [EAST if defenders < 9 else 0, defenders < 9], "%d defenders" % defenders)
		assert_eq(state.armies[1]["waits"], [gun] if defenders == 4 else [])
		if defenders < 9:
			Fronts.run(state)
			assert_eq([state.units[gun]["shelling"], state.units[gun]["route"]], [EAST, []], "also at the next look")


func test_guns_that_shell_the_target_go_back_while_the_plan_waits_for_divisions_far_away() -> void:
	for way: Array in [[WEST, SOUTH], [WEST]]:
		var state: GameState = _state(["infantry"], [])
		state.set_controller(SOUTH, "NLD")
		var gun: int = state.add_unit("NLD", SOUTH, "artillery")
		for i: int in 5:
			state.set_route(state.add_unit("NLD", NORTH), PackedInt32Array([NORTH] + way))
		for i: int in 12:
			state.add_unit("BEL", EAST)
		_plan(state, [EAST])
		state.armies[1]["attacking"] = true
		state.units[gun]["shelling"] = EAST
		Fronts.run(state)
		assert_true(state.armies[1]["attacking"])
		assert_eq(state.units[gun]["route"], [WEST], "the others march over %s" % [way])


## South is empty but not taken yet, and the next target lies behind it.
func test_guns_stay_while_the_target_they_shelled_is_taken() -> void:
	var state: GameState = _state(["infantry", "infantry", "artillery"], [])
	state.add_unit("NLD", NORTH)
	for i: int in 3:
		state.add_unit("BEL", EAST)
	_plan(state, [SOUTH, EAST])
	for id: int in [1, 2]:
		_to_border(state, id, WEST, SOUTH)
	state.armies[1]["attacking"] = true
	Fronts.run(state)
	assert_eq(state.units[3]["route"], [], "not to North, where the enemy is stronger")
	while state.controller_of(SOUTH) == "BEL":
		state.tick()
	Fronts.run(state)
	assert_eq([state.units[3]["route"], state.units[3]["shelling"]], [[SOUTH], EAST])


func test_a_plan_does_not_wait_for_guns_a_week_away_and_the_map_does_not_count_them() -> void:
	for guns_in: int in [WEST, NORTH]:  # 100 and 228 km from South
		var state: GameState = _state([], [])
		state.set_controller(SOUTH, "NLD")
		for i: int in 2:
			state.add_unit("NLD", SOUTH)
		var gun: int = state.add_unit("NLD", guns_in, "artillery")
		for i: int in 2:
			state.add_unit("BEL", EAST)
		state._provinces.get_province(EAST)["terrain"] = "hills"
		_plan(state, [EAST])
		if guns_in == NORTH:
			state.set_route(gun, PackedInt32Array([NORTH, WEST]))  # standing there it could shell East
		assert_eq(Odds.of_plan(state, 1)[EAST]["guns"], {gun: 0} if guns_in == WEST else {})
		_start(state)
		assert_eq(state.armies[1]["attacking"], guns_in == WEST)
		state._provinces.get_province(EAST)["terrain"] = null


func test_the_odds_of_a_plan_count_the_guns_of_the_army() -> void:
	var state: GameState = _state(["infantry", "infantry", "artillery"], ["infantry"])
	_plan(state, [SOUTH, EAST])
	for target: int in [SOUTH, EAST]:
		assert_eq(Odds.of_plan(state, 1)[target]["guns"], {3: 0})
	state.armies[1]["detached"] = [3]
	assert_eq(Odds.of_plan(state, 1)[SOUTH]["guns"], {}, "not those ordered away")


func test_a_plan_does_not_wait_for_guns_that_cannot_help_or_come() -> void:
	for guns_in: int in [WEST, ISLAND]:
		var state: GameState = _state(["infantry", "infantry"], ["infantry", "infantry"] if guns_in == ISLAND else ["infantry", "infantry", "infantry", "infantry"])
		state.set_owner(ISLAND, "NLD")
		state.set_controller(ISLAND, "NLD")
		var guns: int = state.add_unit("NLD", guns_in, "artillery")
		_plan(state, [SOUTH])
		_start(state)
		assert_false(state.armies[1]["attacking"])
		assert_eq(state.units[guns]["shelling"], 0)


## Two divisions with guns fight at the border of South, which more Belgians have joined.
func test_a_battle_that_only_the_guns_keep_going_is_broken_off() -> void:
	for case: Array in [[["artillery", "artillery"], true], [[], true], [["artillery", "artillery"], false]]:
		var guns: Array = case[0]
		var state: GameState = _state(["infantry", "infantry", "infantry"] + guns, ["infantry", "infantry", "infantry", "infantry"])
		_plan(state, [SOUTH])
		for id: int in range(4, 4 + guns.size()):
			assert_true(_order(state, id, SOUTH))
		state.armies[1]["detached"] = []
		for id: int in [1, 2, 3]:
			_to_border(state, id, WEST, SOUTH)
		var odds: Dictionary = Odds.at(state, SOUTH, "NLD")
		assert_eq([odds["odds"], odds["won"]], ["even", true] if not guns.is_empty() else ["poor", false])
		state.armies[1]["attacking"] = case[1]  # or its plan was stopped
		watch_signals(state)
		Fronts.run(state)
		for id: int in [1, 2, 3]:
			assert_false(state.attacking(id))
		var said: Array = range(get_signal_emit_count(state, "events")).map(func(i: int) -> Dictionary: return get_signal_parameters(state, "events", i)[0][0]).filter(func(e: Dictionary) -> bool: return e["type"] == "attack_broken_off")
		assert_eq(said.map(func(e: Dictionary) -> bool: return e["without_guns"]), [not guns.is_empty()])


func test_an_army_counts_on_the_guns_of_another_with_the_same_target() -> void:
	var state: GameState = _state(["infantry", "infantry", "artillery"], ["infantry", "infantry"], "hills")
	_plan(state, [SOUTH])
	AssignArmyCommand.new("NLD", [3]).apply(state)
	state.armies[2]["front"] = "BEL"
	assert_true(SetPlanCommand.new("NLD", 2, [SOUTH]).apply(state))
	state.armies[1]["attacking"] = true
	state.armies[2]["attacking"] = true
	assert_eq(Odds.of_plan(state, 1)[SOUTH]["guns"], {3: 0})
	Fronts.run(state)
	assert_true(state.armies[1]["attacking"], "it waits for the shelling")
	assert_eq(state.shells(3), SOUTH)
	_tick(state, 24 * 10)
	assert_eq(state.controller_of(SOUTH), "NLD")


func test_a_plan_leaves_guns_ordered_by_hand_alone() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry", "artillery"], ["infantry"])
	state.add_unit("BEL", EAST)
	_plan(state, [SOUTH])
	assert_true(_order(state, 4, NORTH))
	_start(state)
	assert_eq([state.units[4]["route"], state.units[4]["shelling"]], [[NORTH], 0])


func test_guns_do_not_keep_a_plan_going_that_is_too_weak() -> void:
	var state: GameState = _state(["artillery", "infantry"], ["infantry", "infantry", "infantry"])
	AssignArmyCommand.new("NLD", [1, 2]).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL", [WEST]).apply(state)
	SetPlanCommand.new("NLD", 1, [SOUTH]).apply(state)
	state.units[1]["shelling"] = SOUTH
	state.units[2]["route"] = []
	RunPlanCommand.new("NLD", 1, true).apply(state)
	assert_false(state.armies[1]["attacking"])


func test_the_ai_never_sends_guns_into_a_counterattack() -> void:
	var state: GameState = _state(["artillery", "artillery", "artillery", "artillery", "infantry"], ["infantry"])
	state.set_owner(SOUTH, "NLD")
	state.capitals["NLD"] = NORTH
	state.player = "BEL"
	state.ai_enabled = true
	for i: int in 24 * 6:
		state.tick()
		for id: int in range(1, 5):
			assert_true(not state.units.has(id) or state.controller_of(state.units[id]["province"]) == "NLD" and not state.attacking(id))


func test_reinforcements_for_an_attack_are_never_guns() -> void:
	var state: GameState = _state(["infantry", "artillery"], ["infantry"])
	_to_border(state, 1, WEST, SOUTH)
	assert_eq(ReinforceCommand.choose(state, "NLD", SOUTH), {})
	_to_border(state, 3, SOUTH, WEST)
	state.units[2]["province"] = NORTH
	state._update_battles()
	assert_eq(ReinforceCommand.choose(state, "NLD", WEST).keys(), [2], "they may help to defend")


func test_without_shelling_a_battle_draws_the_same_luck() -> void:
	var with_guns: GameState = _state(["infantry", "infantry", "artillery"], ["infantry"])
	var without: GameState = _state(["infantry", "infantry"], ["infantry"])
	for state: GameState in [with_guns, without]:
		_order(state, 1, SOUTH)
		_order(state, 2, SOUTH)
		_tick(state, 24 * 6)
	assert_eq(with_guns._rng.state, without._rng.state)
	assert_eq(with_guns.units[1]["strength"], without.units[1]["strength"])


func test_shelling_guns_see_the_other_targets_next_door() -> void:
	var state: GameState = _state([], ["infantry"])
	var guns: int = state.add_unit("NLD", NORTH, "artillery")
	state.set_owner(WEST, "BEL")
	state.set_controller(WEST, "BEL")
	state.add_unit("BEL", WEST)
	state.add_unit("BEL", EAST)
	_order(state, guns, EAST)
	assert_eq(state.shells(guns), EAST)
	var choices: Dictionary = Odds.choices(state, [guns])
	assert_eq(choices.keys(), [WEST], "not the one they shell already")
	assert_eq([choices[WEST]["odds"], choices[WEST]["guns"]], ["shell", {guns: 0}])
