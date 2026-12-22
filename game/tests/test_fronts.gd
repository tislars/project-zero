extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4


## Dutch West, North and South; Belgian East borders North and South. At peace, with one Dutch army in West.
func _state(divisions: int) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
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
	var threats: Dictionary = Ai.threat(state, "NLD", ["BEL"])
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
