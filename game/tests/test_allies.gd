extends GutTest
## Allied ground and battles of several countries (ADR-037).

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4


## British West, French North and South, German East: West has no border with East. Britain and France are at war with
## Germany.
func _state() -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["GBR", "FRA", "DEU", "ITA"] as Array[String], 1)
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	for pair: Array in [[WEST, "GBR"], [NORTH, "FRA"], [SOUTH, "FRA"], [EAST, "DEU"]]:
		_give(state, pair[0], pair[1])
	DeclareWarCommand.new("GBR", "DEU").apply(state)
	DeclareWarCommand.new("FRA", "DEU").apply(state)
	return state


func _give(state: GameState, province: int, country: String) -> void:
	state.set_owner(province, country)
	state.set_controller(province, country)


func _run(state: GameState, hours: int) -> Array[Dictionary]:
	var seen: Array[Dictionary] = []
	for i: int in hours:
		seen.append_array(state.tick())
	return seen


## A division at the border of a province, about to attack it from this one.
func _attacker(state: GameState, country: String, from: int, to: int, type: String = "infantry") -> int:
	var id: int = state.add_unit(country, from, type)
	state.set_route(id, PackedInt32Array([from, to]))
	state.units[id]["progress_km"] = state.border_km(from, to)
	state._update_battles()
	return id


func _army(state: GameState, count: int, stretch: Array = [SOUTH]) -> bool:
	var ids: Array = range(count).map(func(_i: int) -> int: return state.add_unit("GBR", WEST))
	AssignArmyCommand.new("GBR", ids).apply(state)
	return SetFrontCommand.new("GBR", state.army_of(ids[0]), "DEU", stretch).apply(state)


func test_allies_share_an_enemy_and_are_at_peace() -> void:
	var state: GameState = _state()
	assert_true(state.allied("GBR", "FRA"))
	assert_true(state.allied("FRA", "GBR"))
	assert_false(state.allied("GBR", "GBR"))
	assert_false(state.allied("GBR", "DEU"))
	assert_false(state.allied("GBR", "ITA"))
	assert_eq(["GBR", "FRA", "DEU", "ITA"].map(state.has_allies), [true, true, false, false])
	DeclareWarCommand.new("GBR", "FRA").apply(state)
	assert_false(state.allied("GBR", "FRA"))


func test_allies_survive_a_save() -> void:
	assert_true(GameState.from_json(_state().to_json(), ProvinceIndex.load_from(FIXTURE)).allied("GBR", "FRA"))


func test_a_division_crosses_allied_ground_and_leaves_it_alone() -> void:
	var state: GameState = _state()
	var unit: int = state.add_unit("GBR", WEST)
	assert_true(MoveUnitCommand.new(unit, EAST).apply(state))
	assert_eq(state.units[unit]["route"], [SOUTH, EAST])
	_run(state, 70)
	assert_eq(state.units[unit]["province"], SOUTH)
	assert_eq(state.controller_of(SOUTH), "FRA")
	_run(state, 70)
	assert_eq(state.controller_of(EAST), "GBR")
	assert_eq(state.owner_of(SOUTH), "FRA")


func test_neutral_ground_stays_closed() -> void:
	var state: GameState = _state()
	_give(state, NORTH, "ITA")
	assert_false(MoveUnitCommand.new(state.add_unit("GBR", WEST), NORTH).apply(state))


func test_ground_taken_back_goes_to_the_ally_it_belongs_to() -> void:
	var state: GameState = _state()
	state.set_controller(SOUTH, "DEU")
	var unit: int = state.add_unit("GBR", WEST)
	MoveUnitCommand.new(unit, SOUTH).apply(state)
	_run(state, 70)
	assert_eq(state.units[unit]["province"], SOUTH)
	assert_eq(state.controller_of(SOUTH), "FRA")


func test_enemy_ground_is_held_by_the_ally_that_enters_first() -> void:
	var state: GameState = _state()
	var french: int = _attacker(state, "FRA", NORTH, EAST)
	_attacker(state, "GBR", SOUTH, EAST)
	_run(state, 70)
	assert_eq(state.controller_of(EAST), "GBR")
	assert_eq(state.units[french]["province"], EAST)


func test_a_division_recovers_on_allied_ground() -> void:
	var state: GameState = _state()
	var unit: int = state.add_unit("GBR", SOUTH)
	state.units[unit]["strength"] = 50.0
	_run(state, 6)
	assert_almost_eq(state.units[unit]["strength"], 51.0, 0.001)


func test_divisions_walk_home_when_the_shared_war_ends() -> void:
	var state: GameState = _state()
	state.capitals["DEU"] = EAST
	var guest: int = state.add_unit("GBR", SOUTH)
	state.set_controller(EAST, "FRA")
	assert_true(state.is_defeated("DEU"))
	assert_false(state.allied("GBR", "FRA"))
	assert_eq(state.units[guest]["route"], [WEST])


func test_divisions_hold_the_ground_of_an_ally_that_capitulates() -> void:
	var state: GameState = _state()
	state.capitals["FRA"] = NORTH
	var guest: int = state.add_unit("GBR", SOUTH)
	var gun: int = state.add_unit("GBR", SOUTH, "artillery")
	state.set_controller(NORTH, "DEU")
	assert_true(state.is_defeated("FRA"))
	assert_eq(state.controller_of(SOUTH), "GBR")
	assert_eq(state.owner_of(SOUTH), "DEU")
	assert_true(state.is_idle(guest))
	assert_true(state.is_idle(gun))


func test_enemy_scouts_do_not_stop_an_ally_from_holding_the_ground() -> void:
	var state: GameState = _state()
	state.capitals["FRA"] = NORTH
	var guest: int = state.add_unit("GBR", SOUTH)
	var car: int = state.add_unit("DEU", SOUTH, "armoured_car")
	state.units[car]["back_from"] = EAST
	assert_true(state.scouting(car))
	state.set_controller(NORTH, "DEU")
	assert_true(state.is_defeated("FRA"))
	assert_eq(state.controller_of(SOUTH), "GBR")
	assert_true(state.scouting(car))
	assert_true(state.is_idle(guest))


func test_artillery_alone_goes_home_when_the_ally_capitulates() -> void:
	var state: GameState = _state()
	state.capitals["FRA"] = NORTH
	var gun: int = state.add_unit("GBR", SOUTH, "artillery")
	state.set_controller(NORTH, "DEU")
	assert_eq(state.controller_of(SOUTH), "DEU")
	assert_eq(state.units[gun]["route"], [WEST])


func test_no_war_on_an_ally_with_divisions_on_its_ground() -> void:
	var state: GameState = _state()
	var guest: int = state.add_unit("GBR", SOUTH)
	assert_false(DeclareWarCommand.new("GBR", "FRA").apply(state))
	assert_false(DeclareWarCommand.new("FRA", "GBR").apply(state))
	state.units[guest]["province"] = WEST
	assert_true(DeclareWarCommand.new("GBR", "FRA").apply(state))


func test_artillery_shells_from_allied_ground_and_never_shells_an_ally() -> void:
	var state: GameState = _state()
	var gun: int = state.add_unit("GBR", WEST, "artillery")
	assert_true(MoveUnitCommand.new(gun, SOUTH).apply(state), "an ordinary march")
	assert_eq(state.units[gun]["shelling"], 0)
	_run(state, 100)
	assert_eq(state.units[gun]["province"], SOUTH)
	var target: int = state.add_unit("DEU", EAST)
	assert_true(MoveUnitCommand.new(gun, EAST).apply(state))
	assert_eq(state.shells(gun), EAST)
	_run(state, 1)
	assert_lt(state.units[target]["strength"], 100.0)


func test_two_countries_attack_together() -> void:
	var state: GameState = _state()
	var french: int = _attacker(state, "FRA", SOUTH, EAST)
	var british: int = _attacker(state, "GBR", SOUTH, EAST)
	state.add_unit("DEU", EAST)
	state._update_battles()
	assert_eq(state.battle(EAST)["countries"], ["FRA", "GBR"])
	var odds: Dictionary = Odds.at(state, EAST, "GBR")
	assert_eq(odds["attackers"].keys(), [french, british])
	var seen: Array[Dictionary] = _run(state, 24 * 5)
	var ended: Array = seen.filter(func(e: Dictionary) -> bool: return e["type"] == "battle_ended")
	assert_eq(ended.size(), 1)
	assert_true(ended[0]["won"])
	assert_eq(ended[0]["attackers"], ["FRA", "GBR"])
	assert_almost_eq(ended[0]["losses"]["FRA"], ended[0]["losses"]["GBR"], 0.001)
	assert_almost_eq(ended[0]["losses"]["DEU"], 100.0, 0.001)


func test_every_country_in_a_battle_hits_only_its_enemies() -> void:
	# Italy fights only France; Britain and France both attack where a German and an Italian division stand.
	var state: GameState = _state()
	DeclareWarCommand.new("FRA", "ITA").apply(state)
	var british: int = _attacker(state, "GBR", SOUTH, EAST)
	var french: int = _attacker(state, "FRA", SOUTH, EAST)
	var german: int = state.add_unit("DEU", EAST)
	var italian: int = state.add_unit("ITA", EAST)
	state._update_battles()
	assert_eq(state.battle(EAST)["defenders"], [german, italian], "also those the first attacker doesn't fight")
	var strengths: Dictionary = {british: 100.0, french: 100.0, german: 100.0, italian: 100.0}
	var damage: Dictionary = state.battle_damage(EAST, [british, french], [german, italian], strengths)
	var hit: float = state.battle_damage(EAST, [french], [german], strengths)[german]
	var back: float = state.battle_damage(EAST, [french], [german], strengths)[french]
	assert_almost_eq(damage[german], hit * 1.5, 0.001, "all of the British, half of the French")
	assert_almost_eq(damage[italian], hit * 0.5, 0.001)
	assert_almost_eq(damage[british], back * 0.5, 0.001, "half of the Germans")
	assert_almost_eq(damage[french], back * 1.5, 0.001)
	assert_eq(state.opponents(british), [german])
	_run(state, 1)
	assert_eq(state.battle(EAST)["losses"].size(), 4)


func test_guns_of_an_ally_support_the_attack() -> void:
	var state: GameState = _state()
	_attacker(state, "FRA", SOUTH, EAST)
	var gun: int = state.add_unit("GBR", NORTH, "artillery")
	var target: int = state.add_unit("DEU", EAST)
	state.units[target]["strength"] = 60.0
	assert_true(MoveUnitCommand.new(gun, EAST).apply(state))
	assert_eq(Odds.at(state, EAST, "FRA")["guns"].keys(), [gun])
	var alone: float = state.battle_damage(EAST, [1], [target], {1: 100.0, target: 60.0}, 1.2)[target]
	_run(state, 1)
	assert_lt(state.units[target]["strength"], 60.0 - alone, "below the limit of shelling alone")


func test_only_your_own_divisions_retreat() -> void:
	var state: GameState = _state()
	state.set_controller(EAST, "FRA")
	_give(state, NORTH, "DEU")
	var british: int = state.add_unit("GBR", EAST)
	var french: int = state.add_unit("FRA", EAST)
	_attacker(state, "DEU", NORTH, EAST)
	assert_eq(state.battle(EAST)["defenders"], [british, french])
	assert_true(RetreatCommand.new("GBR", EAST).apply(state))
	assert_eq(state.units[british]["province"], SOUTH, "allied ground will do")
	assert_eq(state.battle(EAST)["defenders"], [french])
	assert_false(state.fights("GBR", EAST))
	assert_true(Odds.defends(state, EAST, "GBR"))


func test_reinforcements_cross_allied_ground() -> void:
	var state: GameState = _state()
	state.set_controller(EAST, "FRA")
	_give(state, NORTH, "DEU")
	state.add_unit("GBR", EAST)
	_attacker(state, "DEU", NORTH, EAST)
	var fresh: int = state.add_unit("GBR", WEST)
	assert_true(ReinforceCommand.new("GBR", EAST).apply(state))
	assert_eq(state.units[fresh]["route"], [SOUTH, EAST])


func test_the_odds_count_allies_already_fighting() -> void:
	var state: GameState = _state()
	var ally: int = _attacker(state, "FRA", SOUTH, EAST)
	state.add_unit("DEU", EAST)
	state._update_battles()
	var mine: int = state.add_unit("GBR", SOUTH)
	assert_eq(Odds.choices(state, [mine])[EAST]["attackers"].keys(), [mine, ally])


func test_an_army_holds_a_stretch_of_an_allys_border_and_attacks_from_it() -> void:
	var state: GameState = _state()
	assert_true(_army(state, 3))
	_run(state, 100)
	for id: int in [1, 2, 3]:
		assert_eq(state.units[id]["province"], SOUTH)
	assert_true(SetPlanCommand.new("GBR", 1, [EAST]).apply(state))
	assert_true(RunPlanCommand.new("GBR", 1, true).apply(state))
	state.add_unit("DEU", EAST)
	_run(state, 24 * 8)
	assert_eq(state.controller_of(EAST), "GBR")
	assert_eq(state.controller_of(SOUTH), "FRA")


func test_the_whole_border_is_only_the_own_one() -> void:
	var state: GameState = _state()
	assert_false(_army(state, 1, []))
	assert_eq(state.armies[1]["front"], "")
	assert_false(SetFrontCommand.new("GBR", 1, "DEU", [WEST]).apply(state), "not next to Germany")
	assert_true(SetFrontCommand.new("GBR", 1, "DEU", [NORTH]).apply(state))
	assert_eq(Fronts.covered(state, state.armies[1]), [NORTH] as Array[int], "nothing the player didn't tap")


func test_a_front_on_allied_ground_ends_with_its_stretch() -> void:
	var state: GameState = _state()
	_army(state, 2)
	state.set_controller(SOUTH, "DEU")
	_run(state, 6)
	assert_eq([state.armies[1]["front"], state.armies[1]["stretch"]], ["DEU", []], "West is a border of its own now")
	_give(state, WEST, "FRA")
	_run(state, 6)
	assert_eq(state.armies[1]["front"], "")


func test_allied_ground_an_army_frees_joins_its_stretch() -> void:
	var state: GameState = _state()
	_give(state, WEST, "FRA")
	state.set_controller(SOUTH, "DEU")
	assert_true(_army(state, 1, [WEST]))
	MoveUnitCommand.new(1, SOUTH).apply(state)
	SetFrontCommand.new("GBR", 1, "DEU", [WEST]).apply(state)
	_run(state, 70)
	assert_eq(state.controller_of(SOUTH), "FRA")
	assert_eq(state.armies[1]["stretch"], [WEST, SOUTH])
	state.set_controller(SOUTH, "DEU")
	assert_eq(Fronts.covered(state, state.armies[1]), [WEST] as Array[int], "it falls back with the French")


func test_a_target_an_ally_took_leaves_the_plan() -> void:
	var state: GameState = _state()
	_army(state, 1)
	SetPlanCommand.new("GBR", 1, [EAST]).apply(state)
	state.set_controller(EAST, "FRA")
	state.update_plan(1)
	assert_eq(state.armies[1]["plan"], [])


func test_the_computer_stays_at_home() -> void:
	var state: GameState = _state()
	state.player = "GBR"
	state.ai_enabled = true
	for i: int in 3:
		state.add_unit("FRA", SOUTH)
	_give(state, NORTH, "GBR")
	state.set_controller(NORTH, "GBR")
	for i: int in 3:
		state.add_unit("DEU", EAST)
	_run(state, 24 * 10)
	for id: int in [1, 2, 3]:
		assert_eq(state.units[id]["province"], SOUTH)
	assert_eq(state.battle_provinces(), [] as Array[int])


func test_a_forecast_keeps_equal_divisions_of_several_countries_apart() -> void:
	# Italy fights only France: the forecast has to follow the hourly rule for each division on its own.
	var state: GameState = _state()
	DeclareWarCommand.new("FRA", "ITA").apply(state)
	var attackers: Dictionary = {}
	for country: String in ["GBR", "GBR", "GBR", "FRA"]:
		attackers[_attacker(state, country, SOUTH, EAST)] = 0
	var defenders: Dictionary = {}
	for country: String in ["DEU", "ITA"]:
		defenders[state.add_unit(country, EAST)] = 0
	var expected: Dictionary = Odds.forecast(state, EAST, attackers, defenders)
	var strengths: Dictionary = {}
	for id: int in state.units:
		strengths[id] = 100.0
	var hours := 0
	while hours < expected["hours"]:
		var alive: Callable = func(id: int) -> bool: return strengths[id] > 0.0
		var there: Array = defenders.keys().filter(alive)
		var fighting: Array = attackers.keys().filter(func(id: int) -> bool: return alive.call(id) and not state._hostile(there, state.units[id]["owner"]).is_empty())
		var damage: Dictionary = state.battle_damage(EAST, fighting, there, strengths)
		for id: int in damage:
			strengths[id] = maxf(0.0, strengths[id] - damage[id])
		hours += 1
	var left: float = attackers.keys().reduce(func(sum: float, id: int) -> float: return sum + strengths[id], 0.0) / 400.0
	assert_almost_eq(expected["attackers_left"], left, 0.0001)
	assert_ne(strengths[attackers.keys()[0]], strengths[attackers.keys()[3]], "a British division fares otherwise than the French one")


## A second British army of this many divisions in North, which is British, with the whole own border as its front.
func _second_army(state: GameState, count: int) -> void:
	_give(state, NORTH, "GBR")
	var ids: Array = range(count).map(func(_i: int) -> int: return state.add_unit("GBR", NORTH))
	AssignArmyCommand.new("GBR", ids).apply(state)
	assert_true(SetFrontCommand.new("GBR", 2, "DEU").apply(state))


func test_armies_on_allied_and_own_ground_attack_together() -> void:
	for armies: int in [1, 2]:
		var state: GameState = _state()
		_army(state, 2)
		_run(state, 100)
		_second_army(state, 2)
		for i: int in 2:
			state.add_unit("DEU", EAST)
		for army: int in [1, 2]:
			assert_true(SetPlanCommand.new("GBR", army, [EAST]).apply(state))
		for army: int in range(1, armies + 1):
			RunPlanCommand.new("GBR", army, true).apply(state)
		assert_eq(Odds.of_plan(state, 1)[EAST]["attackers"].size(), 2 * armies)
		_run(state, 24 * 8)
		assert_eq(state.controller_of(EAST), "GBR" if armies == 2 else "DEU", "%d armies" % armies)


func test_divisions_are_called_in_over_allied_ground_only() -> void:
	var state: GameState = _state()
	var unit: int = state.add_unit("GBR", WEST)
	assert_eq(Fronts.reachable(state, [unit], [SOUTH]), [unit])
	_give(state, SOUTH, "ITA")
	_give(state, NORTH, "ITA")
	assert_eq(Fronts.reachable(state, [unit], [SOUTH]), [])


func test_the_map_and_the_plan_both_count_an_ally_that_fights_at_the_target() -> void:
	var state: GameState = _state()
	_army(state, 1)
	_run(state, 100)
	SetPlanCommand.new("GBR", 1, [EAST]).apply(state)
	state.add_unit("DEU", EAST)
	assert_ne(Odds.of_plan(state, 1)[EAST]["odds"], "good", "alone")
	var allies: Array = range(2).map(func(_i: int) -> int: return _attacker(state, "FRA", SOUTH, EAST))
	assert_eq(Odds.of_plan(state, 1)[EAST]["attackers"].keys(), [1] + allies)
	assert_eq(Odds.of_plan(state, 1)[EAST]["odds"], "good")
	RunPlanCommand.new("GBR", 1, true).apply(state)
	assert_eq(state.units[1]["route"], [EAST], "the plan goes by the same odds")


func test_a_plan_needs_a_base_the_enemy_does_not_hold() -> void:
	# A front against an ally, before the war: North is next to the British West, East only to French ground.
	var state: GameState = _state()
	_give(state, EAST, "FRA")
	state.add_unit("GBR", WEST)
	AssignArmyCommand.new("GBR", [1]).apply(state)
	assert_true(SetFrontCommand.new("GBR", 1, "FRA").apply(state))
	assert_false(SetPlanCommand.new("GBR", 1, [EAST]).apply(state))
	assert_true(SetPlanCommand.new("GBR", 1, [NORTH, EAST]).apply(state))


func test_divisions_go_where_they_can_when_the_neediest_province_is_cut_off() -> void:
	# North is Italian and neutral.
	var state: GameState = _state()
	var ids: Array[int] = []
	for i: int in 4:
		ids.append(state.add_unit("GBR", WEST))
	_give(state, NORTH, "ITA")
	var threats: Dictionary = {WEST: 0.0, NORTH: 5.0, SOUTH: 1.0}
	Ai.spread(state, "GBR", ids, threats, Ai.headings(state, "GBR"))
	assert_true(ids.all(state.is_idle), "the computer waits at home")
	Ai.spread(state, "GBR", ids, threats, Ai.headings(state, "GBR"), 0, GameState.Ground.FRIENDLY)
	for id: int in ids:
		assert_eq(state.units[id]["route"], [SOUTH])


func test_without_allies_only_divisions_at_the_front_stay_when_the_neediest_province_is_cut_off() -> void:
	var state: GameState = _state()
	_give(state, WEST, "DEU")
	_give(state, SOUTH, "DEU")
	var ids: Array[int] = [state.add_unit("DEU", WEST), state.add_unit("DEU", WEST)]
	Ai.spread(state, "DEU", ids, {WEST: 1.0, NORTH: 50.0, SOUTH: 5.0}, Ai.headings(state, "DEU"), 0, GameState.Ground.FRIENDLY)
	assert_true(ids.all(state.is_idle), "at the front")
	Ai.spread(state, "DEU", ids, {WEST: 0.0, NORTH: 50.0, SOUTH: 5.0}, Ai.headings(state, "DEU"), 0, GameState.Ground.FRIENDLY)
	for id: int in ids:
		assert_eq(state.units[id]["route"], [SOUTH], "in the rear")


func test_the_attacking_computer_skips_a_province_that_is_cut_off_also_from_the_front() -> void:
	var state: GameState = _state()
	_give(state, WEST, "DEU")
	_give(state, SOUTH, "DEU")
	state.ai_enabled = true
	state.player = "GBR"
	state.aims = {"DEU": [{"against": ["GBR"]}]}
	var id: int = state.add_unit("DEU", WEST)
	Ai.spread(state, "DEU", [id] as Array[int], {WEST: 1.0, NORTH: 50.0, SOUTH: 5.0}, Ai.headings(state, "DEU"), 0, GameState.Ground.FRIENDLY)
	assert_eq(state.units[id]["route"], [SOUTH])


func test_artillery_on_its_way_to_an_ally_turns_back_when_war_is_declared() -> void:
	for declares: Array in [["GBR", "FRA"], ["FRA", "GBR"]]:
		var state: GameState = _state()
		var gun: int = state.add_unit("GBR", WEST, "artillery")
		var division: int = state.add_unit("GBR", WEST)
		for id: int in [gun, division]:
			MoveUnitCommand.new(id, SOUTH).apply(state)
		_run(state, 1)
		assert_true(DeclareWarCommand.new(declares[0], declares[1]).apply(state))
		assert_eq(state.units[gun]["route"], [])
		assert_lt(state.units[gun]["progress_km"], 0.0, "back to West")
		assert_eq(state.units[division]["route"], [SOUTH], "its order was to go there")
		state.units.erase(division)
		_run(state, 100)
		assert_eq(state.controller_of(SOUTH), "FRA")
		assert_eq(state.units[gun]["province"], WEST)


func test_a_forecast_leaves_out_who_has_no_enemy_left() -> void:
	# A weak German and two fresh Italians, whom only France fights: once the German is gone the British are done.
	var state: GameState = _state()
	DeclareWarCommand.new("FRA", "ITA").apply(state)
	var attackers: Dictionary = {}
	for country: String in ["GBR", "GBR", "GBR", "FRA"]:
		attackers[_attacker(state, country, SOUTH, EAST)] = 0
	var defenders: Dictionary = {}
	for country: String in ["DEU", "ITA", "ITA"]:
		defenders[state.add_unit(country, EAST)] = 0
	state.units[defenders.keys()[0]]["strength"] = 10.0
	state._update_battles()
	var expected: Dictionary = Odds.at(state, EAST, "GBR")
	assert_eq(expected["defenders"].size(), 3)
	assert_gt(expected["defenders_left"], 0.5, "one French division alone doesn't beat two Italian ones")
	_run(state, expected["hours"] + 1)
	assert_true(state.units.has(defenders.keys()[1]) and state.units.has(defenders.keys()[2]), "as in the battle itself")


## An army with a plan against East: each division a type and where it stands.
func _british_plan(state: GameState, divisions: Array) -> Array:
	var ids: Array = divisions.map(func(d: Array) -> int: return state.add_unit("GBR", d[1], d[0]))
	AssignArmyCommand.new("GBR", ids).apply(state)
	assert_true(SetFrontCommand.new("GBR", 1, "DEU", [SOUTH]).apply(state))
	assert_true(SetPlanCommand.new("GBR", 1, [EAST]).apply(state))
	return ids


func test_the_guns_of_a_plan_shell_from_allied_ground_where_an_own_division_stands() -> void:
	var state: GameState = _state()
	state.fog = false
	for i: int in 3:
		state.add_unit("DEU", EAST)
	state.add_unit("FRA", NORTH)
	var ids: Array = _british_plan(state, [["infantry", SOUTH], ["infantry", SOUTH], ["infantry", SOUTH], ["artillery", WEST]])
	state.armies[1]["attacking"] = true
	Fronts.run(state)
	assert_eq([state.units[ids[3]]["shelling"], state.units[ids[3]]["route"]], [EAST, [SOUTH]], "not to the French in North")
	var shelled := false
	for i: int in 24 * 12:
		state.tick()
		shelled = shelled or state.shells(ids[3]) == EAST
		assert_true(state.friendly("GBR", state.units[ids[3]]["province"]))
	assert_true(shelled)
	assert_eq([state.controller_of(EAST), state.controller_of(SOUTH)], ["GBR", "FRA"])


func test_a_plan_on_allied_ground_counts_its_guns_without_a_bonus_for_planning() -> void:
	var state: GameState = _state()
	for i: int in 2:
		state.add_unit("DEU", EAST)
	var ids: Array = _british_plan(state, [["infantry", SOUTH], ["infantry", SOUTH], ["infantry", SOUTH], ["artillery", SOUTH]])
	var seen: Dictionary = Odds.of_plan(state, 1)[EAST]
	var men: Dictionary = {ids[0]: 0, ids[1]: 0, ids[2]: 0}
	var gun: Dictionary = {ids[3]: 0}
	assert_eq(seen["guns"], gun)
	assert_eq(seen, Odds.forecast(state, EAST, men, Odds.standing(state, EAST, "GBR"), men.keys(), gun))
	assert_ne(seen["attackers_left"], Odds.forecast(state, EAST, men, Odds.standing(state, EAST, "GBR"), men.keys() + gun.keys(), gun)["attackers_left"])


func test_guns_on_allied_ground_that_capitulates_walk_home_or_stay_with_a_division() -> void:
	for alone: bool in [true, false]:
		var state: GameState = _state()
		state.capitals["FRA"] = NORTH
		for i: int in 6:
			state.add_unit("DEU", EAST)
		var ids: Array = _british_plan(state, [["infantry", WEST if alone else SOUTH], ["artillery", SOUTH]])
		assert_true(MoveUnitCommand.new(ids[1], EAST).apply(state))
		assert_eq(state.shells(ids[1]), EAST)
		state.set_controller(NORTH, "DEU")
		assert_true(state.is_defeated("FRA"))
		assert_eq(state.shells(ids[1]), 0 if alone else EAST)
		assert_eq(state.units[ids[1]]["route"], [WEST] if alone else [])
		_run(state, 24 * 10)
		if state.units.has(ids[1]):
			assert_eq(state.controller_of(state.units[ids[1]]["province"]), "GBR")


func test_guns_retreat_over_allied_ground() -> void:
	var state: GameState = _state()
	var gun: int = state.add_unit("GBR", SOUTH, "artillery")
	_attacker(state, "DEU", EAST, SOUTH)
	assert_true(state.in_battle(gun))
	assert_true(RetreatCommand.new("GBR", SOUTH).apply(state))
	assert_true(state.friendly("GBR", state.units[gun]["province"]))
	assert_ne(state.units[gun]["province"], SOUTH)
	var road: Dictionary = state.unit_leg(gun)
	_run(state, 1)
	assert_almost_eq(state.unit_leg(gun)["fraction"], road["fraction"], 0.1, "without a jump")


func test_armies_on_allied_and_own_ground_count_each_others_guns() -> void:
	var state: GameState = _state()
	_give(state, NORTH, "GBR")
	for i: int in 2:
		state.add_unit("DEU", EAST)
	var first: Array = [state.add_unit("GBR", SOUTH), state.add_unit("GBR", SOUTH)]
	var second: Array = [state.add_unit("GBR", NORTH), state.add_unit("GBR", NORTH, "artillery")]
	for army: Array in [[first, [SOUTH]], [second, []]]:
		AssignArmyCommand.new("GBR", army[0]).apply(state)
		var id: int = state.army_of(army[0][0])
		assert_true(SetFrontCommand.new("GBR", id, "DEU", army[1]).apply(state))
		assert_true(SetPlanCommand.new("GBR", id, [EAST]).apply(state))
	for id: int in [1, 2]:
		state.armies[id]["attacking"] = true
	for id: int in [1, 2]:
		var seen: Dictionary = Odds.of_plan(state, id)[EAST]
		assert_eq([seen["attackers"].size(), seen["guns"].keys()], [3, [second[1]]])


## Two British divisions and a French one fight at the border of East, with a gun of either country.
func test_a_battle_beside_an_ally_that_only_the_guns_keep_going_is_broken_off() -> void:
	for owner: String in ["GBR", "FRA", ""]:
		var state: GameState = _state()
		for i: int in 4:
			state.add_unit("DEU", EAST)
		var ids: Array = _british_plan(state, [["infantry", SOUTH], ["infantry", SOUTH]])
		for id: int in ids:
			state.set_route(id, PackedInt32Array([SOUTH, EAST]))
			state.units[id]["progress_km"] = state.border_km(SOUTH, EAST)
		var french: int = _attacker(state, "FRA", SOUTH, EAST)
		for i: int in 2 if owner != "" else 0:
			assert_true(MoveUnitCommand.new(state.add_unit(owner, NORTH if owner == "FRA" else SOUTH, "artillery"), EAST).apply(state))
		var odds: Dictionary = Odds.at(state, EAST, "GBR")
		assert_eq(odds["odds"], "poor" if owner == "" else "even", owner)
		assert_eq([odds["attackers"].size(), odds["guns"].size()], [3, 0 if owner == "" else 2])
		state.armies[1]["attacking"] = true
		Fronts.run(state)
		assert_false(ids.any(state.attacking), owner)
		assert_true(state.attacking(french), "the French decide for themselves")


## The Germans in East are too strong for the British alone, but not once shelled, beside the French that attack already.
func test_a_plan_that_waits_for_its_guns_counts_the_ally_that_attacks() -> void:
	var state: GameState = _state()
	for i: int in 3:
		state.add_unit("DEU", EAST)
	var ids: Array = _british_plan(state, [["infantry", SOUTH], ["infantry", SOUTH], ["artillery", SOUTH]])
	_attacker(state, "FRA", SOUTH, EAST)
	var men: Dictionary = {ids[0]: 0, ids[1]: 0}
	var standing: Dictionary = Odds.standing(state, EAST, "GBR")
	var shelled: Callable = func(attackers: Dictionary) -> bool:
		return Odds.is_good(Odds.forecast(state, EAST, attackers, standing, men.keys(), {ids[2]: 0}, GameState.SHELLING_LIMIT))
	assert_false(shelled.call(men))
	assert_true(shelled.call(men.merged(Odds.allies(state, EAST, "GBR"))))
	assert_false(Odds.is_good(Odds.of_plan(state, 1)[EAST]))
	state.armies[1]["attacking"] = true
	Fronts.run(state)
	assert_true(state.armies[1]["attacking"], "it waits instead of stopping")
	assert_eq(state.units[ids[2]]["shelling"], EAST)


func test_the_british_stop_when_germany_takes_the_french_province_they_were_to_hold() -> void:
	var state: GameState = _state()
	_army(state, 3)
	_run(state, 5)
	for i: int in 4:
		state.add_unit("DEU", SOUTH)
	state.set_controller(SOUTH, "DEU")
	for id: int in [1, 2, 3]:
		assert_eq(state.units[id]["route"], [])
	_run(state, 24 * 10)
	assert_eq(state.controller_of(SOUTH), "DEU", "nobody attacks without an order")
	assert_eq(state.units.size(), 7)


func test_the_british_stop_when_their_ally_capitulates_or_becomes_the_enemy() -> void:
	for falls: bool in [true, false]:
		var state: GameState = _state()
		state.capitals["FRA"] = NORTH
		_army(state, 1)
		var by_hand: int = state.add_unit("GBR", WEST)
		MoveUnitCommand.new(by_hand, SOUTH).apply(state)
		for i: int in 4:
			state.add_unit("DEU" if falls else "FRA", SOUTH)
		if falls:
			state.set_controller(NORTH, "DEU")
		else:
			DeclareWarCommand.new("GBR", "FRA").apply(state)
		assert_true(state.at_war("GBR", state.controller_of(SOUTH)))
		assert_eq(state.units[1]["route"], [])
		assert_eq(state.units[by_hand]["route"], [SOUTH])
