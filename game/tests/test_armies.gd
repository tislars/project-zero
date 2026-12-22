extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const SOUTH := 3


## Four Dutch divisions (1 to 4) and a Belgian one (5) in West.
func _state() -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	for i: int in 4:
		SpawnUnitCommand.new("NLD", WEST).apply(state)
	SpawnUnitCommand.new("BEL", WEST).apply(state)
	return state


func _assign(state: GameState, units: Array, army: int = AssignArmyCommand.NEW_ARMY) -> bool:
	return AssignArmyCommand.new("NLD", units, army).apply(state)


func test_divisions_form_a_named_army() -> void:
	var state: GameState = _state()
	watch_signals(state)
	assert_true(_assign(state, [2, 1]))
	assert_eq(state.armies[1], {"id": 1, "owner": "NLD", "name": "1st Army", "units": [1, 2], "front": "", "stretch": [], "detached": [], "plan": [], "drawn": [], "attacking": false, "waits": []})
	assert_eq(state.army_of(1), 1)
	assert_eq(state.army_of(3), 0)
	assert_signal_emitted_with_parameters(state, "events", [[{"type": "armies_changed"}]])


func test_a_division_is_in_one_army_at_most() -> void:
	var state: GameState = _state()
	_assign(state, [1, 2])
	assert_true(_assign(state, [2, 3]))
	assert_eq(state.armies[1]["units"], [1])
	assert_eq(state.armies[2]["units"], [2, 3])
	assert_true(_assign(state, [3, 4], 1), "joining an army")
	assert_eq(state.armies[1]["units"], [1, 3, 4])
	assert_eq(state.armies[2]["units"], [2])


func test_an_army_without_divisions_disappears_and_frees_its_number() -> void:
	var state: GameState = _state()
	_assign(state, [1])
	_assign(state, [2])
	assert_true(_assign(state, [1], AssignArmyCommand.NO_ARMY))
	assert_eq(state.armies.keys(), [2])
	_assign(state, [3])
	assert_eq(state.armies[3]["name"], "1st Army", "the lowest free number; the ID is new")


func test_all_divisions_of_an_army_can_form_a_new_one() -> void:
	var state: GameState = _state()
	_assign(state, [1, 2])
	assert_true(_assign(state, [1, 2]))
	assert_eq(state.armies.size(), 1)
	assert_eq(state.armies.values()[0]["units"], [1, 2])


func test_bad_orders_change_nothing() -> void:
	var state: GameState = _state()
	_assign(state, [1])
	var before: String = state.to_json()
	assert_false(_assign(state, []), "nobody")
	assert_false(_assign(state, [2, 5]), "a Belgian division")
	assert_false(_assign(state, [2, 99]), "an unknown division")
	assert_false(_assign(state, [2], 99), "an unknown army")
	assert_false(AssignArmyCommand.new("BEL", [5], 1).apply(state), "another country's army")
	assert_eq(state.to_json(), before)


func test_destroyed_divisions_leave_their_army() -> void:
	var state: GameState = _state()
	_assign(state, [1, 2])
	state._damage(1, 200.0)
	assert_eq(state.armies[1]["units"], [2])
	state._damage(2, 200.0)
	assert_true(state.armies.is_empty())


func test_a_capitulation_disbands_the_armies() -> void:
	var state: GameState = _state()
	_assign(state, [1, 2])
	state.capitals["NLD"] = WEST
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	for province: int in state.provinces_owned_by("NLD"):
		state.set_controller(province, "BEL")
	assert_true(state.is_defeated("NLD"))
	assert_true(state.armies.is_empty())


func test_armies_survive_a_save() -> void:
	var state: GameState = _state()
	_assign(state, [1])
	_assign(state, [2, 3])
	_assign(state, [1], AssignArmyCommand.NO_ARMY)
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.armies, state.armies)
	assert_eq(loaded.to_json(), state.to_json())
	_assign(loaded, [4])
	assert_eq(loaded.armies.keys(), [2, 3], "IDs are never reused")


func test_army_names() -> void:
	var names: Array = [1, 2, 3, 4, 11, 12, 13, 21, 22].map(GameState.army_name)
	assert_eq(names, ["1st Army", "2nd Army", "3rd Army", "4th Army", "11th Army", "12th Army", "13th Army", "21st Army", "22nd Army"])
