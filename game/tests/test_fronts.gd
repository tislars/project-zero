extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4


## Dutch West, North and South; Belgian East borders North and South. At peace, with one Dutch army in West.
func _state(divisions: int) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	state.fog = false
	state.set_owner(EAST, "BEL")
	state.set_controller(EAST, "BEL")
	for i: int in divisions:
		SpawnUnitCommand.new("NLD", WEST).apply(state)
	AssignArmyCommand.new("NLD", range(1, divisions + 1)).apply(state)
	return state


func _front(state: GameState, enemy: String = "BEL") -> bool:
	return SetFrontCommand.new("NLD", 1, enemy).apply(state)


func _run(state: GameState, days: int) -> Array[Dictionary]:
	var seen: Array[Dictionary] = []
	for i: int in 24 * days:
		seen.append_array(state.tick())
	return seen


func _count(state: GameState, province: int) -> int:
	return state.units.values().filter(func(u: Dictionary) -> bool: return u["owner"] == "NLD" and u["province"] == province and u["route"].is_empty()).size()


func test_an_army_spreads_evenly_over_the_border_before_any_war() -> void:
	var state: GameState = _state(4)
	assert_true(_front(state))
	assert_false(state.units[1]["route"].is_empty(), "it sets off at once")
	_run(state, 5)
	assert_eq([_count(state, NORTH), _count(state, SOUTH)], [2, 2])
	assert_eq(state.controller_of(EAST), "BEL", "it only holds")


func test_enemy_strength_counts_before_any_war() -> void:
	var state: GameState = _state(4)
	for i: int in 3:
		SpawnUnitCommand.new("BEL", EAST).apply(state)
	var threats: Dictionary = Ai.threat(state, "NLD", ["BEL"], range(1, 5))
	assert_eq(threats[SOUTH], 4.0, "a border province next to three divisions")
	assert_eq(threats[WEST], 0.0, "not on the border")


func test_a_threatened_province_gets_more_divisions() -> void:
	var state: GameState = _state(4)
	var idle: Array[int] = [1, 2, 3, 4]
	Ai.spread(state, "NLD", idle, {NORTH: 1.0, SOUTH: 3.0, WEST: 0.0}, Ai.headings(state, "NLD"))
	var south: Array = idle.filter(func(id: int) -> bool: return state.units[id]["route"] == [SOUTH])
	assert_eq(south.size(), 3)


func test_taken_ground_gets_more_divisions_than_ones_own() -> void:
	var state: GameState = _state(6)
	state.set_owner(SOUTH, "BEL")
	_front(state)
	_run(state, 5)
	assert_eq([_count(state, NORTH), _count(state, SOUTH)], [2, 4])


func test_the_army_follows_a_moving_border() -> void:
	var state: GameState = _state(2)
	_front(state)
	_run(state, 5)
	state.set_controller(NORTH, "BEL")
	assert_eq(Fronts.border(state, "NLD", "BEL"), [WEST, SOUTH] as Array[int])
	for id: int in [1, 2]:
		state.units[id]["province"] = SOUTH
		state.units[id]["route"] = []
	_run(state, 5)
	assert_eq([_count(state, WEST), _count(state, SOUTH)], [1, 1])


func test_a_lost_division_leaves_a_gap_that_is_filled() -> void:
	var state: GameState = _state(3)
	_front(state)
	_run(state, 5)
	var alone: int = NORTH if _count(state, NORTH) == 1 else SOUTH
	for id: int in state.units.keys():
		if state.units[id]["province"] == alone:
			state._damage(id, 200.0)
	_run(state, 8)
	assert_eq([_count(state, NORTH), _count(state, SOUTH)], [1, 1])


func test_an_order_by_hand_leaves_the_front_until_it_is_given_again() -> void:
	var state: GameState = _state(2)
	_front(state)
	_run(state, 5)
	assert_true(MoveUnitCommand.new(1, WEST).apply(state))
	assert_eq(state.armies[1]["detached"], [1])
	_run(state, 5)
	assert_eq(state.units[1]["province"], WEST, "it stays where it was sent")
	_front(state)
	assert_eq(state.armies[1]["detached"], [])
	_run(state, 5)
	assert_eq(_count(state, WEST), 0)


func test_the_front_ends_when_the_border_is_gone() -> void:
	var state: GameState = _state(2)
	_front(state)
	state.set_controller(EAST, "NLD")
	var seen: Array[Dictionary] = _run(state, 1)
	assert_eq(state.armies[1]["front"], "")
	assert_has(seen, {"type": "front_ended", "army": 1, "enemy": "BEL"})


func test_the_player_can_end_a_front() -> void:
	var state: GameState = _state(2)
	_front(state)
	assert_true(_front(state, ""))
	assert_eq(state.armies[1]["front"], "")


func test_bad_fronts_are_refused() -> void:
	var state: GameState = _state(1)
	assert_false(_front(state, "NLD"), "itself")
	assert_false(_front(state, "XXX"), "unknown")
	assert_false(SetFrontCommand.new("NLD", 9, "BEL").apply(state), "no such army")
	assert_false(SetFrontCommand.new("BEL", 1, "NLD").apply(state), "not its army")
	state.set_controller(EAST, "NLD")
	assert_false(_front(state), "no border")
	assert_eq(state.armies[1]["front"], "")


func test_fronts_survive_a_save() -> void:
	var state: GameState = _state(4)
	_front(state)
	MoveUnitCommand.new(4, WEST).apply(state)
	_run(state, 1)
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.armies, state.armies)
	_run(state, 4)
	_run(loaded, 4)
	assert_eq(loaded.to_json(), state.to_json())


func test_an_army_goes_around_enemy_ground() -> void:
	# From West to East the way through Belgian South is shorter than the one through Dutch North.
	var state: GameState = _state(2)
	state.set_owner(EAST, "NLD")
	state.set_controller(EAST, "NLD")
	state.set_owner(SOUTH, "BEL")
	state.set_controller(SOUTH, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	_front(state)
	assert_eq(state.units[1]["route"], [NORTH, EAST])


## The Dutch army 1 holds this part of the border with Belgium.
func _stretch(state: GameState, provinces: Array, army: int = 1) -> bool:
	return SetFrontCommand.new("NLD", army, "BEL", provinces).apply(state)


func _covered(state: GameState, army: int = 1) -> Array[int]:
	return Fronts.covered(state, state.armies[army])


## A second Dutch army of this many divisions, in West.
func _second_army(state: GameState, divisions: int) -> void:
	var ids: Array = range(divisions).map(func(_i: int) -> int: return state.add_unit("NLD", WEST))
	AssignArmyCommand.new("NLD", ids).apply(state)


func test_an_army_spreads_only_over_its_stretch() -> void:
	var state: GameState = _state(4)
	assert_true(_stretch(state, [SOUTH]))
	_run(state, 5)
	assert_eq([_count(state, NORTH), _count(state, SOUTH)], [0, 4])
	assert_true(_front(state), "the whole border again")
	_run(state, 8)
	assert_eq([_count(state, NORTH), _count(state, SOUTH)], [2, 2])


func test_two_armies_each_hold_their_own_stretch() -> void:
	var state: GameState = _state(3)
	_second_army(state, 1)
	_stretch(state, [NORTH])
	_stretch(state, [SOUTH], 2)
	_run(state, 8)
	assert_eq([_count(state, NORTH), _count(state, SOUTH)], [3, 1])


func test_an_army_on_the_whole_border_fills_in_beside_a_stretch() -> void:
	var state: GameState = _state(2)
	_second_army(state, 2)
	_stretch(state, [NORTH])
	assert_true(SetFrontCommand.new("NLD", 2, "BEL").apply(state))
	_run(state, 8)
	assert_eq([_count(state, NORTH), _count(state, SOUTH)], [2, 2])


func test_a_changed_stretch_turns_marching_divisions_to_it_at_once() -> void:
	var state: GameState = _state(4)
	_stretch(state, [NORTH])
	assert_eq(state.units[1]["route"], [NORTH])
	_stretch(state, [NORTH, SOUTH])
	var south: Array = state.units.values().filter(func(u: Dictionary) -> bool: return u["route"] == [SOUTH])
	assert_eq(south.size(), 2)


func test_bad_stretches_are_refused() -> void:
	var state: GameState = _state(1)
	_stretch(state, [NORTH])
	for bad: Array in [[WEST], [EAST], [NORTH, 99]]:
		assert_false(_stretch(state, bad), str(bad))
	assert_false(SetFrontCommand.new("NLD", 1, "", [NORTH]).apply(state), "without an enemy")
	assert_eq(state.armies[1]["stretch"], [NORTH])


## Only West is Dutch, and the army holds it.
func _west_only(divisions: int) -> GameState:
	var state: GameState = _state(divisions)
	for province: int in [NORTH, SOUTH]:
		state.set_owner(province, "BEL")
		state.set_controller(province, "BEL")
	assert_true(_stretch(state, [WEST]))
	return state


func test_a_stretch_moves_along_with_the_border_and_back() -> void:
	var state: GameState = _west_only(2)
	state.set_controller(NORTH, "NLD")
	assert_eq(_covered(state), [WEST, NORTH] as Array[int])
	state.set_controller(SOUTH, "NLD")
	assert_eq(_covered(state), [NORTH, SOUTH] as Array[int], "West is behind the line now")
	state.set_controller(NORTH, "BEL")
	state.set_controller(SOUTH, "BEL")
	assert_eq(_covered(state), [WEST] as Array[int])


func test_a_stretch_falls_back_when_it_loses_ground() -> void:
	var state: GameState = _state(1)
	_stretch(state, [NORTH])
	state.set_controller(NORTH, "BEL")
	assert_eq(_covered(state), [WEST] as Array[int], "the province behind it, not South, which was on the border already")


func test_taken_ground_joins_one_stretch() -> void:
	for taker: int in [0, 1, 2]:
		var state: GameState = _state(1)
		_second_army(state, 1)
		_stretch(state, [NORTH])
		_stretch(state, [SOUTH], 2)
		if taker != 0:
			state.units[taker]["province"] = EAST
		state.set_controller(EAST, "NLD")
		var joined: Array = [1, 2].filter(func(a: int) -> bool: return state.armies[a]["stretch"].has(EAST))
		assert_eq(joined, [maxi(taker, 1)], "the army that took it, else the first")


func test_ground_does_not_join_the_stretch_of_an_army_that_only_scouts_there() -> void:
	var state: GameState = _state(1)
	_second_army(state, 1)
	_stretch(state, [NORTH])
	_stretch(state, [SOUTH], 2)
	state.units[1]["type"] = "armoured_car"
	for unit: int in [1, 2]:
		state.units[unit]["province"] = EAST
	state.set_controller(EAST, "NLD")
	assert_false(state.armies[1]["stretch"].has(EAST))
	assert_true(state.armies[2]["stretch"].has(EAST))


func test_ground_an_army_takes_away_from_its_stretch_joins_it_too() -> void:
	var state: GameState = _state(1)
	state.set_owner(NORTH, "BEL")
	state.set_controller(NORTH, "BEL")
	_stretch(state, [SOUTH])
	state.units[1]["province"] = NORTH
	state.set_controller(NORTH, "NLD")
	assert_eq(_covered(state), [NORTH, SOUTH] as Array[int])


func test_an_army_whose_stretch_is_gone_covers_the_whole_border() -> void:
	var state: GameState = _state(2)
	state.set_controller(SOUTH, "BEL")
	_stretch(state, [NORTH])
	state.set_controller(NORTH, "BEL")  # West behind it is on the border already
	var seen: Array[Dictionary] = _run(state, 1)
	assert_has(seen, {"type": "stretch_ended", "army": 1, "enemy": "BEL"})
	assert_eq(state.armies[1]["stretch"], [])
	assert_eq(state.armies[1]["front"], "BEL")
	assert_eq(_covered(state), [WEST] as Array[int])


func test_a_front_that_ends_forgets_its_stretch() -> void:
	var state: GameState = _state(1)
	_stretch(state, [NORTH])
	_front(state, "")
	assert_eq(state.armies[1]["stretch"], [])
	_stretch(state, [NORTH])
	state.set_controller(EAST, "NLD")
	_run(state, 1)
	assert_eq(state.armies[1]["front"], "")
	assert_eq(state.armies[1]["stretch"], [])


func test_a_stretch_survives_a_save() -> void:
	var state: GameState = _state(4)
	_stretch(state, [NORTH])
	_run(state, 1)
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.armies, state.armies)
	_run(state, 4)
	_run(loaded, 4)
	assert_eq(loaded.to_json(), state.to_json())


func test_divisions_on_their_way_to_hold_a_province_stop_when_the_enemy_takes_it() -> void:
	var state: GameState = _state(4)
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	_front(state)
	for i: int in 10:
		state.tick()
	var there: Array = [1, 2, 3, 4].filter(func(id: int) -> bool: return state.units[id]["route"] == [SOUTH])
	assert_eq(there.size(), 2)
	_enemies_take_south(state, 3)
	for id: int in there:
		assert_eq(state.units[id]["route"], [])
		assert_lt(state.units[id]["progress_km"], 0.0, "it walks back")
	_run(state, 10)
	assert_eq(state.controller_of(SOUTH), "BEL", "no attack without an order")
	assert_eq(state.units.size(), 7)


func _enemies_take_south(state: GameState, count: int) -> void:
	for i: int in count:
		state.add_unit("BEL", SOUTH)
	state.set_controller(SOUTH, "BEL")


func test_divisions_on_their_way_take_a_province_back_when_they_are_enough_together() -> void:
	for enemies: int in [0, 1]:
		var state: GameState = _state(6)
		DeclareWarCommand.new("BEL", "NLD").apply(state)
		_front(state)
		_enemies_take_south(state, enemies)
		assert_eq(state.units.values().filter(func(u: Dictionary) -> bool: return u["route"] == [SOUTH]).size(), 3)
		_run(state, 5)
		assert_eq(state.controller_of(SOUTH), "NLD", "%d enemies" % enemies)


func test_a_march_to_take_a_province_back_is_weighed_again_at_the_next_front_run() -> void:
	var state: GameState = _state(6)
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	_front(state)
	_enemies_take_south(state, 1)
	MoveUnitCommand.new(1, SOUTH).apply(state)
	for i: int in 5:
		state.add_unit("BEL", SOUTH)
	state = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	for i: int in Ai.EVERY_HOURS - 1:
		state.tick()
	var heading: Callable = func() -> int: return state.units.values().filter(func(u: Dictionary) -> bool: return u["route"] == [SOUTH]).size()
	assert_gt(heading.call(), 1, "not every hour")
	state.tick()
	assert_eq(heading.call(), 1, "only the one ordered by hand")


func test_a_march_is_still_weighed_after_a_province_further_on_falls_too() -> void:
	# Belgium holds North, the divisions march over South to East.
	var state: GameState = _state(3)
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	state.set_controller(EAST, "NLD")
	state.set_controller(NORTH, "BEL")
	_front(state)
	for id: int in [1, 2, 3]:
		state.set_route(id, PackedInt32Array([WEST, SOUTH, EAST]))
	_enemies_take_south(state, 1)
	assert_eq(state.units[1]["route"], [SOUTH, EAST])
	for i: int in 6:
		state.add_unit("BEL", EAST)
	state.set_controller(EAST, "BEL")
	assert_eq(state.units[1]["route"], [SOUTH])
	for i: int in 6:
		state.add_unit("BEL", SOUTH)
	state._review_marches()
	assert_eq(state.units[1]["route"], [])


func test_a_division_leaving_an_attacked_province_stops_too() -> void:
	var state: GameState = _state(1)
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	_front(state)
	state.units[1]["province"] = NORTH
	state.units[1]["progress_km"] = 0.0
	state.set_route(1, PackedInt32Array([NORTH, WEST, SOUTH]))
	state.units[1]["progress_km"] = 1.0
	var enemy: int = state.add_unit("BEL", EAST)
	state.set_route(enemy, PackedInt32Array([EAST, NORTH]))
	state.units[enemy]["progress_km"] = state.border_km(EAST, NORTH)
	state._update_battles()
	assert_eq(state.battle_of(1), NORTH)
	_enemies_take_south(state, 5)
	assert_eq(state.units[1]["route"], [WEST])


func test_orders_by_hand_go_on_when_the_enemy_takes_the_province() -> void:
	for with_front: bool in [true, false]:
		var state: GameState = _state(2)
		DeclareWarCommand.new("BEL", "NLD").apply(state)
		if with_front:
			_front(state)
		MoveUnitCommand.new(1, SOUTH).apply(state)
		state.set_controller(SOUTH, "BEL")
		assert_eq(state.units[1]["route"], [SOUTH])


func test_an_attack_by_a_plan_goes_on_when_the_target_changes_hands() -> void:
	var state: GameState = _state(4)
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	_front(state)
	state.set_controller(SOUTH, "BEL")
	state.set_route(1, PackedInt32Array([WEST, SOUTH]), true)
	state.set_controller(SOUTH, "NLD")
	state.set_controller(SOUTH, "BEL")
	assert_eq(state.units[1]["route"], [SOUTH])
