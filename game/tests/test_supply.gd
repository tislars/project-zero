extends GutTest
## Divisions that are cut off from their capital and factories get weaker (ADR-046).

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4


## Dutch West (the capital) and East, with Belgian North and South between them.
func _state() -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL", "FRA"] as Array[String], 1)
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	state.fog = false
	for province: int in [NORTH, SOUTH]:
		_give(state, province, "BEL")
	state.capitals["NLD"] = WEST
	state.capitals["BEL"] = NORTH
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	return state


func _give(state: GameState, province: int, country: String) -> void:
	state.set_owner(province, country)
	state.set_controller(province, country)


func _run(state: GameState, hours: int) -> Array[Dictionary]:
	var seen: Array[Dictionary] = []
	for i: int in hours:
		seen.append_array(state.tick())
	return seen


func test_supply_comes_over_own_ground_from_the_capital() -> void:
	var state: GameState = _state()
	assert_true(state.is_supplied("NLD", WEST))
	assert_false(state.is_supplied("NLD", EAST))
	state.set_controller(SOUTH, "NLD")
	assert_true(state.is_supplied("NLD", EAST), "over South")
	state.set_controller(SOUTH, "BEL")
	assert_false(state.is_supplied("NLD", EAST), "the enemy took South back")


func test_a_factory_supplies_until_the_enemy_holds_it() -> void:
	var state: GameState = _state()
	state._provinces.get_province(EAST)["factory"] = true
	assert_true(state.is_supplied("NLD", EAST))
	state.set_controller(EAST, "BEL")
	assert_true(state.is_supplied("BEL", EAST), "over their own ground")
	state.set_controller(NORTH, "NLD")
	assert_false(state.is_supplied("BEL", EAST), "not from a factory they took")


func test_a_loose_part_of_a_country_has_a_source_at_the_start() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for id: int in provinces.ids():
		if not tags.has(provinces.get_province(id)["country_1939"]):
			tags.append(provinces.get_province(id)["country_1939"])
	var state := GameState.create(provinces, tags)
	assert_eq(state.province_ids().filter(func(p: int) -> bool: return not state.is_supplied(state.owner_of(p), p)), [])


func test_allies_supply_each_other() -> void:
	var state: GameState = _state()
	_give(state, SOUTH, "FRA")
	assert_false(state.is_supplied("NLD", EAST))
	DeclareWarCommand.new("FRA", "BEL").apply(state)
	assert_true(state.is_supplied("NLD", EAST), "over the ground of an ally")
	state.capitals["FRA"] = SOUTH
	state.set_controller(WEST, "BEL")
	assert_true(state.is_supplied("NLD", EAST), "and from its capital")


func test_a_country_without_a_capital_on_the_map_is_always_supplied() -> void:
	var state: GameState = _state()
	state.capitals.erase("NLD")
	assert_true(state.is_supplied("NLD", EAST))


func test_a_division_that_is_cut_off_stops_recovering_and_then_gets_weaker() -> void:
	var state: GameState = _state()
	var id: int = state.add_unit("NLD", EAST)
	state.units[id]["strength"] = 80.0
	_run(state, GameState.SUPPLIES_LAST - 1)
	assert_almost_eq(state.units[id]["strength"], 80.0 + (GameState.SUPPLIES_LAST - 1) * GameState.RECOVERY_PER_HOUR, 0.001, "it lives on what it has")
	assert_eq(state.supply_effect(id), 1.0)
	var before: float = state.units[id]["strength"]
	_run(state, 1 + 48)
	assert_almost_eq(state.units[id]["strength"], before - 49 * GameState.CUT_OFF_LOSS / 24.0, 0.001)
	assert_almost_eq(state.supply_effect(id), 1.0 - 2 * GameState.CUT_OFF_ATTACK, 0.0001)


func test_a_division_that_is_cut_off_never_disappears_by_itself() -> void:
	var state: GameState = _state()
	var ids: Array[int] = [state.add_unit("NLD", EAST), state.add_unit("NLD", EAST)]
	state.units[ids[1]]["strength"] = 10.0
	_run(state, 24 * 60)
	assert_almost_eq(state.units[ids[0]]["strength"], GameState.CUT_OFF_STRENGTH, 0.001)
	assert_almost_eq(state.units[ids[1]]["strength"], 10.0 + (GameState.SUPPLIES_LAST - 1) * GameState.RECOVERY_PER_HOUR, 0.001, "weaker already")
	assert_eq(state.supply_effect(ids[0]), GameState.LEAST_ATTACK)


func test_contact_makes_up_for_it() -> void:
	var state: GameState = _state()
	var id: int = state.add_unit("NLD", EAST)
	_run(state, 24 * 5)
	var before: float = state.units[id]["strength"]
	state.set_controller(SOUTH, "NLD")
	_run(state, 1)
	assert_eq(state.supply_effect(id), 1.0)
	assert_gt(state.units[id]["strength"], before)


func test_a_weaker_attack_does_less_damage_and_the_odds_know() -> void:
	var state: GameState = _state()
	var own: int = state.add_unit("NLD", EAST)
	var enemy: int = state.add_unit("BEL", SOUTH)
	var strengths: Dictionary = {own: 100.0, enemy: 100.0}
	var full: Dictionary = state.battle_damage(SOUTH, [own], [enemy], strengths)
	var expected: Dictionary = Odds.forecast(state, SOUTH, {own: 0}, {enemy: 0})
	assert_eq(expected["supply"], 1.0)
	state.units[own]["cut_off"] = GameState.SUPPLIES_LAST + 4 * 24
	var weak: Dictionary = state.battle_damage(SOUTH, [own], [enemy], strengths)
	assert_almost_eq(weak[enemy], full[enemy] * state.supply_effect(own), 0.0001)
	assert_eq(weak[own], full[own])
	var worse: Dictionary = Odds.forecast(state, SOUTH, {own: 0}, {enemy: 0})
	assert_gt(worse["defenders_left"], expected["defenders_left"])
	assert_almost_eq(worse["supply"], state.supply_effect(own), 0.0001)
	state.units[own]["cut_off"] = 0
	state.units[enemy]["cut_off"] = GameState.SUPPLIES_LAST + 4 * 24
	var better: Dictionary = Odds.forecast(state, SOUTH, {own: 0}, {enemy: 0})
	assert_gt(better["attackers_left"] + 1.0 - better["defenders_left"], expected["attackers_left"] + 1.0 - expected["defenders_left"])
	assert_almost_eq(better["enemy_supply"], state.supply_effect(enemy), 0.0001)


func test_the_player_hears_once_that_divisions_are_cut_off() -> void:
	var state: GameState = _state()
	state.player = "NLD"
	for i: int in 2:
		state.add_unit("NLD", EAST)
	state.add_unit("BEL", SOUTH)
	var seen: Array[Dictionary] = _run(state, 24 * 5).filter(func(e: Dictionary) -> bool: return e["type"] == "cut_off")
	assert_eq(seen, [{"type": "cut_off", "province": EAST, "divisions": 2, "more": 0}] as Array[Dictionary])
	assert_eq(state.news.filter(func(n: Dictionary) -> bool: return n["type"] == "cut_off"), [{"type": "cut_off", "province": EAST, "divisions": 2, "more": 0, "hour": GameState.CUT_OFF_NEWS}] as Array[Dictionary])


func test_a_whole_army_that_is_cut_off_is_one_piece_of_news() -> void:
	var state: GameState = _state()
	state.player = "NLD"
	_give(state, SOUTH, "NLD")
	state.set_controller(WEST, "BEL")
	state.add_unit("NLD", SOUTH)
	for i: int in 2:
		state.add_unit("NLD", EAST)
	var seen: Array[Dictionary] = _run(state, 24).filter(func(e: Dictionary) -> bool: return e["type"] == "cut_off")
	assert_eq(seen, [{"type": "cut_off", "province": EAST, "divisions": 3, "more": 1}] as Array[Dictionary], "named after the province with the most")
	assert_eq(state.news.filter(func(n: Dictionary) -> bool: return n["type"] == "cut_off").size(), 1)


func test_scouts_on_enemy_ground_are_supplied_from_next_door() -> void:
	var state: GameState = _state()
	state.capitals["BEL"] = SOUTH
	state.set_controller(EAST, "BEL")
	var near: int = state.add_unit("NLD", NORTH, "armoured_car")
	var far: int = state.add_unit("NLD", EAST, "armoured_car")
	_run(state, 1)
	assert_eq([state.units[near]["cut_off"], state.units[far]["cut_off"]], [0, 1])


func test_supply_survives_a_save() -> void:
	var state: GameState = _state()
	var id: int = state.add_unit("NLD", EAST)
	_run(state, 60)
	var data: Dictionary = JSON.parse_string(state.to_json())
	var loaded: GameState = GameState.from_dict(data.duplicate(true), state._provinces)
	assert_eq(loaded.units[id]["cut_off"], 60)
	data["units"][str(id)].erase("cut_off")
	assert_eq(GameState.from_dict(data, state._provinces).units[id]["cut_off"], 0, "an older save")
