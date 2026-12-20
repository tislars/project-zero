extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2


## The fixture is all Dutch; West is a factory, North is not.
func _state() -> GameState:
	var provinces := ProvinceIndex.load_from(FIXTURE)
	for id: int in provinces.ids():
		provinces.get_province(id)["factory"] = id == WEST
	var state := GameState.create(provinces, ["NLD", "BEL"] as Array[String])
	state.stockpiles["NLD"] = {"manpower": 70.0, "steel": 36.0, "oil": 10.0}
	return state


func test_building_pays_up_front_and_queues() -> void:
	var state: GameState = _state()
	watch_signals(state)
	assert_true(BuildUnitCommand.new("NLD", WEST, "infantry").apply(state))
	assert_eq(state.stockpile("NLD"), {"manpower": 40.0, "steel": 21.0, "oil": 10.0})
	assert_eq(state.queue(WEST), [{"owner": "NLD", "type": "infantry", "hours_left": 72}])
	assert_eq(get_signal_parameters(state, "events", 0), [[{"type": "build_queued", "province": WEST}]])
	assert_eq(get_signal_parameters(state, "events", 1), [[{"type": "resources_changed"}]])


func test_building_is_refused_without_a_factory_resources_or_control() -> void:
	var state: GameState = _state()
	assert_false(BuildUnitCommand.new("NLD", NORTH, "infantry").apply(state), "no factory")
	assert_false(BuildUnitCommand.new("NLD", WEST, "cavalry").apply(state), "unknown type")
	assert_false(BuildUnitCommand.new("NLD", WEST, "armour").apply(state), "short of steel")
	assert_false(BuildUnitCommand.new("BEL", WEST, "infantry").apply(state), "not BEL's factory")
	state.set_controller(WEST, "BEL")
	assert_false(BuildUnitCommand.new("NLD", WEST, "infantry").apply(state), "occupied")
	assert_eq(state.stockpile("NLD")["manpower"], 70.0, "nothing paid")
	assert_true(state.queue(WEST).is_empty())


func test_the_queue_builds_one_unit_after_another() -> void:
	var state: GameState = _state()
	BuildUnitCommand.new("NLD", WEST, "infantry").apply(state)
	BuildUnitCommand.new("NLD", WEST, "infantry").apply(state)
	var seen: Array[Dictionary] = []
	for i: int in 71:
		seen.append_array(state.tick())
	assert_true(state.units.is_empty())
	seen.append_array(state.tick())
	assert_eq(state.units.size(), 1)
	assert_eq(state.units[1]["province"], WEST)
	assert_eq(state.units[1]["owner"], "NLD")
	assert_true(seen.has({"type": "unit_built", "unit": 1, "province": WEST}))
	assert_eq(state.queue(WEST).size(), 1)
	for i: int in 72:
		state.tick()
	assert_eq(state.units.size(), 2)
	assert_true(state.queue(WEST).is_empty())


func test_a_factory_that_changes_hands_loses_its_queue() -> void:
	var state: GameState = _state()
	BuildUnitCommand.new("NLD", WEST, "infantry").apply(state)
	state.set_controller(WEST, "BEL")
	assert_true(state.queue(WEST).is_empty())
	for i: int in 80:
		state.tick()
	assert_true(state.units.is_empty())


func test_queues_survive_a_save() -> void:
	var state: GameState = _state()
	BuildUnitCommand.new("NLD", WEST, "infantry").apply(state)
	for i: int in 10:
		state.tick()
	var loaded: GameState = GameState.from_json(state.to_json(), state._provinces)
	assert_eq(loaded.queue(WEST), state.queue(WEST))
	for i: int in 70:
		state.tick()
		loaded.tick()
	assert_eq(loaded.to_json(), state.to_json())


func test_a_capitulation_clears_the_losers_queues() -> void:
	var state: GameState = _state()
	const EAST := 4
	state._provinces.get_province(EAST)["factory"] = true
	state.capitals["NLD"] = WEST
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	assert_true(BuildUnitCommand.new("NLD", EAST, "infantry").apply(state))
	for province: int in [WEST, NORTH, 3]:
		state.set_controller(province, "BEL")
	assert_true(state.is_defeated("NLD"))
	assert_eq(state.controller_of(EAST), "BEL", "East changed hands in the capitulation")
	assert_true(state.queue(EAST).is_empty())
	for i: int in 80:
		state.tick()
	assert_true(state.units.is_empty(), "nothing built for a defeated country")
