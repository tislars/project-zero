extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"


func _state() -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	return state


func test_unit_types_come_from_the_data_file() -> void:
	var state: GameState = _state()
	assert_eq(state.unit_types["infantry"]["speed_km_day"], 40.0)
	assert_eq(state.unit_types["armour"]["speed_km_day"], 60.0)
	assert_eq([state.unit_types["infantry"]["target"], state.unit_types["infantry"]["attack"]], ["soft", {"soft": 4.0, "armoured": 3.0}])
	assert_eq([state.unit_types["armour"]["target"], state.unit_types["armour"]["attack"]], ["armoured", {"soft": 8.0, "armoured": 6.0}])


func test_motorised_infantry_is_infantry_that_is_faster_on_the_road() -> void:
	var types: Dictionary = _state().unit_types
	for stat: String in ["target", "attack", "defence"]:
		assert_eq(types["motorised"][stat], types["infantry"][stat], stat)
	assert_eq(types["motorised"]["speed_km_day"], types["armour"]["speed_km_day"])
	for terrain: String in ["forest", "hills", "mountains"]:
		assert_eq(types["motorised"]["terrain"][terrain]["attack"], types["infantry"]["terrain"][terrain]["attack"], terrain)
		assert_eq(types["motorised"]["terrain"][terrain]["speed"], types["armour"]["terrain"][terrain]["speed"], terrain)


func test_anti_tank_guns_keep_forty_percent_of_their_attack_on_every_terrain() -> void:
	var types: Dictionary = _state().unit_types
	assert_eq([types["anti_tank"]["target"], types["anti_tank"]["attack"]], ["soft", {"soft": 2.0, "armoured": 10.0}])
	for terrain: String in ["plains", "forest", "hills", "mountains", "city"]:
		var infantry: float = types["infantry"]["terrain"].get(terrain, {}).get("attack", 1.0)
		assert_almost_eq(types["anti_tank"]["terrain"][terrain]["attack"], 0.4 * infantry, 0.0001, terrain)


func test_a_new_unit_has_its_type_and_full_strength() -> void:
	var state: GameState = _state()
	assert_true(SpawnUnitCommand.new("NLD", 1, "armour").apply(state))
	assert_eq(state.units[1]["type"], "armour")
	assert_eq(state.units[1]["strength"], 100.0)


func test_an_unknown_type_is_refused() -> void:
	var state: GameState = _state()
	assert_false(SpawnUnitCommand.new("NLD", 1, "cavalry").apply(state))
	assert_true(state.units.is_empty())


func test_armour_marches_faster_than_infantry() -> void:
	var state: GameState = _state()
	SpawnUnitCommand.new("NLD", 1, "infantry").apply(state)
	SpawnUnitCommand.new("NLD", 1, "armour").apply(state)
	MoveUnitCommand.new(1, 4).apply(state)
	MoveUnitCommand.new(2, 4).apply(state)
	assert_eq(state.eta_hours(2), ceili(Vector2(100, -10).length() * 2.0 / (60.0 / 24.0)))
	assert_lt(state.eta_hours(2), state.eta_hours(1))
	for i: int in state.eta_hours(2):
		state.tick()
	assert_eq(state.units[2]["province"], 4)
	assert_ne(state.units[1]["province"], 4)


func test_armour_reaches_paris_before_infantry_on_the_real_map() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var state := _at_war_through_belgium(provinces)
	var amsterdam: int = 0
	var paris: int = 0
	for id: int in provinces.ids():
		var city: Variant = provinces.get_province(id)["city"]
		if city is Dictionary and city["name"] == "Amsterdam":
			amsterdam = id
		if city is Dictionary and city["name"] == "Paris":
			paris = id
	SpawnUnitCommand.new("NLD", amsterdam, "infantry").apply(state)
	SpawnUnitCommand.new("NLD", amsterdam, "armour").apply(state)
	MoveUnitCommand.new(1, paris).apply(state)
	MoveUnitCommand.new(2, paris).apply(state)
	assert_between(state.eta_hours(2) / 24.0, 7.0, 9.0, "two thirds of infantry's 11–13 days")
	assert_lt(state.eta_hours(2), state.eta_hours(1))


func test_a_weakened_unit_recovers_slowly_on_its_own_ground() -> void:
	var state: GameState = _state()
	SpawnUnitCommand.new("NLD", 1).apply(state)
	state.units[1]["strength"] = 50.0
	for i: int in 12:
		state.tick()
	assert_almost_eq(state.units[1]["strength"], 52.0, 0.0001, "1 per 6 hours")
	state.units[1]["strength"] = 99.9
	for i: int in 6:
		state.tick()
	assert_eq(state.units[1]["strength"], 100.0, "never above full")


func test_no_recovery_on_ground_its_country_does_not_control() -> void:
	var state: GameState = _state()
	SpawnUnitCommand.new("NLD", 1).apply(state)
	state.set_controller(1, "BEL")
	state.units[1]["strength"] = 50.0
	for i: int in 12:
		state.tick()
	assert_eq(state.units[1]["strength"], 50.0)


func test_type_and_strength_survive_a_save() -> void:
	var state: GameState = _state()
	SpawnUnitCommand.new("NLD", 1, "armour").apply(state)
	state.units[1]["strength"] = 37.5
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.units[1]["type"], "armour")
	assert_eq(loaded.units[1]["strength"], 37.5)
	assert_eq(loaded.to_json(), state.to_json())


## Amsterdam to Paris runs through Belgium, so the Dutch need to be at war with Belgium and France.
func _at_war_through_belgium(provinces: ProvinceIndex) -> GameState:
	var state := GameState.create(provinces, ["NLD", "BEL", "FRA"] as Array[String])
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	DeclareWarCommand.new("NLD", "FRA").apply(state)
	return state
