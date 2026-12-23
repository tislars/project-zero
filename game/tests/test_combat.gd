extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const LEG_HOURS := 61  # West to South is 100.5 km; infantry does 40 km a day


## NLD at war with BEL; BEL holds South with the given divisions, NLD stands in West with its own.
func _battle(attackers: Array, defenders: Array, p_seed: int = 1) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String], p_seed)
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	state.set_owner(SOUTH, "BEL")
	state.set_controller(SOUTH, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	for unit_type: String in attackers:
		SpawnUnitCommand.new("NLD", WEST, unit_type).apply(state)
	for unit_type: String in defenders:
		SpawnUnitCommand.new("BEL", SOUTH, unit_type).apply(state)
	for id: int in range(1, attackers.size() + 1):
		assert_true(MoveUnitCommand.new(id, SOUTH).apply(state))
	return state


func _tick_until(state: GameState, done: Callable, limit: int = 24 * 10) -> Array[Dictionary]:
	var seen: Array[Dictionary] = []
	for i: int in limit:
		seen.append_array(state.tick())
		if done.call():
			break
	return seen


func _types(events: Array[Dictionary], type: String) -> Array:
	return events.filter(func(e: Dictionary) -> bool: return e["type"] == type)


func test_an_attacker_stops_at_the_border_and_a_battle_starts() -> void:
	var state: GameState = _battle(["infantry"], ["infantry"])
	var seen: Array[Dictionary] = _tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	assert_true(state.battle_at(SOUTH))
	assert_eq(_types(seen, "battle_started"), [{"type": "battle_started", "province": SOUTH}])
	assert_eq(state.units[1]["province"], WEST, "it hasn't entered")
	assert_eq(state.leg_fraction(1), 0.5, "it stands at the border, halfway in this fixture")
	assert_eq(state.leg_fraction(1, 0.9), 0.5, "also between two ticks")
	assert_true(state.in_battle(1))
	assert_true(state.in_battle(2))


func test_first_hour_of_battle_follows_the_formula() -> void:
	var state: GameState = _battle(["infantry"], ["infantry"])
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	var before_a: float = state.units[1]["strength"]
	var before_d: float = state.units[2]["strength"]
	state.tick()
	var lost_a: float = before_a - state.units[1]["strength"]
	var lost_d: float = before_d - state.units[2]["strength"]
	assert_between(lost_d, 3.2 * 0.8 * 0.99, 3.2 * 1.2, "4 × 4 ÷ (4 × 1.25), random 0.8–1.2")
	assert_between(lost_a, 4.0 * 0.8 * 0.99, 4.0 * 1.2, "4 × 4 ÷ 4")


func test_one_infantry_division_cannot_take_a_dug_in_one() -> void:
	for p_seed: int in range(1, 6):
		var state: GameState = _battle(["infantry"], ["infantry"], p_seed)
		_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
		var start: int = state.hour
		var seen: Array[Dictionary] = _tick_until(state, func() -> bool: return not state.battle_at(SOUTH))
		assert_false(state.units.has(1), "seed %d: the attacker is destroyed" % p_seed)
		assert_true(state.units.has(2), "seed %d: the defender holds" % p_seed)
		assert_between(state.hour - start, 24, 72, "seed %d: 1–3 days" % p_seed)
		assert_eq(_types(seen, "unit_destroyed"), [{"type": "unit_destroyed", "unit": 1}])
		var ended: Array = _types(seen, "battle_ended")
		assert_eq(ended.size(), 1)
		assert_false(ended[0]["won"], "seed %d: the attack failed" % p_seed)
		assert_almost_eq(ended[0]["losses"]["NLD"], 100.0, 0.001, "seed %d: a whole division" % p_seed)
		assert_almost_eq(ended[0]["losses"]["BEL"], 100.0 - state.units[2]["strength"], 0.2, "seed %d: it has recovered for an hour" % p_seed)


func test_two_armour_divisions_break_through_and_move_in() -> void:
	var state: GameState = _battle(["armour", "armour"], ["infantry"])
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	var start: int = state.hour
	_tick_until(state, func() -> bool: return not state.battle_at(SOUTH))
	assert_false(state.units.has(3))
	assert_between(state.hour - start, 6, 14, "about 9 hours")
	assert_eq(state.controller_of(SOUTH), "BEL", "won, but not there yet")
	assert_eq(state.unit_leg(1), {"from": WEST, "to": SOUTH, "fraction": 0.5}, "it marches on from the border")
	var rest: int = state.eta_hours(1)
	assert_between(rest, 19, 21, "the other half of the leg at 60 km a day")
	for i: int in rest:
		assert_eq(state.controller_of(SOUTH), "BEL")
		state.tick()
	assert_eq(state.controller_of(SOUTH), "NLD")
	assert_eq(state.units[1]["province"], SOUTH)
	assert_eq(state.units[2]["province"], SOUTH)


func test_the_border_lies_where_the_map_says() -> void:
	var state: GameState = _battle(["infantry"], ["infantry"])
	state._provinces.get_province(WEST)["borders"] = [0.5, 0.2]
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	assert_almost_eq(state.leg_fraction(1), 0.2, 0.001)
	assert_eq(state.hour, ceili(state.distance_km(WEST, SOUTH) * 0.2 / (40.0 / 24.0)))


func test_new_defenders_stop_the_winner_where_it_is() -> void:
	var state: GameState = _battle(["armour", "armour"], ["infantry"])
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	_tick_until(state, func() -> bool: return not state.battle_at(SOUTH))
	for i: int in 5:
		state.tick()
	var there: float = state.units[1]["progress_km"]
	assert_gt(there, state.border_km(WEST, SOUTH), "past the border")
	SpawnUnitCommand.new("BEL", SOUTH).apply(state)
	state.tick()
	assert_true(state.attacking(1))
	assert_eq(state.units[1]["progress_km"], there)
	MoveUnitCommand.new(1, WEST).apply(state)
	assert_eq(state.units[1]["progress_km"], -there, "it walks back only what it walked")


## Before ADR-030 an attacker fought at the far end of its leg, and saves hold it there.
func test_a_battle_of_an_older_save_goes_on() -> void:
	var state: GameState = _battle(["armour", "armour"], ["infantry"])
	for id: int in [1, 2]:
		state.units[id]["progress_km"] = state.distance_km(WEST, SOUTH)
	state = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_true(state.battle_at(SOUTH))
	assert_eq(state.leg_fraction(1), 1.0)
	_tick_until(state, func() -> bool: return not state.battle_at(SOUTH))
	assert_false(state.units.has(3))
	state.tick()
	assert_eq(state.controller_of(SOUTH), "NLD", "it was there already")


func test_no_recovery_in_battle() -> void:
	var state: GameState = _battle(["infantry"], ["infantry", "infantry", "infantry"])
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	state.units[2]["strength"] = 50.0
	state.tick()
	assert_lt(state.units[2]["strength"], 50.0, "a defender in battle doesn't recover")


func test_a_new_order_breaks_off_and_walks_back() -> void:
	var state: GameState = _battle(["infantry"], ["infantry"])
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	state.tick()
	assert_true(MoveUnitCommand.new(1, WEST).apply(state))
	assert_false(state.in_battle(1))
	assert_false(state.battle_at(SOUTH))
	assert_eq(state.unit_leg(1), {"from": WEST, "to": SOUTH, "fraction": 0.5}, "it turns round where it fought")
	assert_between(state.eta_hours(1), LEG_HOURS / 2, LEG_HOURS / 2 + 1, "it walks back only what it walked")
	_tick_until(state, func() -> bool: return state.eta_hours(1) == 0)
	assert_eq(state.units[1]["province"], WEST)
	assert_eq(state.units[1]["progress_km"], 0.0)


func test_breaking_off_to_elsewhere_first_walks_back() -> void:
	var state: GameState = _battle(["infantry"], ["infantry"])
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	assert_true(MoveUnitCommand.new(1, NORTH).apply(state))
	assert_eq(state.units[1]["route"], [NORTH])
	assert_gt(float(state.eta_hours(1)), state.route_hours("infantry", [WEST, NORTH]), "back to West first, then on to North")


func test_battles_are_deterministic_and_survive_a_save() -> void:
	var a: GameState = _battle(["infantry", "armour"], ["infantry", "infantry"], 7)
	var b: GameState = _battle(["infantry", "armour"], ["infantry", "infantry"], 7)
	for i: int in LEG_HOURS + 5:
		a.tick()
		b.tick()
	assert_eq(a.to_json(), b.to_json())
	var loaded: GameState = GameState.from_json(a.to_json(), ProvinceIndex.load_from(FIXTURE))
	for i: int in 60:
		a.tick()
		loaded.tick()
	assert_eq(loaded.to_json(), a.to_json())


func test_a_different_seed_gives_a_different_battle() -> void:
	var a: GameState = _battle(["infantry"], ["infantry"], 1)
	var b: GameState = _battle(["infantry"], ["infantry"], 2)
	for i: int in LEG_HOURS + 5:
		a.tick()
		b.tick()
	assert_ne(a.units[2]["strength"], b.units[2]["strength"])


func test_a_defender_in_battle_can_be_ordered_away() -> void:
	var state: GameState = _battle(["infantry"], ["infantry"])
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	assert_true(MoveUnitCommand.new(2, EAST).apply(state))
	assert_eq(state.units[2]["route"], [EAST])
	assert_eq(state.units[2]["progress_km"], 0.0, "a defender stands in its province; nothing to walk back")


func test_a_unit_that_dies_in_one_battle_is_left_out_of_the_next() -> void:
	# West attacks South while four armour divisions attack West: the West unit fights in two battles.
	var state: GameState = _battle(["infantry"], ["infantry"])
	state.set_owner(EAST, "BEL")
	state.set_controller(EAST, "BEL")
	state.set_controller(NORTH, "BEL")
	for i: int in 4:
		SpawnUnitCommand.new("BEL", NORTH, "armour").apply(state)
		assert_true(MoveUnitCommand.new(state.next_unit_id - 1, WEST).apply(state))
	# Both sides at their borders, so the battles start in the same hour.
	state.units[1]["progress_km"] = 100.4
	for id: int in range(3, 7):
		state.units[id]["progress_km"] = 127.9
	state.tick()
	assert_true(state.battle_at(SOUTH) and state.battle_at(WEST), "the West unit attacks and defends")
	for i: int in 24 * 6:
		state.tick()
	assert_false(state.units.has(1), "the West unit is destroyed")
	assert_false(state._ticking, "every tick finished")


func test_battle_provinces_lists_the_provinces_under_attack() -> void:
	var state: GameState = _battle(["infantry"], ["infantry"])
	assert_eq(state.battle_provinces(), [] as Array[int])
	_tick_until(state, func() -> bool: return state.battle_at(SOUTH))
	assert_eq(state.battle_provinces(), [SOUTH] as Array[int])
	assert_true(state.attacking(1))
	assert_false(state.attacking(2), "the defender is in battle but not attacking")


## A battle for a South of the given terrain; true when the attackers take it.
func _wins(terrain: String, attackers: Array, defenders: Array, p_seed: int) -> bool:
	var state: GameState = _battle(attackers, defenders, p_seed)
	state._provinces.get_province(SOUTH)["terrain"] = terrain
	_tick_until(state, func() -> bool: return state.controller_of(SOUTH) == "NLD", 24 * 30)
	return state.controller_of(SOUTH) == "NLD"


func test_the_same_attack_wins_on_plains_and_fails_in_mountains() -> void:
	for p_seed: int in range(1, 6):
		var three: Array = ["infantry", "infantry", "infantry"]
		assert_true(_wins("plains", three, ["infantry", "infantry"], p_seed), "seed %d" % p_seed)
		assert_false(_wins("mountains", three, ["infantry", "infantry"], p_seed), "seed %d" % p_seed)


func test_rough_terrain_weakens_every_attacker_and_armour_most() -> void:
	var state: GameState = _battle(["infantry", "armour"], [])
	var unknown: Dictionary = state.opposition([])
	var armour: float = state.attack_power(2, SOUTH, unknown)
	assert_eq(state.attack_power(1, SOUTH, unknown), 4.0, "a province without terrain counts as plains")
	for terrain: String in ["forest", "hills", "mountains", "city"]:
		state._provinces.get_province(SOUTH)["terrain"] = terrain
		assert_lt(state.attack_power(1, SOUTH, unknown), 4.0, terrain)
		assert_lt(state.attack_power(2, SOUTH, unknown) / armour, state.attack_power(1, SOUTH, unknown) / 4.0, terrain)
