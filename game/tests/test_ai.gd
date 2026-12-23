extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4


## Dutch West (the capital), North and South; Belgian East borders North and South.
func _state(dutch: int = 3) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	state.fog = false
	state.capitals["NLD"] = WEST
	state.set_owner(EAST, "BEL")
	state.set_controller(EAST, "BEL")
	state.ai_enabled = true
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	for i: int in dutch:
		SpawnUnitCommand.new("NLD", WEST).apply(state)
	return state


func _destinations(state: GameState, country: String) -> Array:
	var result: Array = []
	for id: int in state.units:
		if state.units[id]["owner"] == country:
			result.append(state.units[id]["route"].back() if not state.units[id]["route"].is_empty() else state.units[id]["province"])
	result.sort()
	return result


func test_idle_divisions_go_to_the_front_and_the_capital_stays_held() -> void:
	var state: GameState = _state()
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 6:
		state.tick()
	assert_eq(_destinations(state, "NLD"), [WEST, NORTH, SOUTH])


func test_more_enemies_draw_more_defenders() -> void:
	var state: GameState = _state(4)
	state.set_controller(SOUTH, "BEL")
	state.set_owner(SOUTH, "BEL")
	for i: int in 3:
		SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 6:
		state.tick()
	var to_north: int = _destinations(state, "NLD").count(NORTH)
	assert_gte(to_north, 2, "North faces both Belgian provinces")
	assert_true(_destinations(state, "NLD").has(WEST))


func test_the_ai_leaves_the_player_and_peaceful_countries_alone() -> void:
	var state: GameState = _state()
	state.player = "NLD"
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 12:
		state.tick()
	assert_eq(_destinations(state, "NLD"), [WEST, WEST, WEST], "the player's own units")
	var calm := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD"] as Array[String])
	calm.ai_enabled = true
	SpawnUnitCommand.new("NLD", NORTH).apply(calm)
	for i: int in 12:
		calm.tick()
	assert_eq(calm.units[1]["route"], [], "no war, no moves")


func test_the_ai_is_off_until_enabled() -> void:
	var state: GameState = _state()
	state.ai_enabled = false
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 12:
		state.tick()
	assert_eq(_destinations(state, "NLD"), [WEST, WEST, WEST])


func test_divisions_under_attack_hold_their_ground() -> void:
	var state: GameState = _state(1)
	state.units[1]["province"] = SOUTH
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	MoveUnitCommand.new(2, SOUTH).apply(state)
	state.units[2]["progress_km"] = _leg(state, EAST, SOUTH) - 0.1
	state.tick()
	assert_true(state.battle_at(SOUTH))
	for i: int in 6:
		state.tick()
	assert_eq(state.units[1]["route"], [], "it stays to fight, though the capital is empty")


func test_the_ai_is_deterministic_and_survives_a_save() -> void:
	var a: GameState = _with_factory(_state(2))
	SpawnUnitCommand.new("BEL", EAST).apply(a)
	for i: int in 3:
		a.tick()
	var b: GameState = GameState.from_json(a.to_json(), a._provinces)
	b.capitals["NLD"] = WEST  # the fixture has no capital cities; on the real map they come from the map
	for i: int in 30:
		a.tick()
		b.tick()
	assert_false(a.queue(WEST).is_empty(), "production is part of what's compared")
	assert_eq(b.to_json(), a.to_json())


func _leg(state: GameState, from: int, to: int) -> float:
	return state.distance_km(from, to)


func test_a_country_without_a_front_stays_put() -> void:
	var state: GameState = _state(0)
	SpawnUnitCommand.new("NLD", NORTH).apply(state)
	SpawnUnitCommand.new("NLD", WEST).apply(state)
	state.set_owner(EAST, "NLD")
	state.set_controller(EAST, "NLD")
	for i: int in 12:
		state.tick()
	assert_eq(_destinations(state, "NLD"), [WEST, NORTH], "no enemy next door anywhere: nobody moves")


func test_divisions_never_march_through_enemy_ground() -> void:
	# The only way from West to the threatened East side runs through Belgian South.
	var state: GameState = _state(2)
	state.set_owner(EAST, "NLD")
	state.set_controller(EAST, "NLD")
	state.set_owner(SOUTH, "BEL")
	state.set_controller(SOUTH, "BEL")
	state.set_controller(NORTH, "BEL")
	state.set_owner(NORTH, "BEL")
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	for i: int in 6:
		state.tick()
	assert_eq(state.controller_of(SOUTH), "BEL")
	for id: int in [1, 2]:
		assert_eq(state.units[id]["route"], [], "no route to East through enemy ground")


func test_an_ai_run_on_the_1939_map_is_cheap() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	state.player = "DEU"
	var best := 1 << 30
	for i: int in 5:
		var copy: GameState = GameState.from_json(state.to_json(), provinces)
		var start: int = Time.get_ticks_usec()
		Ai.run(copy)
		best = mini(best, Time.get_ticks_usec() - start)
	# The budget is 10 ms on an idle gemstone; a busy host slows the reference work just as much.
	var load_factor: float = HostLoad.factor()
	gut.p("Ai.run on the 1939 map: %.2f ms, host load x%.2f" % [best / 1000.0, load_factor])
	assert_lt(best / 1000.0, 10.0 * load_factor, "once every 6 game hours")


## South is Dutch but held by Belgium, with these Belgian divisions in it.
func _south_occupied(state: GameState, belgians: int) -> void:
	state.set_controller(SOUTH, "BEL")
	for i: int in belgians:
		SpawnUnitCommand.new("BEL", SOUTH).apply(state)


func test_enough_divisions_counterattack_enemies_on_their_own_soil() -> void:
	var state: GameState = _state(3)
	_south_occupied(state, 1)
	for i: int in 6:
		state.tick()
	var attacking: Array = [1, 2, 3].filter(func(id: int) -> bool: return state.units[id]["route"] == [SOUTH])
	assert_eq(attacking.size(), 2, "two infantry beat one dug-in infantry at 1.5 to 1; the third holds the capital")
	assert_eq(state.units[3]["route"], [], "the capital keeps its last division")
	for i: int in 24 * 6:
		state.tick()
	assert_eq(state.controller_of(SOUTH), "NLD", "liberated")


func test_no_counterattack_at_poor_odds() -> void:
	var state: GameState = _state(2)
	_south_occupied(state, 1)
	for i: int in 6:
		state.tick()
	assert_false(state.units.values().any(func(u: Dictionary) -> bool: return u["owner"] == "NLD" and u["route"] == [SOUTH]), "one spare infantry against a dug-in one would lose")


func test_an_empty_occupied_province_is_taken_back() -> void:
	var state: GameState = _state(2)
	_south_occupied(state, 0)
	for i: int in 6 + 24 * 3:
		state.tick()
	assert_eq(state.controller_of(SOUTH), "NLD")


## The Dutch with these divisions in West, North and South, dug in at a border with an East that nobody holds.
func _at_the_border(counts: Array) -> GameState:
	var state: GameState = _state(0)
	state.player = "BEL"
	state.hour = Ai.WEAK_SPOT_HOUR
	for i: int in 3:
		for n: int in counts[i]:
			state.add_unit("NLD", [WEST, NORTH, SOUTH][i])
	return state


func _going_east(state: GameState) -> int:
	Ai.run(state)
	return _destinations(state, "NLD").count(EAST)


func test_a_weak_spot_next_door_is_taken_with_what_the_border_can_spare() -> void:
	var state: GameState = _at_the_border([1, 2, 1])
	assert_eq(_going_east(state), 1)
	for i: int in 24 * 5:
		state.tick()
	assert_eq(state.controller_of(EAST), "NLD")
	assert_eq(_going_east(_at_the_border([1, 1, 1])), 0, "nobody to spare")
	assert_eq(_going_east(_at_the_border([2, 2, 0])), 1, "nobody threatens South")
	state = _at_the_border([2, 2, 0])
	state.units[state.add_unit("BEL", EAST)]["strength"] = 5.0
	assert_eq(_going_east(state), 0, "the own border comes first")


func test_a_country_with_a_war_aim_leaves_weak_spots_to_its_armies() -> void:
	var state: GameState = _at_the_border([1, 2, 1])
	state.aims = {"NLD": [{"against": ["BEL"]}]}
	assert_eq(_going_east(state), 0)


func test_a_weak_spot_needs_strong_odds() -> void:
	var state: GameState = _at_the_border([1, 2, 1])
	state.units[state.add_unit("BEL", EAST)]["strength"] = 5.0
	assert_eq(_going_east(state), 1)
	state = _at_the_border([1, 2, 1])
	state.add_unit("BEL", EAST)
	assert_eq(_going_east(state), 0)


func test_more_enemies_next_to_it_than_can_go_make_it_no_weak_spot() -> void:
	for spare: int in [1, 2]:
		var state: GameState = _at_the_border([1, 1 + spare, 0])
		state.set_owner(SOUTH, "BEL")
		state.set_controller(SOUTH, "BEL")
		for i: int in 2:
			state.add_unit("BEL", SOUTH)
		assert_eq(_going_east(state), 0 if spare == 1 else 2)


func test_a_country_that_defends_takes_one_province_at_most() -> void:
	var state: GameState = _at_the_border([1, 3, 3])
	state.set_owner(SOUTH, "BEL")
	assert_eq(_going_east(state), 0, "it holds South already")
	state = _at_the_border([1, 3, 3])
	assert_eq(_going_east(state), 1)
	state.set_owner(WEST, "BEL")
	state.set_controller(WEST, "BEL")
	state.capitals.erase("NLD")
	Ai.run(state)
	assert_eq(_destinations(state, "NLD").count(WEST), 0, "one is on its way to East already")


func test_ground_that_an_ally_lost_is_no_weak_spot() -> void:
	var state: GameState = _at_the_border([1, 2, 1])
	state.set_owner(EAST, "FRA")
	assert_eq(_going_east(state), 0)


func test_an_attack_on_a_weak_spot_breaks_off_when_the_enemy_reinforces() -> void:
	var state: GameState = _at_the_border([1, 2, 1])
	assert_eq(_going_east(state), 1)
	for i: int in 3:
		state.add_unit("BEL", EAST)
	for i: int in 24 * 3:
		state.tick()
	assert_eq(_destinations(state, "NLD").count(EAST), 0)
	assert_eq(state.units.values().filter(func(u: Dictionary) -> bool: return u["owner"] == "NLD").size(), 4)


func test_divisions_cut_off_in_a_weak_spot_fight_their_way_back() -> void:
	var state: GameState = _at_the_border([1, 0, 0])
	state.set_controller(EAST, "NLD")
	for i: int in 2:
		state.add_unit("NLD", EAST)
	state.set_controller(NORTH, "BEL")
	state.set_controller(SOUTH, "BEL")
	Ai.run(state)
	assert_gt(_destinations(state, "NLD").count(NORTH) + _destinations(state, "NLD").count(SOUTH), 0)


func test_attackers_pull_back_when_the_enemy_reinforces() -> void:
	var state: GameState = _state(4)
	_south_occupied(state, 1)
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 6:
		state.tick()
	var sent: Array = [1, 2, 3, 4].filter(func(id: int) -> bool: return state.units[id]["route"] == [SOUTH])
	assert_eq(sent.size(), 2)
	MoveUnitCommand.new(6, SOUTH).apply(state)  # Belgium reinforces South
	for i: int in 24 * 8:
		state.tick()
	for id: int in sent:
		assert_true(state.units.has(id), "division %d pulled back instead of fighting 2 against 2 dug in" % id)


func test_a_division_on_its_way_does_not_guard_the_capital() -> void:
	var state: GameState = _state(3)
	state.units[2]["province"] = NORTH
	state.units[3]["province"] = NORTH
	MoveUnitCommand.new(3, WEST).apply(state)
	_south_occupied(state, 0)
	for i: int in 6:
		state.tick()
	assert_eq(state.units[1]["route"], [], "the only division standing in the capital stays")


func _in(state: GameState, province: int) -> Array:
	return state.units.keys().filter(func(id: int) -> bool: return state.units[id]["province"] == province)


func test_a_front_province_is_not_empty_while_its_replacement_is_on_the_way() -> void:
	var state: GameState = _state(3)
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	state.units[2]["province"] = NORTH
	state.units[3]["province"] = SOUTH
	state.set_route(3, PackedInt32Array([SOUTH, WEST, NORTH]))
	var left := false
	for i: int in 24 * 14:
		state.tick()
		assert_false(_in(state, NORTH).is_empty(), "hour %d" % state.hour)
		left = left or _in(state, SOUTH).has(2)
	assert_true(left, "once relieved, the first one goes to the empty South")


## The last division of North, with South in more danger, and possibly others in South and West.
func _spread_from_north(in_south: int, spare: int, ground: GameState.Ground = GameState.Ground.OWN) -> GameState:
	var state: GameState = _state(1 + spare + in_south)
	state.units[1]["province"] = NORTH
	var idle: Array[int] = [1]
	if spare:
		idle.append(2)
	if in_south:
		state.units[state.units.size()]["province"] = SOUTH
	Ai.spread(state, "NLD", idle, {NORTH: 1.0, SOUTH: 10.0}, Ai.headings(state, "NLD"), 0, ground)
	return state


func test_the_last_division_only_leaves_for_a_province_without_any() -> void:
	assert_eq(_spread_from_north(1, 0).units[1]["route"], [], "South is held")
	assert_eq(_spread_from_north(0, 0).units[1]["route"], [WEST, SOUTH], "South is empty and in more danger")


func test_the_last_division_does_not_leave_for_a_province_without_its_own_type() -> void:
	var state: GameState = _state(2)
	state.units[1]["province"] = NORTH
	state.units[2]["province"] = SOUTH
	# As for the anti-tank divisions: the infantry in South is not among the defenders.
	Ai.spread(state, "NLD", [1] as Array[int], {NORTH: 1.0, SOUTH: 10.0}, {NORTH: 1})
	assert_eq(state.units[1]["route"], [])


## Its last division in North, an armoured car, and South held and in more danger.
func _spread_with_a_car(car_in: int, car_to: int = 0, south_held: bool = true) -> GameState:
	var state: GameState = _state(2 if south_held else 1)
	state.units[1]["province"] = NORTH
	if south_held:
		state.units[2]["province"] = SOUTH
	var car: int = state.add_unit("NLD", car_in, "armoured_car")
	if car_to:
		state.set_route(car, PackedInt32Array([car_in, car_to]))
	var holding: Array = state.units.keys().filter(state.holds_ground)
	Ai.spread(state, "NLD", [1] as Array[int], {NORTH: 1.0, SOUTH: 10.0}, Ai.headings(state, "NLD", holding))
	return state


func test_armoured_cars_neither_hold_nor_relieve_a_province() -> void:
	assert_eq(_spread_with_a_car(NORTH).units[1]["route"], [], "next to a car it is still the last division")
	assert_eq(_spread_with_a_car(EAST, NORTH).units[1]["route"], [], "a car on its way home is no relief")
	assert_eq(_spread_with_a_car(SOUTH, 0, false).units[1]["route"], [WEST, SOUTH], "South only has a car")


func test_spare_divisions_go_before_the_last_one_of_a_front_province() -> void:
	var state: GameState = _spread_from_north(0, 1)
	assert_eq(state.units[1]["route"], [])
	assert_eq(state.units[2]["route"], [SOUTH])


func test_the_fronts_of_the_player_still_send_the_last_division() -> void:
	assert_eq(_spread_from_north(1, 0, GameState.Ground.FRIENDLY).units[1]["route"], [WEST, SOUTH])


## West is a Dutch factory; the Netherlands has plenty in stock.
func _with_factory(state: GameState, stock: Dictionary = {"manpower": 100.0, "steel": 100.0, "oil": 100.0}) -> GameState:
	for id: int in state._provinces.ids():
		state._provinces.get_province(id)["factory"] = id == WEST
	state.stockpiles["NLD"] = stock.duplicate()
	state.imports["NLD"] = {"manpower": 20.0}
	return state


func _ordered(state: GameState) -> int:
	return state.queue(WEST).size()


func test_an_ai_country_at_war_builds_up_to_its_target() -> void:
	var state: GameState = _with_factory(_state(1))
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 24:
		state.tick()
	# Two front provinces (North, South): target 1.5 × 2 + 1 = 4 divisions, one stands already.
	assert_eq(_ordered(state), 3)
	assert_eq(state.queue(WEST).filter(func(o: Dictionary) -> bool: return o["type"] == "armoured_car").size(), 1, "one is armoured cars")


func test_a_short_front_still_builds_against_a_big_enemy() -> void:
	var state: GameState = _with_factory(_state(1), {"manpower": 1000.0, "steel": 1000.0, "oil": 1000.0})
	for i: int in 10:
		SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 24:
		state.tick()
	# Half of Belgium's 10 beats 1.5 × 2 front provinces: target 5 + 1, one stands already.
	assert_eq(_ordered(state), 5)


func test_enemies_far_from_the_front_do_not_count() -> void:
	const ISLAND := 5
	var state: GameState = _with_factory(_state(1), {"manpower": 1000.0, "steel": 1000.0, "oil": 1000.0})
	state.set_owner(ISLAND, "BEL")
	state.set_controller(ISLAND, "BEL")
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 10:
		SpawnUnitCommand.new("BEL", ISLAND).apply(state)
	for i: int in 24:
		state.tick()
	assert_eq(_ordered(state), 3, "only the front counts: 1.5 × 2 + 1, one stands already")


func test_ai_production_keeps_a_reserve() -> void:
	var state: GameState = _with_factory(_state(1), {"manpower": 40.0, "steel": 20.0, "oil": 0.0})
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 24:
		state.tick()
	assert_eq(_ordered(state), 1, "one infantry; the second would eat the reserve")
	assert_gte(state.stockpile("NLD")["manpower"], Ai.RESERVE["manpower"])


func test_the_computer_builds_no_more_than_it_can_keep() -> void:
	var state: GameState = _with_factory(_state(1), {"manpower": 1000.0, "steel": 1000.0, "oil": 1000.0})
	state.imports["NLD"] = {"manpower": 4.5}
	for i: int in 10:
		SpawnUnitCommand.new("BEL", EAST).apply(state)
	for i: int in 48:
		state.tick()
	assert_eq(_ordered(state), 3, "4 in all")


func test_a_country_that_expects_war_builds_half_of_what_it_can_keep_in_peace() -> void:
	for aims: Dictionary in [{"BEL": [{"against": ["NLD"]}]}, {"NLD": [{"against": ["BEL"]}]}]:
		var calm := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
		var state: GameState = _with_factory(calm, {"manpower": 1000.0, "steel": 1000.0, "oil": 1000.0})
		state.imports["NLD"] = {"manpower": 7.0}
		state.ai_enabled = true
		state.aims = aims
		for i: int in 24 * 20:
			state.tick()
		assert_eq(state.units.values().map(func(u: Dictionary) -> String: return u["type"]), ["infantry", "infantry", "infantry"])


func test_no_building_in_peace_or_for_the_player() -> void:
	var calm := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	calm.ai_enabled = true
	_with_factory(calm)
	for i: int in 24:
		calm.tick()
	assert_eq(_ordered(calm), 0, "at peace")
	var mine: GameState = _with_factory(_state(1))
	mine.player = "NLD"
	for i: int in 24:
		mine.tick()
	assert_eq(_ordered(mine), 0, "the player's country")


func test_half_a_year_of_1939_with_an_idle_player_holds_the_front() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	state.player = "DEU"
	state.ai_enabled = true
	var start: Dictionary = {}
	for id: int in provinces.ids():
		start[id] = state.controller_of(id)
	var began: int = Time.get_ticks_msec()
	for i: int in 24 * 180:
		state.tick()
	var moved: Array = provinces.ids().filter(func(id: int) -> bool: return state.controller_of(id) != start[id])
	gut.p("180 days: %d divisions, %d s" % [state.units.size(), (Time.get_ticks_msec() - began) / 1000])
	var takers: Array = moved.map(state.controller_of)
	assert_true(takers.all(func(tag: String) -> bool: return takers.count(tag) == 1), "each takes one weak spot at most (ADR-050): %s" % [takers])
	assert_true(moved.all(func(id: int) -> bool: return start[id] == "DEU" and state.neighbours(id).any(func(n: int) -> bool: return start[n] == state.controller_of(id))))
	assert_true(state.country_tags().all(func(tag: String) -> bool: return not state.is_defeated(tag)))
	assert_lt(state.units.size(), 300, "armies stay in the tens per country")


func test_no_counterattack_into_mountains_at_odds_that_do_on_plains() -> void:
	var state: GameState = _state(3)
	state._provinces.get_province(SOUTH)["terrain"] = "mountains"
	_south_occupied(state, 1)
	for i: int in 6:
		state.tick()
	assert_false(state.units.values().any(func(u: Dictionary) -> bool: return u["owner"] == "NLD" and u["route"] == [SOUTH]))
