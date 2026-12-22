extends GutTest
## What a country sees of the divisions of others, and that nothing it does or is shown gives away the rest (ADR-039).

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5


## The Netherlands holds West; Belgium the rest: North and South next to it, East behind them. Province -> unit types.
func _state(dutch: Dictionary = {}, belgian: Dictionary = {}) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL", "FRA"] as Array[String])
	for province: int in [NORTH, SOUTH, EAST, ISLAND]:
		state.set_owner(province, "BEL")
		state.set_controller(province, "BEL")
	state.declare_war("NLD", "BEL")
	for side: Array in [["NLD", dutch], ["BEL", belgian]]:
		for province: int in side[1]:
			for unit_type: String in side[1][province]:
				state.add_unit(side[0], province, unit_type)
	return state


func _infantry(number: int) -> Array:
	var result: Array = []
	result.resize(number)
	result.fill("infantry")
	return result


func test_a_country_sees_its_own_ground_fully_the_next_roughly_and_no_further() -> void:
	var state: GameState = _state({}, {SOUTH: _infantry(4), EAST: _infantry(4)})
	var sight: Sight = state.sight("NLD")
	assert_eq([WEST, NORTH, SOUTH, EAST, ISLAND].map(sight.level), [Sight.FULL, Sight.ROUGH, Sight.ROUGH, Sight.NONE, Sight.NONE])
	assert_eq([WEST, NORTH, SOUTH, EAST, ISLAND].map(sight.size), [0, 0, 5, 0, 0])
	assert_false(sight.sees(1))
	assert_true(state.sight("BEL").sees(1))


func test_sizes_count_the_most_divisions_they_allow() -> void:
	var sizes: Array = []
	for number: int in [0, 1, 2, 3, 5, 6, 20]:
		sizes.append(_state({}, {SOUTH: _infantry(number)}).sight("NLD").size(SOUTH))
	assert_eq(sizes, [0, 2, 2, 5, 5, 8, 8])


func test_countries_at_peace_see_each_other_the_same_way() -> void:
	var state: GameState = _state({}, {SOUTH: _infantry(1)})
	state.set_controller(WEST, "FRA")
	assert_false(state.at_war("FRA", "BEL"))
	assert_eq(state.sight("FRA").size(SOUTH), 2)
	assert_false(state.sight("FRA").sees(1))


func test_no_country_chosen_sees_everything() -> void:
	var state: GameState = _state({}, {EAST: _infantry(1)})
	assert_true(state.sight("").sees(1))
	assert_eq(state.sight("").level(EAST), Sight.FULL)


func test_estimated_divisions_are_full_strength_infantry_of_the_holder() -> void:
	var state: GameState = _state({}, {SOUTH: ["armour", "artillery", "armour"]})
	state.units[1]["strength"] = 10.0
	var known: Array = state.sight("NLD").divisions(SOUTH)
	assert_eq(known.size(), 5)
	for id: int in known:
		assert_false(state.units.has(id))
		assert_eq([state.unit(id)["type"], state.unit(id)["strength"], state.unit(id)["owner"]], ["infantry", 100.0, "BEL"])


func test_sight_moves_along_with_a_division() -> void:
	var state: GameState = _state({WEST: ["infantry"]}, {EAST: _infantry(3)})
	assert_eq(state.sight("NLD").level(EAST), Sight.NONE)
	MoveUnitCommand.new(1, SOUTH).apply(state)
	while state.controller_of(SOUTH) == "BEL":
		state.tick()
	assert_eq(state.sight("NLD").level(SOUTH), Sight.FULL)
	assert_eq(state.sight("NLD").size(EAST), 5)
	MoveUnitCommand.new(2, NORTH).apply(state)
	while state.units[2]["province"] == EAST:
		state.tick()
	assert_eq(state.sight("NLD").size(EAST), 2)


func test_sight_changes_when_a_province_falls() -> void:
	var state: GameState = _state({}, {SOUTH: _infantry(3), EAST: _infantry(1)})
	assert_eq(state.sight("NLD").size(SOUTH), 5)
	state.set_controller(WEST, "BEL")
	assert_eq(state.sight("NLD").level(SOUTH), Sight.NONE)
	state.set_controller(NORTH, "NLD")
	assert_eq(state.sight("NLD").size(EAST), 2)


func test_a_battle_shows_both_sides_to_each_other_but_not_who_stands_behind() -> void:
	var state: GameState = _state({WEST: _infantry(2)}, {SOUTH: ["armour", "infantry"]})
	MoveUnitCommand.new(1, SOUTH).apply(state)
	while not state.battle_at(SOUTH):
		assert_false(state.sight("NLD").sees(3))
		state.tick()
	assert_eq(state.sight("NLD").level(SOUTH), Sight.FULL)
	assert_eq(state.sight("NLD").divisions(SOUTH), [3, 4])
	assert_true(state.sight("BEL").sees(1))
	assert_false(state.sight("BEL").sees(2))
	assert_eq(state.sight("BEL").size(WEST), 2)
	RetreatCommand.new("NLD", SOUTH).apply(state)
	assert_eq(state.sight("NLD").divisions(SOUTH).size(), 2)
	assert_false(state.sight("NLD").sees(3))


func test_a_division_that_crosses_the_border_into_empty_ground_is_seen() -> void:
	var state: GameState = _state({}, {SOUTH: ["infantry"]})
	MoveUnitCommand.new(1, WEST).apply(state)
	while state.units[1]["progress_km"] < state.border_km(SOUTH, WEST):
		assert_false(state.sight("NLD").sees(1))
		state.tick()
	assert_eq(state.units[1]["province"], SOUTH)
	assert_true(state.sight("NLD").sees(1))
	assert_eq(state.sight("NLD").size(SOUTH), 0)


func test_guns_that_fire_at_a_country_are_seen() -> void:
	var state: GameState = _state({WEST: ["infantry"]}, {SOUTH: ["artillery", "infantry"]})
	assert_false(state.sight("NLD").sees(2))
	MoveUnitCommand.new(2, WEST).apply(state)
	assert_true(state.sight("NLD").sees(2))
	assert_false(state.sight("NLD").sees(3))
	assert_eq(state.sight("NLD").divisions(SOUTH).size(), 3)


func test_guns_see_what_they_shell_once_they_have_fired() -> void:
	var state: GameState = _state({WEST: ["artillery"]}, {SOUTH: ["infantry", "artillery"]})
	MoveUnitCommand.new(1, SOUTH).apply(state)
	assert_eq(state.shells(1), SOUTH)
	assert_false(state.sight("NLD").sees(2) or state.sight("NLD").sees(3), "an order shows nothing yet")
	state.tick()
	assert_eq(state.sight("NLD").divisions(SOUTH), [2, 3])
	MoveUnitCommand.new(1, WEST).apply(state)
	assert_false(state.sight("NLD").sees(2))


func test_guns_that_fired_back_show_nothing_when_ordered_to_shell() -> void:
	var state: GameState = _state({WEST: ["artillery"]}, {SOUTH: ["infantry", "artillery"]})
	MoveUnitCommand.new(3, WEST).apply(state)
	state.tick()
	assert_lt(state.units[3]["strength"], 100.0, "the idle guns fired back")
	MoveUnitCommand.new(1, SOUTH).apply(state)
	assert_eq(state.shells(1), SOUTH)
	assert_false(state.sight("NLD").sees(2))
	state.tick()
	assert_true(state.sight("NLD").sees(2))


func test_guns_that_shelled_one_province_show_nothing_of_the_next_yet() -> void:
	var state: GameState = _state({WEST: ["artillery", "artillery"]}, {SOUTH: _infantry(1), NORTH: _infantry(1)})
	MoveUnitCommand.new(1, SOUTH).apply(state)
	MoveUnitCommand.new(2, NORTH).apply(state)
	state.tick()
	MoveUnitCommand.new(1, NORTH).apply(state)
	assert_eq([SOUTH, NORTH].map(state.sight("NLD").level), [Sight.ROUGH, Sight.FULL])
	MoveUnitCommand.new(2, WEST).apply(state)
	assert_eq(state.sight("NLD").level(NORTH), Sight.ROUGH)


func test_allies_share_what_they_see() -> void:
	var state: GameState = _state({WEST: ["infantry"]}, {EAST: _infantry(3)})
	state.set_controller(NORTH, "FRA")
	state.add_unit("FRA", NORTH)
	assert_false(state.sight("NLD").sees(5))
	assert_eq(state.sight("NLD").level(EAST), Sight.NONE)
	state.declare_war("FRA", "BEL")
	assert_true(state.allied("NLD", "FRA"))
	assert_true(state.sight("NLD").sees(5))
	assert_eq(state.sight("NLD").size(EAST), 5)


## Two games that differ only in what the Netherlands can't see.
func _twins(dutch: Dictionary, belgian: Dictionary, others: Dictionary) -> Array:
	return [_state(dutch, belgian), _state(dutch, others)]


func test_hidden_divisions_change_nothing_in_the_odds() -> void:
	var seen: Array = []
	for state: GameState in _twins({WEST: _infantry(4)}, {SOUTH: _infantry(3), EAST: _infantry(1)}, {SOUTH: ["armour", "armour", "armour", "artillery", "anti_tank"], EAST: ["armour", "armour"]}):
		state.assign_army("NLD", [1, 2, 3, 4], AssignArmyCommand.NEW_ARMY)
		state.set_front(1, "BEL")
		state.set_plan(1, [SOUTH, EAST])
		var plan: Dictionary = Odds.of_plan(state, 1)
		assert_eq(plan[EAST]["odds"], "unknown")
		assert_true(plan[SOUTH]["estimate"])
		seen.append([Odds.choices(state, [1, 2]), plan, Odds.battle_ahead(state, 1)])
	assert_eq(seen[0], seen[1])


func test_odds_are_an_estimate_until_the_battle_starts() -> void:
	var state: GameState = _state({WEST: _infantry(3)}, {SOUTH: ["infantry"]})
	assert_eq(Odds.choices(state, [1, 2, 3])[SOUTH]["defenders"].size(), 2)
	for id: int in [1, 2, 3]:
		MoveUnitCommand.new(id, SOUTH).apply(state)
	assert_true(Odds.at(state, SOUTH, "NLD")["estimate"])
	while not state.battle_at(SOUTH):
		state.tick()
	assert_false(Odds.at(state, SOUTH, "NLD")["estimate"])
	assert_eq(Odds.at(state, SOUTH, "NLD")["defenders"], {4: 0})


func test_an_empty_province_next_door_is_known_to_be_undefended() -> void:
	var state: GameState = _state({WEST: _infantry(1)})
	assert_eq(Odds.choices(state, [1])[SOUTH]["odds"], "open")


func test_a_battle_of_others_is_not_given_away() -> void:
	var state: GameState = _state({}, {EAST: _infantry(2)})
	state.set_controller(NORTH, "FRA")
	state.declare_war("FRA", "NLD")
	state.declare_war("FRA", "BEL")
	state.add_unit("FRA", NORTH)
	MoveUnitCommand.new(3, EAST).apply(state)
	while not state.battle_at(EAST):
		state.tick()
	assert_eq(Odds.at(state, EAST, "NLD"), {})
	assert_false(Odds.at(state, EAST, "BEL").is_empty())


## Both games must give the same orders for the Dutch divisions, until a battle shows the difference.
func test_hidden_divisions_change_nothing_in_a_plan() -> void:
	var orders: Array = []
	for men: int in [3, 4, 6]:  # too weak, waiting for the guns, strong enough
		orders.clear()
		for state: GameState in _twins({WEST: _infantry(men) + ["artillery", "artillery"]}, {SOUTH: _infantry(3), EAST: _infantry(1)}, {SOUTH: ["armour", "anti_tank", "artillery", "armour"], EAST: _infantry(9)}):
			state.assign_army("NLD", range(1, men + 3), AssignArmyCommand.NEW_ARMY)
			state.set_front(1, "BEL")
			state.set_plan(1, [SOUTH])
			state.run_plan(1, true)
			orders.append([Odds.of_plan(state, 1), state.armies, range(1, men + 3).map(func(id: int) -> Dictionary: return state.units[id])])
		assert_eq(orders[0], orders[1])


func test_hidden_divisions_change_nothing_in_what_the_ai_does() -> void:
	var orders: Array = []
	var dutch: Array = _infantry(4) + ["anti_tank", "artillery"]
	for state: GameState in _twins({WEST: dutch}, {SOUTH: _infantry(6), NORTH: _infantry(1), EAST: []}, {SOUTH: _many("armour", 5) + _many("artillery", 4), NORTH: ["armour", "armour"], EAST: _infantry(4)}):
		state.capitals["NLD"] = WEST
		state._provinces.get_province(WEST)["factory"] = true
		state.set_owner(SOUTH, "NLD")  # to be taken back
		state.stockpiles["NLD"] = {"manpower": 1000.0, "steel": 1000.0, "oil": 1000.0}
		Ai.run(state)
		orders.append([state.queue(WEST), range(1, 7).map(func(id: int) -> Dictionary: return state.units[id])])
	assert_eq(orders[0], orders[1])


## An estimate stays at full strength, so a plan would wait for ever for shells it doesn't see the effect of.
func test_a_plan_that_waits_for_its_guns_attacks_in_the_end() -> void:
	var state: GameState = _state({WEST: _infantry(4) + ["artillery"]}, {SOUTH: _infantry(5)})
	state.assign_army("NLD", range(1, 6), AssignArmyCommand.NEW_ARMY)
	state.set_front(1, "BEL")
	state.set_plan(1, [SOUTH])
	assert_ne(Odds.of_plan(state, 1)[SOUTH]["odds"], "good")
	state.run_plan(1, true)
	assert_true(state.armies[1]["attacking"], "it waits for the guns")
	for i: int in 24 * 10:
		if not state.battle_at(SOUTH):
			state.tick()
	assert_true(state.battle_at(SOUTH))


func _many(unit_type: String, number: int) -> Array:
	return _infantry(number).map(func(_t: String) -> String: return unit_type)


func test_a_save_sees_the_same() -> void:
	var state: GameState = _state({WEST: _infantry(2)}, {SOUTH: _infantry(3), EAST: _infantry(1)})
	MoveUnitCommand.new(1, SOUTH).apply(state)
	while not state.battle_at(SOUTH):
		state.tick()
	var loaded: GameState = GameState.from_json(state.to_json(), state._provinces)
	for country: String in ["NLD", "BEL"]:
		for province: int in [WEST, NORTH, SOUTH, EAST]:
			assert_eq(loaded.sight(country).divisions(province), state.sight(country).divisions(province))


func test_an_order_right_after_loading_does_the_same() -> void:
	var state: GameState = _state({WEST: _infantry(4) + ["artillery"]}, {SOUTH: _infantry(2)})
	MoveUnitCommand.new(5, SOUTH).apply(state)
	for i: int in 24:
		state.tick()
	var loaded: GameState = GameState.from_json(state.to_json(), state._provinces)
	for game: GameState in [state, loaded]:
		assert_true(game.sight("NLD").sees(6))
		game.assign_army("NLD", range(1, 6), AssignArmyCommand.NEW_ARMY)
		game.set_front(1, "BEL")
		game.set_plan(1, [SOUTH])
		game.run_plan(1, true)
	assert_eq(loaded.to_json(), state.to_json())
	assert_false(state.units[1]["route"].is_empty(), "it attacks at once")
	var old: Dictionary = JSON.parse_string(state.to_json())
	for unit: Dictionary in old["units"].values():
		unit.erase("fired_at")
	assert_eq(GameState.from_dict(old, state._provinces).units[5]["fired_at"], 0)


## Whatever happens in a game, what was worked out once must equal what would be worked out now.
func test_sight_is_never_out_of_date() -> void:
	var state: GameState = _state({WEST: _infantry(4) + ["artillery"]}, {SOUTH: _infantry(2) + ["artillery"], EAST: _infantry(3)})
	state.capitals["NLD"] = WEST
	state.ai_enabled = true
	MoveUnitCommand.new(1, SOUTH).apply(state)
	MoveUnitCommand.new(2, SOUTH).apply(state)
	var stale: Array = []
	for i: int in 24 * 15:
		if i == 40:
			RetreatCommand.new("NLD", SOUTH).apply(state)
		if i == 60:
			MoveUnitCommand.new(5, SOUTH).apply(state)
		state.tick()
		for country: String in ["NLD", "BEL"]:
			var fresh := Sight.new(state, [country])
			for province: int in [WEST, NORTH, SOUTH, EAST]:
				if state.sight(country).divisions(province) != fresh.divisions(province) or state.sight(country).level(province) != fresh.level(province):
					stale.append([i, country, province])
	assert_eq(stale, [])
