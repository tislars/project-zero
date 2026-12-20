extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4


func _state() -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	SpawnUnitCommand.new("NLD", WEST).apply(state)
	return state


func test_a_unit_may_enter_its_own_and_enemy_ground_only() -> void:
	var state: GameState = _state()
	state.set_controller(SOUTH, "BEL")
	assert_true(state.can_enter("NLD", NORTH))
	assert_false(state.can_enter("NLD", SOUTH), "neutral")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	assert_true(state.can_enter("NLD", SOUTH), "at war")


func test_routes_go_around_neutral_ground() -> void:
	var state: GameState = _state()
	state.set_controller(SOUTH, "BEL")
	assert_true(MoveUnitCommand.new(1, EAST).apply(state))
	assert_eq(state.units[1]["route"], [NORTH, EAST])


func test_no_order_when_only_neutral_ground_leads_there() -> void:
	var state: GameState = _state()
	state.set_controller(SOUTH, "BEL")
	state.set_controller(NORTH, "BEL")
	assert_false(MoveUnitCommand.new(1, EAST).apply(state))
	assert_false(MoveUnitCommand.new(1, SOUTH).apply(state), "nor into the neutral province itself")
	assert_eq(state.units[1]["route"], [])


func test_at_war_the_shortest_route_is_open_again() -> void:
	var state: GameState = _state()
	state.set_controller(SOUTH, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	MoveUnitCommand.new(1, EAST).apply(state)
	assert_eq(state.units[1]["route"], [SOUTH, EAST])


func test_closed_ground_does_not_leak_into_the_next_route() -> void:
	var state: GameState = _state()
	state.set_controller(SOUTH, "BEL")
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	MoveUnitCommand.new(1, EAST).apply(state)
	assert_true(MoveUnitCommand.new(2, SOUTH).apply(state), "South is open again for BEL")
	assert_eq(state.units[2]["route"], [SOUTH])


func test_germany_goes_around_the_low_countries_to_paris() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Variant in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags)
	DeclareWarCommand.new("DEU", "FRA").apply(state)
	var from: int = 0
	var paris: int = 0
	for id: int in provinces.ids():
		if provinces.get_province(id)["name"] == "Düsseldorf":
			from = id
		if provinces.get_province(id)["name"] == "Paris":
			paris = id
	SpawnUnitCommand.new("DEU", from).apply(state)
	assert_true(MoveUnitCommand.new(1, paris).apply(state))
	for province: int in state.units[1]["route"]:
		assert_true(state.owner_of(province) in ["DEU", "FRA"], "%s is neutral" % provinces.get_province(province)["name"])
