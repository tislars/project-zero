extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5


## Dutch West against Belgian North, South and East, at war, with the Dutch army in West facing Belgium.
func _state(dutch: int, war: bool = true) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String], 3)
	state.fog = false
	for province: int in [NORTH, SOUTH, EAST]:
		state.set_owner(province, "BEL")
		state.set_controller(province, "BEL")
	if war:
		DeclareWarCommand.new("NLD", "BEL").apply(state)
	for i: int in dutch:
		SpawnUnitCommand.new("NLD", WEST).apply(state)
	AssignArmyCommand.new("NLD", range(1, dutch + 1)).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	return state


## North is Dutch too, and these divisions stand there; all stand still.
func _give_north(state: GameState, there: Array) -> void:
	state.set_owner(NORTH, "NLD")
	state.set_controller(NORTH, "NLD")
	for id: int in state.units:
		state.units[id]["route"] = []
		if there.has(id):
			state.units[id]["province"] = NORTH


func _plan(state: GameState, targets: Array) -> bool:
	return SetPlanCommand.new("NLD", 1, targets).apply(state)


func _start(state: GameState, on: bool = true) -> bool:
	return RunPlanCommand.new("NLD", 1, on).apply(state)


func _run(state: GameState, days: int) -> Array[Dictionary]:
	var seen: Array[Dictionary] = []
	for i: int in 24 * days:
		seen.append_array(state.tick())
	return seen


## The provinces that changed hands, in order.
func _taken(seen: Array[Dictionary]) -> Array:
	return seen.filter(func(e: Dictionary) -> bool: return e["type"] == "controller_changed").map(func(e: Dictionary) -> int: return e["province"])


func _halts(seen: Array[Dictionary]) -> Array:
	return seen.filter(func(e: Dictionary) -> bool: return e["type"] == "plan_halted").map(func(e: Dictionary) -> Array: return [e["reason"], e["province"]])


func test_one_division_takes_the_targets_in_order() -> void:
	var state: GameState = _state(1)
	assert_true(_plan(state, [SOUTH, EAST, NORTH]))
	assert_true(_start(state))
	var seen: Array[Dictionary] = _run(state, 25)
	assert_eq(_taken(seen), [SOUTH, EAST, NORTH])
	assert_eq(state.armies[1]["plan"], [])
	assert_false(state.armies[1]["attacking"])


func _belgian(state: GameState, province: int, count: int) -> void:
	for i: int in count:
		SpawnUnitCommand.new("BEL", province).apply(state)


## The provinces the Dutch divisions march to that are not Dutch.
func _attacked(state: GameState) -> Array:
	var result: Array = []
	for unit: Dictionary in state.units.values():
		if unit["owner"] == "NLD" and not unit["route"].is_empty() and state.controller_of(unit["route"].back()) != "NLD" and not result.has(unit["route"].back()):
			result.append(unit["route"].back())
	return result


func test_only_the_first_target_left_is_attacked() -> void:
	var state: GameState = _state(6)
	_belgian(state, SOUTH, 1)
	_plan(state, [SOUTH, EAST, NORTH])
	_start(state)
	assert_eq(_sent_to(state, SOUTH).size(), 6, "nobody goes to North, next door and undefended")
	var order: Array = []
	for i: int in 24 * 20:
		var next: Array = state.armies[1]["plan"].slice(0, 1)
		order.append_array(next.filter(func(p: int) -> bool: return not order.has(p)))
		for target: int in _attacked(state):
			assert_true(order.has(target), "%d is attacked in its turn" % target)
		state.tick()
	assert_eq(order, [SOUTH, EAST, NORTH])
	assert_eq(state.provinces_controlled_by("BEL"), [])


func test_a_first_target_that_is_too_strong_stops_the_plan() -> void:
	var state: GameState = _state(2)
	_belgian(state, SOUTH, 5)
	_plan(state, [SOUTH, NORTH])
	_start(state)
	assert_eq(_attacked(state), [], "North is free to take, but it isn't its turn")
	assert_false(state.armies[1]["attacking"])
	assert_eq(state.armies[1]["plan"], [SOUTH, NORTH])


func test_a_target_out_of_reach_stops_the_plan() -> void:
	var state: GameState = _state(2)
	_plan(state, [SOUTH, NORTH])
	state.set_controller(SOUTH, "FRA")
	_start(state)
	assert_eq(_attacked(state), [], "North is next door, but it isn't its turn")
	assert_false(state.armies[1]["attacking"])


func test_a_target_the_enemy_takes_back_comes_first_again() -> void:
	var state: GameState = _state(3)
	_plan(state, [SOUTH, EAST, NORTH])
	_start(state)
	while state.controller_of(EAST) != "NLD":
		state.tick()
	for id: int in state.units:
		state.units[id]["province"] = WEST
		state.units[id]["route"] = []
		state.units[id]["progress_km"] = 0.0
	state.set_controller(EAST, "BEL")
	state.set_controller(SOUTH, "BEL")
	Fronts.run(state)
	assert_eq(state.armies[1]["plan"], [SOUTH, EAST, NORTH], "in the order drawn")
	assert_eq(_attacked(state), [SOUTH])
	assert_eq(_taken(_run(state, 25)), [SOUTH, EAST, NORTH])


func test_changing_the_plan_keeps_what_was_taken_in_its_place() -> void:
	var state: GameState = _state(3)
	_plan(state, [SOUTH, EAST])
	_start(state)
	while state.controller_of(SOUTH) != "NLD":
		state.tick()
	Fronts.run(state)
	assert_true(_plan(state, [EAST, NORTH]))
	state.set_controller(SOUTH, "BEL")
	state.update_plan(1)
	assert_eq(state.armies[1]["plan"], [SOUTH, EAST, NORTH])
	assert_true(_plan(state, [SOUTH, EAST]))
	state.update_plan(1)
	assert_eq(state.armies[1]["plan"], [SOUTH, EAST], "a dropped target stays out")


func test_an_old_plan_is_forgotten() -> void:
	for how: String in ["done", "cleared", "front"]:
		var state: GameState = _state(3)
		_plan(state, [SOUTH] if how == "done" else [SOUTH, EAST])
		_start(state)
		while state.controller_of(SOUTH) != "NLD":
			state.tick()
		Fronts.run(state)
		match how:
			"cleared":
				_plan(state, [])
			"front":
				SetFrontCommand.new("NLD", 1, "").apply(state)
				SetFrontCommand.new("NLD", 1, "BEL").apply(state)
		state.set_controller(SOUTH, "BEL")
		assert_true(_plan(state, [NORTH]), how)
		state.update_plan(1)
		assert_eq(state.armies[1]["plan"], [NORTH], how)


func test_a_plan_that_finishes_while_stopped_is_forgotten() -> void:
	for how: String in ["stopped", "stopped, before the next look", "another army"]:
		var state: GameState = _state(3)
		_plan(state, [SOUTH, EAST])
		_start(state)
		while state.armies[1]["plan"] != [EAST]:
			state.tick()
		while _sent_to(state, EAST).is_empty():
			state.tick()
		_start(state, false)
		if how == "another army":
			state.set_controller(EAST, "NLD")
		while state.controller_of(EAST) != "NLD":
			state.tick()
		if how != "stopped, before the next look":
			state.update_plan(1)
			assert_eq(state.armies[1]["plan"], [], how)
		assert_true(_plan(state, [NORTH]), how)
		state.set_controller(SOUTH, "BEL")
		state.update_plan(1)
		assert_eq(state.armies[1]["plan"], [NORTH], how)


func test_a_target_dropped_right_after_it_was_taken_stays_out() -> void:
	var state: GameState = _state(3)
	_plan(state, [SOUTH, NORTH])
	state.set_controller(NORTH, "NLD")
	assert_true(_plan(state, [SOUTH]))
	state.set_controller(NORTH, "BEL")
	state.update_plan(1)
	assert_eq(state.armies[1]["plan"], [SOUTH])


func test_two_armies_attack_at_the_same_time() -> void:
	var state: GameState = _state(4)
	AssignArmyCommand.new("NLD", [3, 4]).apply(state)
	SetFrontCommand.new("NLD", 2, "BEL").apply(state)
	_plan(state, [SOUTH])
	SetPlanCommand.new("NLD", 2, [NORTH]).apply(state)
	_start(state)
	RunPlanCommand.new("NLD", 2, true).apply(state)
	assert_eq([_sent_to(state, SOUTH), _sent_to(state, NORTH)], [[1, 2], [3, 4]])


func test_two_divisions_do_not_leave_a_province_empty_together() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var by_name: Dictionary = {}
	for id: int in provinces.ids():
		by_name[provinces.get_province(id)["name"]] = id
	var state := GameState.create(provinces, ["NLD", "BEL"] as Array[String])
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	for province: String in ["Gelderland", "North Brabant", "North Brabant"]:
		state.add_unit("NLD", by_name[province])
	AssignArmyCommand.new("NLD", [1, 2, 3]).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	for id: int in state.units:
		state.units[id]["route"] = []
	_plan(state, [by_name["Liège"]])
	_start(state)
	assert_eq(_sent_to(state, by_name["Liège"]), [1], "which leaves Gelderland empty, and The Hague is empty too")
	assert_eq([2, 3].filter(func(id: int) -> bool: return state.is_idle(id)).size(), 1)


func test_a_plan_only_runs_when_started() -> void:
	var state: GameState = _state(3)
	_plan(state, [SOUTH])
	assert_eq(_taken(_run(state, 5)), [])


func _sent_to(state: GameState, target: int) -> Array:
	return state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == "NLD" and state.units[id]["route"] == [target])


func test_everyone_next_to_the_target_attacks() -> void:
	var state: GameState = _state(5)
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH])
	_start(state)
	assert_eq(_sent_to(state, SOUTH).size(), 5, "more than the odds ask for, so that it is over sooner")


func test_the_weakest_stays_to_hold_taken_ground() -> void:
	var state: GameState = _state(4)
	state.set_controller(SOUTH, "NLD")
	for id: int in state.units:
		state.units[id]["route"] = []
		state.units[id]["province"] = SOUTH
	state.units[2]["strength"] = 60.0
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	_plan(state, [EAST])
	_start(state)
	assert_eq(_sent_to(state, EAST), [1, 3, 4])


func test_divisions_on_taken_ground_do_not_go_back_to_own_ground() -> void:
	var state: GameState = _state(3)
	state.set_controller(SOUTH, "NLD")
	for id: int in state.units:
		state.units[id]["route"] = []
		state.units[id]["province"] = SOUTH
	_belgian(state, NORTH, 6)
	Fronts.run(state)
	for id: int in [1, 2, 3]:
		assert_eq([state.units[id]["province"], state.units[id]["route"]], [SOUTH, []], "they go on from there")


func test_divisions_behind_the_front_on_taken_ground_go_to_the_own_border() -> void:
	var state: GameState = _state(1)
	state.set_controller(SOUTH, "NLD")
	state.set_controller(EAST, "NLD")
	state.units[1]["route"] = []
	state.units[1]["province"] = EAST
	SetFrontCommand.new("NLD", 1, "BEL", [WEST]).apply(state)
	Fronts.run(state)
	assert_eq(state.units[1]["route"].back() if not state.units[1]["route"].is_empty() else 0, WEST)


## Two divisions in West against two weaker ones in South: good odds, but not ample. The third is this many hours from
## West, or passes it by.
func _good_odds_with_a_third(hours: float, joins: bool = true) -> GameState:
	var state: GameState = _state(3)
	_give_north(state, [3])
	state.units[3]["route"] = [WEST] if joins else [WEST, NORTH]
	state.units[3]["progress_km"] = state.distance_km(NORTH, WEST) - hours * state.km_per_hour(3)
	for i: int in 2:
		state.units[state.add_unit("BEL", SOUTH)]["strength"] = 85.0
	_plan(state, [SOUTH])
	var expected: Dictionary = Odds.forecast(state, SOUTH, {1: 0, 2: 0}, Odds.standing(state, SOUTH, "NLD"), [1, 2])
	assert_eq(expected["odds"], "good")
	assert_lt(expected["attackers_left"], Fronts.SAFE_LEFT)
	_start(state)
	return state


func test_an_attack_does_not_wait_for_a_division_moving_along_the_front() -> void:
	assert_eq(_sent_to(_good_odds_with_a_third(10.0, false), SOUTH), [1, 2])


func test_an_attack_waits_for_a_division_that_is_nearly_there() -> void:
	var state: GameState = _good_odds_with_a_third(10.0)
	assert_eq(_sent_to(state, SOUTH), [])
	assert_true(state.armies[1]["attacking"])
	_run(state, 1)
	assert_eq(_sent_to(state, SOUTH), [1, 2, 3], "all together")


func test_everyone_next_to_the_target_stays_while_the_attack_waits() -> void:
	var state: GameState = _state(4)
	_give_north(state, [4])
	state.units[4]["route"] = [WEST]
	state.units[4]["progress_km"] = state.distance_km(NORTH, WEST) - 10.0 * state.km_per_hour(4)
	for i: int in 2:
		state.units[state.add_unit("BEL", SOUTH)]["strength"] = 85.0
	var defenders: Dictionary = Odds.standing(state, SOUTH, "NLD")
	assert_true(Odds.is_good(Odds.forecast(state, SOUTH, {1: 0, 2: 0}, defenders, [1, 2])), "two would be enough")
	assert_lt(Odds.forecast(state, SOUTH, {1: 0, 2: 0, 3: 0}, defenders, [1, 2, 3])["attackers_left"], Fronts.SAFE_LEFT)
	_plan(state, [SOUTH])
	_start(state)
	for id: int in [1, 2, 3]:
		assert_eq(state.units[id]["route"], [], "division %d waits" % id)


func test_an_attack_with_good_odds_does_not_wait_for_a_division_far_away() -> void:
	assert_eq(_sent_to(_good_odds_with_a_third(50.0), SOUTH), [1, 2])


func test_divisions_gather_before_they_attack() -> void:
	var state: GameState = _state(2)
	state.set_owner(NORTH, "NLD")
	state.set_controller(NORTH, "NLD")
	state.units[2]["province"] = NORTH
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	state.units[1]["route"] = []
	state.units[2]["route"] = []
	_plan(state, [SOUTH])
	_start(state)
	assert_eq(state.units[1]["route"], [], "waits next to the target")
	assert_eq(state.units[2]["route"], [WEST], "comes over")
	_run(state, 4)
	assert_eq(state.units[1]["route"], [SOUTH])
	assert_eq(state.units[2]["route"], [SOUTH], "they go in together")


func test_no_more_divisions_gather_than_the_attack_needs() -> void:
	var state: GameState = _state(4)
	_give_north(state, [1, 2, 3, 4])
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	SpawnUnitCommand.new("BEL", EAST).apply(state)  # so North needs its front too
	_plan(state, [SOUTH])
	_start(state)
	for i: int in 24:
		state.tick()
	assert_eq(range(1, 5).filter(func(id: int) -> bool: return state.units[id]["route"] == [WEST]).size(), 2)


func test_a_plan_waits_for_divisions_on_their_way_along_the_front() -> void:
	var state: GameState = _state(1)
	_give_north(state, [])
	state.set_route(1, PackedInt32Array([WEST, NORTH]))
	_plan(state, [SOUTH])
	_start(state)
	assert_true(state.armies[1]["attacking"], "not too weak, only busy")
	assert_eq(_taken(_run(state, 12)), [SOUTH])


func test_fast_and_slow_divisions_arrive_together() -> void:
	var state: GameState = _state(3)
	state.units[1]["type"] = "armour"
	for i: int in 2:
		SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH])
	_start(state)
	while not state.battle_at(SOUTH):
		state.tick()
	for i: int in Ai.EVERY_HOURS:
		state.tick()
	assert_true(range(1, 4).all(state.attacking))


func test_an_attack_that_turns_hopeless_is_broken_off() -> void:
	var state: GameState = _state(2)
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH])
	_start(state)
	for i: int in 4:
		SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	assert_eq(_halts(_run(state, 10)), [["too_weak", SOUTH]])
	assert_eq([1, 2].all(func(id: int) -> bool: return state.units.has(id)), true, "both got away")


func test_a_plan_with_a_lost_link_can_still_be_shortened() -> void:
	var state: GameState = _state(2)
	_plan(state, [SOUTH, EAST])
	state.armies[1]["plan"] = [EAST, NORTH]  # as if another army took South and lost it again, and North can't be reached
	assert_false(_plan(state, [EAST, SOUTH]))
	assert_true(_plan(state, [EAST]), "dropping the last target is always possible")


func test_stop_keeps_the_plan_and_start_goes_on() -> void:
	var state: GameState = _state(3)
	_plan(state, [SOUTH, EAST])
	_start(state)
	while state.controller_of(SOUTH) != "NLD":
		state.tick()
	assert_true(_start(state, false))
	assert_eq(_taken(_run(state, 6)), [])
	assert_eq(state.armies[1]["plan"].back(), EAST)
	assert_true(_start(state))
	assert_eq(_taken(_run(state, 8)), [EAST])


func test_too_weak_an_army_pauses_and_says_so() -> void:
	var state: GameState = _state(1)
	for i: int in 3:
		SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH])
	_start(state)
	assert_false(state.armies[1]["attacking"])
	assert_eq(state.units[1]["route"], [], "no suicide attack")
	assert_eq(state.armies[1]["plan"], [SOUTH], "the plan stays")


func test_a_target_that_can_no_longer_be_reached_pauses_the_plan() -> void:
	var state: GameState = _state(2)
	_plan(state, [SOUTH, EAST])
	_start(state)
	for list: String in ["plan", "drawn"]:
		state.armies[1][list] = [EAST]  # as if another army took South and lost it again
	for id: int in [1, 2]:
		state.units[id]["route"] = []
	assert_eq(_halts(_run(state, 1)), [["unreachable", EAST]])
	assert_false(state.armies[1]["attacking"])
	assert_eq(state.armies[1]["plan"], [EAST])


func test_a_target_that_becomes_neutral_calls_the_attack_back() -> void:
	var state: GameState = _state(2)
	_plan(state, [SOUTH])
	_start(state)
	for i: int in 10:
		state.tick()
	assert_eq(state.units[1]["route"], [SOUTH])
	state.set_controller(SOUTH, "FRA")
	assert_eq(_halts(_run(state, 5)), [["unreachable", SOUTH]])
	assert_eq(state.controller_of(SOUTH), "FRA")
	for id: int in [1, 2]:
		assert_eq(state.units[id]["province"], WEST)
		assert_true(state.is_idle(id), "back on the front")


func test_a_finished_plan_says_so() -> void:
	var state: GameState = _state(2)
	_plan(state, [SOUTH])
	_start(state)
	assert_eq(_halts(_run(state, 5)), [["done", 0]])


func test_bad_plans_are_refused() -> void:
	var state: GameState = _state(2)
	assert_false(_plan(state, [EAST]), "not next to own ground or an earlier target")
	assert_true(_plan(state, [SOUTH, EAST]))
	assert_false(_plan(state, [SOUTH, SOUTH]), "twice")
	assert_false(_plan(state, [WEST]), "own ground")
	assert_false(_plan(state, [ISLAND]), "not the enemy's")
	assert_false(_plan(state, [99]), "unknown")
	assert_false(SetPlanCommand.new("BEL", 1, [SOUTH]).apply(state), "not its army")
	assert_eq(state.armies[1]["plan"], [SOUTH, EAST])
	SetFrontCommand.new("NLD", 1, "").apply(state)
	assert_eq(state.armies[1]["plan"], [], "no front, no plan")
	assert_false(_plan(state, [SOUTH]))


func test_a_plan_can_be_drawn_in_peace_but_not_started() -> void:
	var state: GameState = _state(2, false)
	assert_true(_plan(state, [SOUTH]))
	assert_false(_start(state))
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	assert_true(_start(state))
	assert_false(_start(state), "already running")


func test_plans_survive_a_save() -> void:
	var state: GameState = _state(4)
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	_plan(state, [SOUTH, EAST, NORTH])
	_start(state)
	_run(state, 3)
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.armies, state.armies)
	_run(state, 15)
	_run(loaded, 15)
	assert_eq(loaded.to_json(), state.to_json())


func test_a_plan_from_a_save_from_an_older_version_goes_on() -> void:
	var state: GameState = _state(3)
	_plan(state, [SOUTH, EAST])
	_start(state)
	var old: Dictionary = JSON.parse_string(state.to_json())
	old["armies"]["1"].erase("drawn")
	old["armies"]["1"].erase("waits")
	var loaded: GameState = GameState.from_json(JSON.stringify(old), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.armies, state.armies)
	assert_eq(_taken(_run(loaded, 20)), [SOUTH, EAST])


## Two divisions attack South, which then gets four more defenders.
func _hopeless_battle() -> GameState:
	var state: GameState = _state(2)
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH, EAST])
	_start(state)
	while not state.attacking(1):
		state.tick()
	for i: int in 4:
		SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	return state


func test_hopeless_attacks_are_broken_off_after_the_plan_stops_too() -> void:
	for how: String in ["stop", "drop", "unreachable"]:
		var state: GameState = _hopeless_battle()
		match how:
			"stop":
				assert_true(_start(state, false))
			"drop":
				assert_true(_plan(state, []))
			"unreachable":
				for list: String in ["plan", "drawn"]:
					state.armies[1][list] = [EAST]
		_run(state, 5)
		assert_eq([1, 2].filter(func(id: int) -> bool: return state.units.has(id)), [1, 2], how)
		assert_eq(state.controller_of(SOUTH), "BEL")


func test_a_division_moving_along_the_front_is_not_pulled_back() -> void:
	var state: GameState = _state(4)
	_give_north(state, [2, 3, 4])
	MoveUnitCommand.new(1, NORTH).apply(state)
	state.armies[1]["detached"] = []
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	MoveUnitCommand.new(5, WEST).apply(state)
	while not state.attacking(1):
		state.tick()
	Fronts.run(state)
	assert_eq(state.units[1]["route"], [NORTH])


func test_armies_attacking_together_count_each_other() -> void:
	var state: GameState = _state(4)
	AssignArmyCommand.new("NLD", [3, 4]).apply(state)
	SetFrontCommand.new("NLD", 2, "BEL").apply(state)
	for i: int in 3:
		SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	for id: int in [1, 2, 3, 4]:
		state.set_route(id, PackedInt32Array([WEST, SOUTH]))
	while not state.attacking(1):
		state.tick()
	Fronts.run(state)
	for id: int in [1, 2, 3, 4]:
		assert_eq(state.units[id]["route"], [SOUTH])


func test_a_plan_from_a_stretch_holds_what_it_takes_beside_it_or_not() -> void:
	for stretch: int in [WEST, NORTH]:
		var state: GameState = _state(3)
		_give_north(state, [])
		assert_true(SetFrontCommand.new("NLD", 1, "BEL", [stretch]).apply(state))
		assert_true(_plan(state, [SOUTH]))
		assert_true(_start(state))
		assert_eq(_taken(_run(state, 12)), [SOUTH])
		assert_eq(state.armies[1]["stretch"], [stretch, SOUTH])
		assert_true(state.units.values().any(func(u: Dictionary) -> bool: return u["province"] == SOUTH))


## Two divisions of an army with a running plan fight four fresh ones in South; one of another army fights along.
func test_an_army_that_breaks_off_says_so_also_when_others_fight_on() -> void:
	for others: int in [0, 1]:
		var state: GameState = _state(2)
		for i: int in 4:
			state.add_unit("BEL", SOUTH)
		for i: int in others:
			state.add_unit("NLD", WEST)
		for id: int in state.units:
			if state.units[id]["owner"] == "NLD":
				state.set_route(id, PackedInt32Array([WEST, SOUTH]))
				state.units[id]["progress_km"] = state.border_km(WEST, SOUTH)
		_plan(state, [SOUTH])
		state.tick()
		assert_true(state.attacking(1))
		var seen: Array[Dictionary] = []
		state.events.connect(func(list: Array[Dictionary]) -> void: seen.append_array(list))
		_start(state)
		assert_eq(seen.filter(func(e: Dictionary) -> bool: return e["type"] == "attack_broken_off"), [{"type": "attack_broken_off", "army": 1, "province": SOUTH, "without_guns": false}] as Array[Dictionary])
		assert_false(state.attacking(1))
		assert_eq(state.battle_at(SOUTH), others > 0)


func test_an_army_goes_for_one_border_from_two_distances_together() -> void:
	var state: GameState = _state(6)
	_give_north(state, [1, 2, 3])
	state.add_unit("BEL", EAST)
	state.set_owner(SOUTH, "NLD")
	state.set_controller(SOUTH, "NLD")
	for id: int in [4, 5, 6]:
		state.units[id]["province"] = SOUTH
	state._provinces.get_province(NORTH)["borders"][1] = 0.2
	state._provinces.get_province(SOUTH)["borders"][1] = 0.9
	state.units[7]["strength"] = 100.0
	for i: int in 3:
		state.add_unit("BEL", EAST)
	_plan(state, [EAST])
	_start(state)
	var there: Dictionary = {}
	for i: int in 24 * 5:
		state.tick()
		for id: int in range(1, 7):
			if state.attacking(id) and not there.has(id):
				there[id] = state.hour
	assert_eq(there.size(), 6)
	assert_lte(there.values().max() - there.values().min(), Ai.EVERY_HOURS, "%s" % there)


## Two armies of three with a plan on South, which three Belgian divisions hold: only together are the odds good.
func _two_armies() -> GameState:
	var state: GameState = _state(6)
	_give_north(state, [])
	AssignArmyCommand.new("NLD", [4, 5, 6]).apply(state)
	SetFrontCommand.new("NLD", 2, "BEL").apply(state)
	for id: int in state.units:
		state.units[id]["route"] = []
	for i: int in 3:
		state.add_unit("BEL", SOUTH)
	for army: int in [1, 2]:
		assert_true(SetPlanCommand.new("NLD", army, [SOUTH]).apply(state))
	return state


func test_an_army_that_is_cut_off_says_it_cannot_reach_its_target() -> void:
	var state: GameState = _state(2)
	state.set_owner(ISLAND, "NLD")
	state.set_controller(ISLAND, "NLD")
	for id: int in [1, 2]:
		state.units[id]["province"] = ISLAND
		state.units[id]["route"] = []
	_plan(state, [SOUTH])
	_start(state)
	assert_false(state.armies[1]["attacking"])
	state.armies[1]["attacking"] = true
	assert_eq(_halts(_run(state, 1)), [["unreachable", SOUTH]], "South has no defenders, but there is no way to it")


func test_an_army_fighting_its_way_out_does_not_say_it_cannot_reach_its_target() -> void:
	var state: GameState = _state(3)
	for ends: Array in [[EAST, SOUTH], [SOUTH, EAST]]:  # East is a dead end behind North
		var record: Dictionary = state._provinces.get_province(ends[0])
		record["borders"].remove_at(record["neighbours"].find(ends[1]))
		record["neighbours"].erase(ends[1])
	state.set_owner(EAST, "NLD")
	state.set_controller(EAST, "NLD")
	SpawnUnitCommand.new("BEL", NORTH).apply(state)
	for id: int in [1, 2, 3]:
		state.units[id]["province"] = EAST
		state.set_route(id, PackedInt32Array([EAST, NORTH]))
	while not state.attacking(1):
		state.tick()
	for i: int in 6:
		SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH])
	_start(state)
	assert_true(state.armies[1]["attacking"], "North opens the way when it falls")
	state.tick()
	assert_true(state.battle_at(NORTH), "the plan leaves the battle alone")


func test_a_waiting_plan_knows_which_divisions_it_waits_for() -> void:
	assert_eq(_good_odds_with_a_third(10.0).armies[1]["waits"], [3], "nearly there")
	assert_eq(_good_odds_with_a_third(50.0).armies[1]["waits"], [], "it attacks without the third")
	var state: GameState = _state(4)
	_give_north(state, [2, 3, 4])
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH])
	_start(state)
	var coming: Array = _sent_to(state, WEST)
	assert_false(coming.is_empty())
	assert_eq(state.armies[1]["waits"], coming.slice(0, 1), "one more makes the odds good")
	var copy := GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(copy.armies[1]["waits"], state.armies[1]["waits"])
	assert_eq(copy.to_json(), state.to_json())
	_run(state, 4)
	assert_false(_sent_to(state, SOUTH).is_empty())
	assert_eq(state.armies[1]["waits"], [], "it attacks")


func test_a_plan_too_weak_for_now_waits_for_those_on_the_march() -> void:
	var state: GameState = _state(2)
	_give_north(state, [2])
	state.set_route(2, PackedInt32Array([NORTH, WEST]))
	for i: int in 6:
		SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH])
	_start(state)
	assert_true(state.armies[1]["attacking"])
	assert_eq(state.armies[1]["waits"], [2])


func test_two_armies_take_what_neither_can_alone() -> void:
	var state: GameState = _two_armies()
	var alone: String = Odds.of_plan(state, 1)[SOUTH]["odds"]
	assert_ne(alone, "good")
	_start(state)
	assert_true(state.armies[1]["attacking"], "it waits for the other army to start")
	assert_eq(_sent_to(state, SOUTH), [])
	assert_eq(Odds.of_plan(state, 2)[SOUTH]["odds"], "good", "with the first army, before it starts")
	assert_eq(Odds.of_plan(state, 1)[SOUTH]["odds"], alone, "without one that doesn't attack")
	assert_true(RunPlanCommand.new("NLD", 2, true).apply(state))
	assert_eq(Odds.of_plan(state, 1)[SOUTH]["odds"], "good")
	assert_eq(_taken(_run(state, 12)), [SOUTH])


func test_an_army_does_not_wait_for_another_that_never_starts() -> void:
	var state: GameState = _two_armies()
	_start(state)
	assert_eq(_halts(_run(state, 1)), [["too_weak", SOUTH]])


func test_an_army_waits_for_the_divisions_another_calls_in() -> void:
	var state: GameState = _two_armies()
	for id: int in [4, 5, 6]:
		state.units[id]["province"] = NORTH
	state.armies[1]["attacking"] = true
	assert_true(RunPlanCommand.new("NLD", 2, true).apply(state))
	assert_eq(_sent_to(state, WEST), [4, 5], "enough for strong odds")
	assert_true(state.armies[1]["attacking"])
	assert_eq(_taken(_run(state, 14)), [SOUTH])


func test_an_army_does_not_count_on_divisions_that_cannot_come() -> void:
	var state: GameState = _two_armies()
	state.set_owner(ISLAND, "NLD")
	state.set_controller(ISLAND, "NLD")
	for id: int in [4, 5, 6]:
		state.units[id]["province"] = ISLAND
	state.armies[1]["attacking"] = true
	state.armies[2]["attacking"] = true
	for army: int in [1, 2]:
		assert_eq(Odds.of_plan(state, army)[SOUTH]["attackers"].keys(), [1, 2, 3], "nor do the odds on the map")
		assert_ne(Odds.of_plan(state, army)[SOUTH]["odds"], "good")
	assert_eq(_halts(_run(state, 1)), [["too_weak", SOUTH], ["unreachable", SOUTH]])


func test_the_odds_on_the_map_count_a_division_on_the_march() -> void:
	var state: GameState = _two_armies()
	state.units[3]["province"] = NORTH
	state.set_route(3, PackedInt32Array([NORTH, WEST]))
	assert_eq(Odds.of_plan(state, 1)[SOUTH]["attackers"].keys(), [1, 2, 3])


func test_an_army_helps_only_with_its_own_first_target() -> void:
	var state: GameState = _two_armies()
	assert_true(SetPlanCommand.new("NLD", 2, [EAST, SOUTH]).apply(state))
	for i: int in 5:
		state.add_unit("BEL", EAST)
	state.armies[1]["attacking"] = true
	state.armies[2]["attacking"] = true
	assert_ne(Odds.of_plan(state, 1)[SOUTH]["odds"], "good")
	_run(state, 1)
	assert_eq(_sent_to(state, SOUTH), [])
