extends GutTest
## What the computer builds against what it sees, and where its guns and anti-tank guns go (ADR-038).

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5
const PLENTY: Dictionary = {"manpower": 1000.0, "steel": 1000.0, "oil": 1000.0}


## The Dutch computer holds West (its capital and factory), North and South against Belgian East, which borders the
## last two. Province -> unit types, per side.
func _state(dutch: Dictionary = {}, belgian: Dictionary = {}) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	state.fog = false
	for id: int in state._provinces.ids():
		state._provinces.get_province(id)["factory"] = id == WEST
	state.capitals["NLD"] = WEST
	for province: int in [EAST, ISLAND]:
		state.set_owner(province, "BEL")
		state.set_controller(province, "BEL")
	state.player = "BEL"
	state.ai_enabled = true
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	for side: Array in [["NLD", dutch], ["BEL", belgian]]:
		for province: int in side[1]:
			for unit_type: String in side[1][province]:
				state.add_unit(side[0], province, unit_type)
	return state


func _tick(state: GameState, hours: int) -> void:
	for i: int in hours:
		state.tick()


func _of_type(state: GameState, unit_type: String, country: String = "NLD") -> Array:
	return state.units.keys().filter(func(id: int) -> bool: return state.units[id]["type"] == unit_type and state.units[id]["owner"] == country)


func _heading(state: GameState, unit: int) -> int:
	var data: Dictionary = state.units[unit]
	return data["province"] if data["route"].is_empty() else data["route"].back()


func _has_guard(state: GameState, province: int) -> bool:
	return state.units.values().any(func(u: Dictionary) -> bool:
		return u["owner"] == "NLD" and u["province"] == province and u["route"].is_empty() and not state.is_artillery(u["id"]))


## What the Netherlands orders on one day with this in stock, against ten Belgian divisions: up to a target of six.
func _orders(enemies: Array, stock: Dictionary, dutch: Array = [], income: Dictionary = {}) -> Array:
	var state: GameState = _state({WEST: dutch}, {EAST: enemies})
	state.stockpiles["NLD"] = stock.duplicate()
	state.imports["NLD"] = income.merged({"manpower": 20.0})
	Ai.run(state)
	return state.queue(WEST).map(func(order: Dictionary) -> String: return order["type"])


func _many(unit_type: String, count: int) -> Array:
	var result: Array = []
	result.resize(count)
	result.fill(unit_type)
	return result


func test_without_enemy_armour_three_in_four_are_infantry_after_one_armoured_car() -> void:
	var orders: Array = _orders(_many("infantry", 14), PLENTY)
	assert_eq(orders.size(), 8)
	assert_eq(orders, ["infantry", "infantry", "infantry", "armoured_car", "armour", "infantry", "infantry", "motorised"])


func test_against_armour_one_in_four_is_anti_tank() -> void:
	var orders: Array = _orders(_many("infantry", 9) + _many("armour", 5), PLENTY)
	assert_eq(orders, ["anti_tank", "infantry", "infantry", "armoured_car", "anti_tank", "armour", "infantry", "motorised"])


func test_a_quarter_of_the_enemies_is_what_counts_as_armour() -> void:
	assert_true(_orders(_many("infantry", 6) + _many("armour", 2), PLENTY).has("anti_tank"), "2 of 8")
	assert_false(_orders(_many("infantry", 7) + _many("armour", 2), PLENTY).has("anti_tank"), "2 of 9")


func test_only_armour_at_the_front_counts() -> void:
	var state: GameState = _state({}, {EAST: _many("infantry", 6), ISLAND: _many("armour", 20)})
	state.stockpiles["NLD"] = PLENTY.duplicate()
	Ai.run(state)
	assert_eq(state.queue(WEST).size(), 4)
	assert_false(state.queue(WEST).any(func(o: Dictionary) -> bool: return o["type"] == "anti_tank"))


func test_the_fourth_is_the_type_it_has_least_of() -> void:
	var enemies: Array = _many("infantry", 22)
	assert_eq(_orders(enemies, PLENTY, _many("infantry", 8) + ["armoured_car", "armour", "motorised"]), ["artillery"])
	assert_eq(_orders(enemies, PLENTY, _many("infantry", 8) + ["armoured_car", "armour", "artillery"]), ["motorised"])


func test_without_oil_the_fourth_is_artillery() -> void:
	var orders: Array = _orders(_many("infantry", 14), {"manpower": 1000.0, "steel": 1000.0, "oil": 0.0})
	assert_eq(orders, ["infantry", "infantry", "infantry", "artillery", "infantry", "infantry", "infantry", "artillery"])


func test_the_line_is_held_before_the_fourth_type_comes() -> void:
	var state: GameState = _state()
	state.stockpiles["NLD"] = PLENTY.duplicate()
	assert_eq(Ai.next_type(state, "NLD", {"infantry": 7}, PLENTY, false, 8), "infantry")
	assert_eq(Ai.next_type(state, "NLD", {"infantry": 8}, PLENTY, false, 8), "armoured_car")
	assert_eq(Ai.next_type(state, "NLD", {"infantry": 7, "armoured_car": 1}, PLENTY, false, 8), "armour")
	assert_eq(Ai.next_type(state, "NLD", {"infantry": 7}, PLENTY, true, 8), "anti_tank", "armour can't wait")


func test_it_waits_for_a_type_only_when_its_income_brings_it_soon() -> void:
	var enemies: Array = _many("armour", 14)
	var stock: Dictionary = {"manpower": 100.0, "steel": 20.0, "oil": 0.0}
	assert_eq(_orders(enemies, stock, ["infantry"], {"steel": 2.0}), [], "enough for infantry, but an anti-tank division is 20 steel: ten days")
	assert_eq(_orders(enemies, stock, ["infantry"], {"steel": 1.9}), ["infantry"], "too long to wait")


func test_no_country_waits_long_for_its_next_division() -> void:
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(ProvinceIndex.load_from("res://data/provinces.json"), tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	for tag: String in ["POL", "NLD", "BEL", "DNK", "CHE", "LUX"]:
		var income: Dictionary = state.daily_income(tag)
		var stock: Dictionary = {"manpower": 10.0, "steel": 5.0, "oil": 0.0}
		var counts: Dictionary = {}
		var waited := 0
		var longest := 0
		for day: int in 200:
			for resource: String in income:
				stock[resource] += income[resource]
			state.stockpiles[tag] = stock
			var next: String = Ai.next_type(state, tag, counts, income, true, 5)
			waited += 1
			if Ai._affordable(state, tag, next):
				longest = maxi(longest, waited)
				waited = 0
				counts[next] = counts.get(next, 0) + 1
				for resource: String in state.unit_types[next]["cost"]:
					stock[resource] -= state.unit_types[next]["cost"][resource]
		gut.p("%s, 200 days against armour: %s, longest wait %d days" % [tag, counts, longest])
		assert_lte(maxi(longest, waited), 11, tag)
		assert_gt(counts.get("anti_tank", 0), 0, tag)


func test_guns_go_to_a_front_province_that_is_held_and_shell_the_enemy() -> void:
	var state: GameState = _state({WEST: ["infantry", "artillery"], SOUTH: ["infantry"]}, {EAST: ["infantry"]})
	Ai.run(state)
	var gun: int = _of_type(state, "artillery")[0]
	assert_eq(_heading(state, gun), SOUTH, "nobody holds North")
	_tick(state, 24 * 5)
	assert_eq(state.units[gun]["province"], SOUTH)
	assert_eq(state.shells(gun), EAST)
	assert_almost_eq(state.units[_of_type(state, "infantry", "BEL")[0]]["strength"], GameState.SHELLING_LIMIT, 0.01)


func test_guns_are_never_alone_at_the_front() -> void:
	var state: GameState = _state({SOUTH: ["artillery"], WEST: ["infantry"]}, {EAST: ["infantry"]})
	Ai.run(state)
	assert_eq(_heading(state, 1), WEST, "the only division holds the capital, and the guns go there")
	var held: GameState = _state({SOUTH: ["artillery"], NORTH: ["infantry"], WEST: ["infantry"]}, {EAST: ["infantry"]})
	Ai.run(held)
	assert_eq(_heading(held, 1), NORTH, "to the province that is held")


func test_a_division_stays_with_the_guns() -> void:
	var state: GameState = _state({SOUTH: ["infantry", "artillery"], WEST: ["infantry"]}, {EAST: _many("infantry", 2)})
	for i: int in 24 * 20:
		state.tick()
		if state.units[2]["route"].is_empty() and state.units[2]["province"] != WEST:
			assert_true(_has_guard(state, state.units[2]["province"]), "hour %d" % state.hour)
	assert_eq(state.shells(2), EAST)


func test_the_division_with_the_guns_does_not_join_a_counterattack() -> void:
	var state: GameState = _state({WEST: ["infantry"], NORTH: ["infantry", "artillery"]}, {})
	state.set_controller(EAST, "NLD")
	state.set_owner(EAST, "NLD")
	state.set_controller(EAST, "BEL")
	Ai.run(state)
	assert_eq(state.units[2]["route"], [], "it could walk into empty East")
	assert_eq(state.units[3]["route"], [], "and guns never do")


func test_guns_help_a_counterattack_next_door() -> void:
	var state: GameState = _state({WEST: ["infantry"], NORTH: ["infantry", "infantry", "artillery"], SOUTH: ["infantry"]}, {EAST: ["infantry"]})
	_split_east(state)
	state.set_owner(EAST, "NLD")
	Ai.run(state)
	assert_eq([_heading(state, 2), _heading(state, 3), state.shells(4)], [NORTH, NORTH, EAST], "one against one dug in would lose")
	_tick(state, 12)
	assert_eq([_heading(state, 2), _heading(state, 3), state.shells(4)], [EAST, NORTH, EAST])
	_tick(state, 24 * 4)
	assert_eq(state.controller_of(EAST), "NLD")


func test_a_battle_that_only_the_guns_keep_going_is_broken_off() -> void:
	var state: GameState = _state({WEST: ["infantry"], NORTH: ["infantry", "infantry", "artillery"], SOUTH: ["infantry"]}, {EAST: _many("infantry", 2)})
	_split_east(state)
	state.set_owner(EAST, "NLD")
	for id: int in _of_type(state, "infantry", "BEL"):
		state.units[id]["strength"] = GameState.SHELLING_LIMIT
	state.shell(4, EAST, PackedInt32Array([NORTH]))
	state.set_route(3, PackedInt32Array([NORTH, EAST]))
	state.units[3]["progress_km"] = state.border_km(NORTH, EAST)
	state._update_battles()
	assert_eq(Odds.at(state, EAST, "NLD")["odds"], "even", "poor without the guns")
	Ai.run(state)
	assert_eq(state.units[3]["route"], [])
	assert_eq(state.shells(4), EAST, "the guns go on")


func test_a_division_attacked_on_its_way_to_a_counterattack_goes_on() -> void:
	var state: GameState = _state({NORTH: ["infantry"], SOUTH: _many("infantry", 2)}, {})
	_occupy_west(state, 1)
	state.set_owner(EAST, "NLD")
	state.set_route(1, PackedInt32Array([NORTH, EAST]))
	state.units[1]["progress_km"] = 5.0
	state.set_route(4, PackedInt32Array([WEST, NORTH]))
	state.units[4]["progress_km"] = state.border_km(WEST, NORTH)
	state._update_battles()
	assert_true(state.attacking(1), "on the road and in battle, but not for East")
	Ai.run(state)
	assert_eq(state.units[1]["route"], [EAST])


func test_guns_shell_the_strongest_enemy_next_door() -> void:
	var state: GameState = _state({NORTH: ["infantry", "artillery"], WEST: ["infantry"]}, {EAST: ["infantry"]})
	_occupy_west(state, 2)
	Ai.run(state)
	assert_eq(state.shells(2), WEST)
	for i: int in 3:
		state.add_unit("BEL", EAST)
	Ai.run(state)
	assert_eq(state.shells(2), EAST, "it is clearly stronger now")


## The Belgians hold West, and the Dutch capital has moved to North.
func _occupy_west(state: GameState, belgians: int) -> void:
	state.capitals["NLD"] = NORTH
	state.units[3]["province"] = NORTH
	state.set_owner(WEST, "BEL")
	state.set_controller(WEST, "BEL")
	for i: int in belgians:
		state.add_unit("BEL", WEST)


func test_shelled_guns_fire_back_at_the_guns_first() -> void:
	var state: GameState = _state({NORTH: ["infantry", "artillery"], WEST: ["infantry"]}, {EAST: ["infantry", "artillery"]})
	Ai.run(state)
	assert_eq(state.shells(2), EAST)
	var gun: int = _of_type(state, "artillery", "BEL")[0]
	MoveUnitCommand.new(gun, NORTH).apply(state)
	Ai.run(state)
	assert_eq(state.units[2]["shelling"], 0, "without a target of their own they hit only the guns")
	assert_eq(state.gunfire()[2], EAST)
	state.units[gun]["strength"] = GameState.SHELLING_LIMIT
	Ai.run(state)
	assert_eq(state.shells(2), EAST, "those are worn down: back to everyone there")


## A worn-down gun recovers 1 strength between two runs of the AI.
func test_guns_dont_turn_back_to_a_worn_down_gun_at_every_run() -> void:
	var state: GameState = _state({NORTH: ["infantry", "artillery"], WEST: ["infantry"]}, {EAST: ["infantry", "artillery"]})
	_occupy_west(state, 4)
	var gun: int = _of_type(state, "artillery", "BEL")[0]
	MoveUnitCommand.new(gun, NORTH).apply(state)
	var orders: Array = []
	for i: int in 4 * 20:
		_tick(state, Ai.EVERY_HOURS)
		orders.append(state.units[2]["shelling"])
	assert_true(orders.has(0), "it fires back")
	assert_true(orders.has(WEST), "and shells the strongest enemy after that")
	var turns: int = range(1, orders.size()).filter(func(i: int) -> bool: return orders[i] != orders[i - 1]).size()
	gut.p("%d turns in 20 days" % turns)
	assert_lt(turns, 40)


func test_shelling_moves_nobody() -> void:
	var state: GameState = _state({SOUTH: _many("infantry", 2), NORTH: _many("infantry", 2), WEST: ["infantry"]}, {EAST: ["infantry", "artillery"]})
	MoveUnitCommand.new(_of_type(state, "artillery", "BEL")[0], SOUTH).apply(state)
	_tick(state, 24 * 5)
	for id: int in _of_type(state, "infantry"):
		assert_eq(state.units[id]["route"], [])
	assert_almost_eq(state.units[1]["strength"], GameState.SHELLING_LIMIT, 0.01)


func test_anti_tank_goes_where_the_most_armour_stands() -> void:
	var state: GameState = _state({SOUTH: ["anti_tank", "infantry"], NORTH: ["infantry"], WEST: ["infantry"]}, {EAST: _many("infantry", 2)})
	_split_east(state)
	state.add_unit("BEL", EAST, "armour")
	Ai.run(state)
	assert_eq(_heading(state, 1), NORTH)


## East borders only North now, and Belgian Island only South.
func _split_east(state: GameState) -> void:
	state._provinces.get_province(SOUTH)["neighbours"] = [WEST, ISLAND]
	state._provinces.get_province(ISLAND)["neighbours"] = [SOUTH]
	state._provinces.get_province(ISLAND)["borders"] = [0.5]
	state._provinces.get_province(EAST)["neighbours"] = [NORTH]
	state._provinces.get_province(EAST)["borders"] = [0.5]


func test_the_only_division_in_the_capital_stays_also_when_it_is_anti_tank() -> void:
	var state: GameState = _state({WEST: ["anti_tank"]}, {EAST: ["armour"]})
	_tick(state, 24)
	assert_eq(_heading(state, 1), WEST)


func test_what_the_ai_does_not_see_changes_nothing() -> void:
	var orders: Array = []
	for hidden: Array in [[], _many("armour", 5)]:
		var state: GameState = _state({WEST: _many("infantry", 3) + ["anti_tank", "artillery"]}, {EAST: ["infantry"], ISLAND: hidden})
		state.stockpiles["NLD"] = PLENTY.duplicate()
		Ai.run(state)
		orders.append([state.queue(WEST), range(1, 6).map(func(id: int) -> int: return _heading(state, id))])
	assert_eq(orders[0], orders[1])


func test_an_ai_with_every_type_is_deterministic_and_survives_a_save() -> void:
	var a: GameState = _state({WEST: ["infantry", "infantry", "anti_tank", "artillery", "armour", "motorised"]}, {EAST: ["armour", "infantry", "artillery"]})
	a.stockpiles["NLD"] = {"manpower": 200.0, "steel": 200.0, "oil": 60.0}
	_tick(a, 20)
	var b: GameState = GameState.from_json(a.to_json(), a._provinces)
	b.capitals["NLD"] = WEST
	for i: int in 24 * 10:
		a.tick()
		b.tick()
	assert_eq(b.to_json(), a.to_json())


func test_two_anti_tank_divisions_in_the_capital_dont_both_leave() -> void:
	var state: GameState = _state({WEST: ["anti_tank", "anti_tank"]}, {EAST: _many("armour", 2)})
	Ai.run(state)
	assert_eq([_heading(state, 1), _heading(state, 2)].count(WEST), 1)
	for i: int in 24 * 10:
		state.tick()
		assert_true(_has_guard(state, WEST), "hour %d" % state.hour)


func test_the_capital_is_held_until_anti_tank_from_far_away_is_there() -> void:
	var state: GameState = _state({SOUTH: ["infantry"], WEST: ["anti_tank"]}, {EAST: _many("armour", 3)})
	state.capitals["NLD"] = SOUTH
	var empty := 0
	for i: int in 24 * 10:
		state.tick()
		empty += int(not _has_guard(state, SOUTH))
	assert_eq(empty, 0)


## They fire back only at the province of the first of those guns.
func test_guns_shelled_from_two_provinces_dont_fire_back_for_ever() -> void:
	var state: GameState = _state({NORTH: ["infantry", "artillery"], WEST: ["infantry"]}, {EAST: ["infantry", "artillery"]})
	_occupy_west(state, 4)
	state.add_unit("BEL", WEST, "artillery")
	for gun: int in _of_type(state, "artillery", "BEL"):
		MoveUnitCommand.new(gun, NORTH).apply(state)
	var orders: Array = []
	for i: int in 4 * 20:
		_tick(state, Ai.EVERY_HOURS)
		orders.append(state.units[2]["shelling"])
	gut.p("%d of 80 runs firing back" % orders.count(0))
	assert_true(orders.has(0), "it fires back")
	assert_gt(orders.count(WEST), 40, "but mostly shells the strongest enemy")


func test_the_ai_sends_its_scouts_to_the_largest_unknown_enemy() -> void:
	var state: GameState = _state({WEST: ["armoured_car", "infantry"], NORTH: ["infantry"], SOUTH: ["infantry"]}, {EAST: ["infantry", "infantry"]})
	state.fog = true
	Ai.run(state)
	assert_eq(state.units[1]["route"].back(), EAST)


func _car_in_east(belgian: Array, strength: float = 100.0) -> GameState:
	var state: GameState = _state({EAST: ["armoured_car"], NORTH: ["infantry"], SOUTH: ["infantry"], WEST: ["infantry"]}, {EAST: belgian})
	state.fog = true
	state.units[1]["back_from"] = NORTH
	state.units[1]["strength"] = strength
	Ai.run(state)
	return state


func test_ai_scouts_stay_where_they_find_armour_and_go_home_worn() -> void:
	assert_true(_car_in_east(["armour"]).units[1]["route"].is_empty())
	assert_eq(_car_in_east(["armour"], 40.0).units[1]["route"], [NORTH])


func test_ai_scouts_at_home_wait_until_they_can_be_caught_twice() -> void:
	for strength: float in [80.0, 81.0]:
		var state: GameState = _state({NORTH: ["armoured_car", "infantry"], SOUTH: ["infantry"], WEST: ["infantry"]}, {EAST: ["infantry"]})
		state.fog = true
		state.units[1]["strength"] = strength
		Ai.run(state)
		assert_eq(state.units[1]["route"], [] if strength == 80.0 else [EAST])


func test_ai_scouts_hunt_enemy_scouts() -> void:
	var state: GameState = _state({NORTH: ["armoured_car", "infantry"], SOUTH: ["infantry", "armoured_car"], WEST: ["infantry"]}, {EAST: ["infantry"]})
	state.units[4]["owner"] = "BEL"
	state.fog = true
	Ai.run(state)
	assert_true(state.scouting(4))
	assert_eq(state.units[1]["route"], [WEST, SOUTH])
	assert_true(state.is_idle(3), "the infantry doesn't mind them")


func test_the_ai_builds_one_armoured_car_division_once_the_line_is_held() -> void:
	assert_eq(_orders(_many("infantry", 10), PLENTY, ["infantry", "infantry", "infantry"]).count("armoured_car"), 1)
	assert_eq(_orders(_many("infantry", 10), PLENTY, ["infantry", "infantry", "infantry", "armoured_car"]).count("armoured_car"), 0)


func test_armoured_cars_count_as_no_armour() -> void:
	assert_eq(_orders(_many("armoured_car", 10), PLENTY).count("anti_tank"), 0)


func test_the_armour_its_scouts_find_counts_among_those_it_sees() -> void:
	for found: String in ["armour", "infantry"]:
		var state: GameState = _state({EAST: ["armoured_car"], WEST: ["infantry"]}, {EAST: [found]})
		state.set_controller(NORTH, "BEL")
		state.set_owner(NORTH, "BEL")
		for i: int in 6:
			state.add_unit("BEL", NORTH)
		state.fog = true
		state._sights.clear()
		state.stockpiles["NLD"] = PLENTY.duplicate()
		assert_eq(state.sight("NLD").size(NORTH), 8, "many it can't make out")
		Ai._produce(state, "NLD", true)
		assert_eq(state.queue(WEST)[0]["type"], "anti_tank" if found == "armour" else "infantry")
