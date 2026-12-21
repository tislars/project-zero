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


func test_targets_are_taken_in_order() -> void:
	var state: GameState = _state(3)
	assert_true(_plan(state, [SOUTH, EAST, NORTH]))
	assert_true(_start(state))
	var seen: Array[Dictionary] = _run(state, 25)
	assert_eq(_taken(seen), [SOUTH, EAST, NORTH])
	assert_eq(state.armies[1]["plan"], [])
	assert_false(state.armies[1]["attacking"])


func test_a_plan_only_runs_when_started() -> void:
	var state: GameState = _state(3)
	_plan(state, [SOUTH])
	assert_eq(_taken(_run(state, 5)), [])


func test_only_the_divisions_needed_attack_and_the_rest_hold() -> void:
	var state: GameState = _state(5)
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	_plan(state, [SOUTH])
	_start(state)
	var attacking: Array = range(1, 6).filter(func(id: int) -> bool: return state.units[id]["route"] == [SOUTH])
	assert_eq(attacking.size(), 2, "two infantry beat one dug-in infantry at 1.5 to 1")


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
	state.armies[1]["plan"] = [EAST]  # as if South was taken and lost again
	for id: int in [1, 2]:
		state.units[id]["route"] = []
	assert_eq(_halts(_run(state, 1)), [["unreachable", EAST]])
	assert_false(state.armies[1]["attacking"])
	assert_eq(state.armies[1]["plan"], [EAST])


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
