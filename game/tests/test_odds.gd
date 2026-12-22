extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const TOGETHER := 0


## Dutch divisions in West, Belgian ones in South, at war.
func _state(attackers: Array, defenders: Array, terrain: Variant = null, p_seed: int = 1) -> GameState:
	var index := ProvinceIndex.load_from(FIXTURE)
	index.get_province(SOUTH)["terrain"] = terrain
	var state := GameState.create(index, ["NLD", "BEL"] as Array[String], p_seed)
	state.fog = false
	state.set_owner(SOUTH, "BEL")
	state.set_controller(SOUTH, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	for unit_type: String in attackers:
		state.add_unit("NLD", WEST, unit_type)
	for unit_type: String in defenders:
		state.add_unit("BEL", SOUTH, unit_type)
	return state


func _arrivals(ids: Array) -> Dictionary:
	var result: Dictionary = {}
	for id: int in ids:
		result[id] = TOGETHER
	return result


func _of(state: GameState, tag: String) -> Array:
	return state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == tag)


func _strength(state: GameState, tag: String) -> float:
	return _of(state, tag).reduce(func(sum: float, id: int) -> float: return sum + state.units[id]["strength"], 0.0)


## Fights it out with everyone at the border from the start: whether it is won, the hours it takes, and what is left of each side.
func _fight(state: GameState) -> Dictionary:
	for id: int in _of(state, "NLD"):
		state.set_route(id, PackedInt32Array([WEST, SOUTH]))
		state.units[id]["progress_km"] = state.distance_km(WEST, SOUTH)
	var before: Array = [_strength(state, "NLD"), _strength(state, "BEL")]
	for hours: int in range(1, 1000):
		var ended: Array = state.tick().filter(func(e: Dictionary) -> bool: return e["type"] == "battle_ended")
		if not ended.is_empty():
			return {"won": ended[0]["won"], "hours": hours, "attackers_left": _strength(state, "NLD") / before[0], "defenders_left": _strength(state, "BEL") / before[1]}
	return {}


func test_the_forecast_matches_simulated_battles() -> void:
	var cases: Array = [
		[["infantry"], ["infantry"], null],
		[["infantry", "infantry"], ["infantry"], null],
		[["infantry", "infantry"], ["infantry"], "mountains"],
		[["infantry", "infantry", "infantry"], ["infantry", "infantry"], null],
		[["infantry", "infantry", "infantry"], ["infantry"], "city"],
		[["armour"], ["infantry"], null],
		[["armour", "armour"], ["infantry"], "forest"],
		[["infantry", "armour"], ["infantry", "infantry"], "hills"],
		[["infantry", "infantry", "infantry"], ["armour"], null],
		[["armour", "infantry", "infantry", "infantry"], ["infantry", "armour"], "forest"],
		[["armour"], ["armour"], null],
		[["infantry", "infantry"], ["armour"], null],
		[["infantry", "anti_tank"], ["armour"], null],
		[["infantry", "infantry", "armour"], ["infantry", "anti_tank"], "hills"],
	]
	var worst := {"hours": 0.0, "left": 0.0}
	for case: Array in cases:
		var ahead: GameState = _state(case[0], case[1], case[2])
		var expected: Dictionary = Odds.forecast(ahead, SOUTH, _arrivals(_of(ahead, "NLD")), _arrivals(_of(ahead, "BEL")))
		for p_seed: int in range(1, 11):
			var real: Dictionary = _fight(_state(case[0], case[1], case[2], p_seed))
			var hours_off: float = absf(real["hours"] - expected["hours"]) / expected["hours"]
			var left_off: float = maxf(absf(real["attackers_left"] - expected["attackers_left"]), absf(real["defenders_left"] - expected["defenders_left"]))
			if expected["odds"] != "even":
				assert_eq(real["won"], expected["won"], "%s, seed %d" % [case, p_seed])
			worst["hours"] = maxf(worst["hours"], hours_off)
			worst["left"] = maxf(worst["left"], left_off)
		gut.p("%s: %s, won %s in %d hours, left %.2f and %.2f" % [case, expected["odds"], expected["won"], expected["hours"], expected["attackers_left"], expected["defenders_left"]])
	gut.p("worst: %s" % worst)
	assert_lt(worst["hours"], 0.15, "share of the duration")
	assert_lt(worst["left"], 0.1, "share of the strength")


func test_anti_tank_guns_stop_armour_and_fall_to_infantry() -> void:
	var cases: Array = [  # attackers, defenders, won, share of the winner's strength left
		[["armour", "armour"], ["infantry", "infantry"], true, 0.60],
		[["armour", "armour"], ["infantry", "anti_tank"], false, 0.30],
		[["armour", "armour", "armour"], ["infantry", "infantry", "anti_tank"], true, 0.24],
		[["infantry"], ["anti_tank"], true, 0.72],
		[["anti_tank"], ["infantry"], false, 0.93],
		[["motorised", "motorised"], ["infantry"], true, 0.79],
	]
	for case: Array in cases:
		var state: GameState = _state(case[0], case[1])
		var result: Dictionary = Odds.forecast(state, SOUTH, _arrivals(_of(state, "NLD")), _arrivals(_of(state, "BEL")))
		assert_eq(result["won"], case[2], "%s" % [case])
		assert_almost_eq(result["attackers_left" if case[2] else "defenders_left"], case[3], 0.03, "%s" % [case])


func test_odds_are_good_even_poor_or_open() -> void:
	var odds: Callable = func(attackers: Array, defenders: Array, terrain: Variant) -> String:
		var state: GameState = _state(attackers, defenders, terrain)
		return Odds.choices(state, _of(state, "NLD"))[SOUTH]["odds"]
	assert_eq(odds.call(["infantry", "infantry"], ["infantry"], null), "good")
	assert_eq(odds.call(["infantry", "infantry"], ["infantry"], "mountains"), "even", "terrain counts")
	assert_eq(odds.call(["infantry"], ["infantry"], null), "poor", "dug in")
	assert_eq(odds.call(["infantry"], [], null), "open")


func test_divisions_that_arrive_one_after_another_fight_one_after_another() -> void:
	var state: GameState = _state(["infantry", "infantry"], ["infantry"])
	var together: Dictionary = Odds.forecast(state, SOUTH, {1: 10, 2: 10}, {3: 0})
	var apart: Dictionary = Odds.forecast(state, SOUTH, {1: 10, 2: 30}, {3: 0})
	assert_eq(together["hours"], Odds.forecast(state, SOUTH, {1: 0, 2: 0}, {3: 0})["hours"], "counted from the first shot")
	assert_lt(apart["attackers_left"], together["attackers_left"])
	assert_gt(apart["hours"], together["hours"])


## The two Dutch divisions form an army facing Belgium, with a plan for South, and stand still.
func _with_plan(state: GameState) -> void:
	AssignArmyCommand.new("NLD", [1, 2]).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	assert_true(SetPlanCommand.new("NLD", 1, [SOUTH]).apply(state))
	for id: int in [1, 2]:
		state.units[id]["route"] = []


func test_an_attack_by_the_plan_is_stronger_and_the_odds_know() -> void:
	var state: GameState = _state(["infantry", "infantry"], ["infantry"])
	_with_plan(state)
	var by_hand: Dictionary = Odds.choices(state, [1, 2])[SOUTH]
	assert_eq(by_hand["plan"], 1.0, "a tap is an order by hand")
	var planned: Dictionary = Odds.of_plan(state, 1)[SOUTH]
	assert_eq(planned["plan"], GameState.PLAN_BONUS)
	assert_gt(planned["attackers_left"], by_hand["attackers_left"])
	assert_lt(planned["hours"], by_hand["hours"])
	RunPlanCommand.new("NLD", 1, true).apply(state)
	assert_eq(state.units[1]["route"], [SOUTH])
	assert_eq(state.plan_effect(1, SOUTH), GameState.PLAN_BONUS)
	assert_eq(state.plan_effect(1, EAST), 1.0, "only where the plan sent it")
	assert_eq(Odds.at(state, SOUTH, "NLD")["plan"], GameState.PLAN_BONUS)
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.plan_effect(1, SOUTH), GameState.PLAN_BONUS)
	MoveUnitCommand.new(1, SOUTH).apply(state)
	assert_eq(state.plan_effect(1, SOUTH), 1.0, "by hand from now on")


func test_a_charge_by_hand_gets_nothing_from_a_plan() -> void:
	var state: GameState = _state(["infantry", "infantry"], ["infantry"])
	_with_plan(state)
	for id: int in [1, 2]:
		MoveUnitCommand.new(id, SOUTH).apply(state)
	assert_eq(state.plan_effect(1, SOUTH), 1.0)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	assert_eq(state.plan_effect(1, SOUTH), 1.0, "giving the front again")
	RunPlanCommand.new("NLD", 1, true).apply(state)
	assert_eq(state.plan_effect(1, SOUTH), 1.0, "starting the plan on the way")
	AssignArmyCommand.new("NLD", [1, 2], AssignArmyCommand.NO_ARMY).apply(state)
	AssignArmyCommand.new("NLD", [1, 2]).apply(state)
	SetFrontCommand.new("NLD", 2, "BEL").apply(state)
	SetPlanCommand.new("NLD", 2, [SOUTH]).apply(state)
	RunPlanCommand.new("NLD", 2, true).apply(state)
	assert_eq(state.plan_effect(1, SOUTH), 1.0, "a new army and plan")


func test_divisions_that_arrive_after_the_end_do_not_count() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry", "infantry"], ["infantry"], "mountains")
	var alone: Dictionary = Odds.forecast(state, SOUTH, {1: 0, 2: 0}, {5: 0})
	assert_eq(alone["odds"], "even")
	var late: Dictionary = Odds.forecast(state, SOUTH, {1: 0, 2: 0, 3: 500, 4: 500}, {5: 0})
	assert_eq(late["odds"], "even")
	assert_eq(late["attackers_left"], alone["attackers_left"])
	assert_eq(late["attackers_in_time"], 2)
	var helper: int = state.add_unit("BEL", EAST)
	alone = Odds.forecast(state, SOUTH, {1: 0}, {5: 0})
	assert_eq(Odds.forecast(state, SOUTH, {1: 0}, {5: 0, helper: 500})["defenders_left"], alone["defenders_left"])


func test_a_defender_marching_out_fights_where_it_stands() -> void:
	var state: GameState = _state(["infantry"], ["infantry"])
	state.set_route(1, PackedInt32Array([WEST, SOUTH]))
	state.units[1]["progress_km"] = state.distance_km(WEST, SOUTH)
	state.set_route(2, PackedInt32Array([SOUTH, EAST]))
	state.tick()
	state.tick()
	assert_gt(state.units[2]["progress_km"], 0.0)
	assert_eq(state.battle_of(2), SOUTH)
	assert_eq(state.battle_of(1), SOUTH)


func test_a_forecast_changes_nothing() -> void:
	var state: GameState = _state(["infantry"], ["infantry"])
	var before: String = state.to_json()
	Odds.choices(state, [1])
	Odds.at(state, SOUTH, "NLD")
	assert_eq(state.to_json(), before)


func test_the_forecast_of_a_march_counts_everyone_on_the_way() -> void:
	var state: GameState = _state(["infantry", "infantry"], ["infantry"])
	assert_eq(Odds.at(state, SOUTH, "NLD"), {}, "nobody attacks it")
	MoveUnitCommand.new(1, SOUTH).apply(state)
	assert_eq(Odds.battle_ahead(state, 1), SOUTH)
	assert_eq(Odds.at(state, SOUTH, "NLD")["attackers"].keys(), [1])
	assert_eq(Odds.choices(state, [2])[SOUTH]["odds"], "good", "with the one on its way")
	MoveUnitCommand.new(2, SOUTH).apply(state)
	assert_eq(Odds.at(state, SOUTH, "NLD")["odds"], "good")
	assert_eq(Odds.at(state, SOUTH, "NLD")["attackers"], {1: 31, 2: 31}, "50 km to the border, not the 100 to the city")
	assert_eq(state.eta_hours(1), 61)


func test_the_odds_of_a_plan_count_the_whole_army_even_in_peace() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry"], ["infantry"])
	AssignArmyCommand.new("NLD", [1, 2, 3]).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	assert_true(SetPlanCommand.new("NLD", 1, [SOUTH]).apply(state))
	state._wars.clear()
	assert_eq(Odds.of_plan(state, 1)[SOUTH]["attackers"].size(), 3)
	assert_eq(Odds.of_plan(state, 1)[SOUTH]["defenders"].size(), 1)
	state.armies[1]["detached"] = [1, 2]
	assert_eq(Odds.of_plan(state, 1)[SOUTH]["attackers"].size(), 1, "not the ones ordered away")


func test_divisions_that_are_alike_fare_as_when_each_is_followed_alone() -> void:
	var state: GameState = _state(["infantry", "infantry", "infantry", "infantry", "armour", "infantry", "armour"], ["infantry", "infantry", "infantry", "infantry"])
	var forecasts: Array = []
	for difference: float in [0.0, 1e-9]:
		for id: int in state.units:
			state.units[id]["strength"] = (100.0 if id % 2 == 0 else 80.0) - difference * id
		var arrivals: Dictionary = {}
		for id: int in range(1, 8):
			arrivals[id] = 0 if id < 5 else 6
		forecasts.append(Odds.forecast(state, SOUTH, arrivals, Odds.standing(state, SOUTH, "NLD"), [1, 2, 3]))
	for key: String in ["odds", "won", "hours", "attackers_in_time"]:
		assert_eq(forecasts[0][key], forecasts[1][key], key)
	for key: String in ["attackers_left", "defenders_left"]:
		assert_almost_eq(forecasts[0][key], forecasts[1][key], 1e-6, key)
	assert_between(forecasts[0]["attackers_left"], 0.1, 0.95)
