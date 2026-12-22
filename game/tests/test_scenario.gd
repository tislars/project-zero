extends GutTest

const TAGS: Array[String] = ["NLD", "BEL"]


func _state() -> GameState:
	return GameState.create(ProvinceIndex.load_from("res://tests/fixtures/route_graph.json"), TAGS)


func test_wars_are_symmetric() -> void:
	var state: GameState = _state()
	assert_false(state.at_war("NLD", "BEL"))
	watch_signals(state)
	assert_true(DeclareWarCommand.new("NLD", "BEL").apply(state))
	assert_true(state.at_war("NLD", "BEL"))
	assert_true(state.at_war("BEL", "NLD"))
	assert_signal_emitted_with_parameters(state, "events", [[{"type": "war_declared", "attacker": "NLD", "target": "BEL"}]])


func test_declaring_war_is_refused_twice_on_itself_or_on_unknown_countries() -> void:
	var state: GameState = _state()
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	assert_false(DeclareWarCommand.new("BEL", "NLD").apply(state), "already at war")
	assert_false(DeclareWarCommand.new("NLD", "NLD").apply(state), "itself")
	assert_false(DeclareWarCommand.new("NLD", "XXX").apply(state), "unknown")


func test_wars_survive_a_save() -> void:
	var state: GameState = _state()
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from("res://tests/fixtures/route_graph.json"))
	assert_true(loaded.at_war("BEL", "NLD"))
	assert_eq(loaded.to_json(), state.to_json())


func test_scenario_sets_wars_and_spawns_divisions_in_order() -> void:
	var state: GameState = _state()
	Scenario.apply({
		"wars": [["NLD", "BEL"]],
		"divisions": [{"owner": "NLD", "province": 1, "type": "infantry"}, {"owner": "BEL", "province": 4, "type": "infantry"}],
	}, state)
	assert_true(state.at_war("NLD", "BEL"))
	assert_eq(state.units[1]["owner"], "NLD")
	assert_eq(state.units[1]["province"], 1)
	assert_eq(state.units[2]["owner"], "BEL")
	assert_eq(state.units[2]["province"], 4)


func test_the_1939_scenario_loads_on_the_real_map() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Variant in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	assert_true(state.at_war("POL", "DEU"))
	assert_true(state.at_war("FRA", "DEU"))
	assert_false(state.at_war("NLD", "DEU"))
	assert_gt(state.units.size(), 40)
	for unit: Dictionary in state.units.values():
		assert_eq(state.owner_of(unit["province"]), unit["owner"], "starts on its own ground")
	var special: Dictionary = {}
	for unit: Dictionary in state.units.values():
		if unit["type"] != "infantry":
			var tag: String = unit["owner"]
			special[tag] = special.get(tag, []) + [unit["type"]]
			special[tag].sort()
	assert_eq(special, {
		"DEU": ["anti_tank", "armour", "armoured_car", "artillery", "motorised"], "FRA": ["anti_tank", "armour", "armoured_car", "artillery", "motorised"], "GBR": ["motorised"],
		"POL": ["anti_tank"], "BEL": ["anti_tank"], "NLD": ["anti_tank"],
	})
