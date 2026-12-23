extends GutTest
## Objectives per country (ADR-049).

const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5
const DAY := "1939-09-03"
const DEADLINE := 48

var _seen: Array[Dictionary] = []


## The small map with East and the island as Belgium.
func _map() -> ProvinceIndex:
	var provinces := ProvinceIndex.load_from("res://tests/fixtures/route_graph.json")
	for id: int in [EAST, ISLAND]:
		provinces.get_province(id)["country_1939"] = "BEL"
	return provinces


## Belgium has attacked the Netherlands, the player.
func _state(goals: Array) -> GameState:
	var state := GameState.create(_map(), ["NLD", "BEL"] as Array[String], 7)
	state.capitals.merge({"NLD": WEST, "BEL": EAST}, true)
	state.player = "NLD"
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	state.objectives["NLD"] = Objectives.from_scenario(goals)
	_seen = []
	state.events.connect(func(list: Array[Dictionary]) -> void: _seen.append_array(list))
	return state


func _states(state: GameState) -> Array:
	return state.objectives["NLD"].map(func(goal: Dictionary) -> String: return goal["state"])


func _run_to(state: GameState, hour: int) -> void:
	while state.hour < hour:
		state.tick()


func _endings() -> Array:
	return _seen.filter(func(e: Dictionary) -> bool: return e["type"] == "game_over")


func test_a_place_taken_is_done_for_good() -> void:
	var state: GameState = _state([{"kind": "take", "places": [EAST, ISLAND]}])
	var enemy: int = ISLAND
	state.tick()
	assert_eq(_states(state), ["open"])
	state.set_controller(enemy, "NLD")
	state.tick()
	assert_eq(_states(state), ["done"], "one of the places is enough")
	assert_true(_seen.has({"type": "objective", "objective": 0, "state": "done"}))
	assert_true(state.news.any(func(n: Dictionary) -> bool: return n["type"] == "objective" and n["objective"] == 0 and n["state"] == "done"))
	state.set_controller(enemy, "BEL")
	state.tick()
	assert_eq(_states(state), ["done"])
	assert_eq(_endings(), [], "one isn't enough to win")


func test_what_is_lost_can_be_taken_back_until_the_date() -> void:
	var state: GameState = _state([])
	var mine: Array = state.homeland("NLD")
	state.objectives["NLD"] = Objectives.from_scenario([{"kind": "hold", "places": [mine[0], mine[1]], "date": DAY}, {"kind": "lose", "count": 0, "date": DAY}])
	state.set_controller(mine[1], "BEL")
	_run_to(state, DEADLINE - 1)
	assert_eq(_states(state), ["open", "open"])
	assert_eq([Objectives.count(state, "NLD", state.objectives["NLD"][0]), Objectives.count(state, "NLD", state.objectives["NLD"][1])], [1, 1])
	state.set_controller(mine[1], "NLD")
	state.tick()
	assert_eq(state.hour, DEADLINE)
	assert_eq(_states(state), ["done", "done"])


func test_on_the_date_it_is_too_late() -> void:
	var state: GameState = _state([])
	var mine: Array = state.homeland("NLD")
	var goals: Array = [{"kind": "hold", "places": [mine[0], mine[1]], "date": DAY}, {"kind": "lose", "count": 0, "date": DAY}, {"kind": "own", "count": mine.size(), "date": DAY}]
	state.objectives["NLD"] = Objectives.from_scenario(goals)
	state.set_controller(mine[1], "BEL")
	_run_to(state, DEADLINE)
	assert_eq(_states(state), ["failed", "failed", "failed"])
	state.set_controller(mine[1], "NLD")
	state.tick()
	assert_eq(_states(state), ["failed", "failed", "failed"], "for good")
	assert_eq(_endings(), [], "the war goes on")
	assert_eq(state.outcome("NLD"), "playing")


func test_some_losses_and_a_number_of_provinces() -> void:
	var state: GameState = _state([])
	var mine: Array = state.homeland("NLD")
	state.objectives["NLD"] = Objectives.from_scenario([{"kind": "lose", "count": 1, "date": DAY}, {"kind": "own", "count": mine.size() - 1, "date": DAY}])
	state.set_controller(mine[1], "BEL")
	_run_to(state, DEADLINE)
	assert_eq(_states(state), ["done", "done"])


func test_a_country_that_must_stand() -> void:
	var state: GameState = _state([{"kind": "stands", "country": "BEL", "date": DAY}, {"kind": "stands", "country": "NLD", "date": DAY}])
	state.tick()
	assert_eq(_states(state), ["open", "open"])
	state._owner[state.capitals["BEL"]] = "NLD"
	state.tick()
	assert_eq(_states(state), ["failed", "open"], "a capitulation is for good")
	_run_to(state, DEADLINE)
	assert_eq(_states(state), ["failed", "done"])


func test_only_ground_of_a_country_that_attacked_counts() -> void:
	var state: GameState = _state([{"kind": "take_from_attacker"}])
	var enemy: int = ISLAND
	state._wars.clear()
	state.set_controller(enemy, "NLD")
	state.tick()
	assert_eq(_states(state), ["open"], "nobody attacked")
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	state.tick()
	assert_eq(_states(state), ["done"])
	state = _state([{"kind": "take_from_attacker"}])
	state._wars.clear()
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	state.set_controller(enemy, "NLD")
	state.tick()
	assert_eq(_states(state), ["open"], "the player attacked")


func test_two_objectives_win_once_and_the_game_can_go_on() -> void:
	var state: GameState = _state([])
	var mine: Array = state.homeland("NLD")
	state.objectives["NLD"] = Objectives.from_scenario([{"kind": "hold", "places": [mine[0]], "date": DAY}, {"kind": "own", "count": 1, "date": DAY}, {"kind": "own", "count": 1, "date": "1939-09-04"}])
	_run_to(state, DEADLINE)
	assert_eq(_endings(), [{"type": "game_over", "outcome": "won", "by_objectives": true}])
	assert_eq(state.outcome("NLD"), "won")
	_run_to(state, DEADLINE + 25)
	assert_eq(_states(state), ["done", "done", "done"])
	assert_eq(_endings().size(), 1)
	var loaded := GameState.from_json(state.to_json(), _map())
	assert_eq(loaded.objectives, state.objectives)
	assert_eq(loaded.news, state.news)


func test_a_player_who_capitulates_loses_whatever_was_done() -> void:
	var state: GameState = _state([{"kind": "own", "count": 1, "date": DAY}, {"kind": "own", "count": 0, "date": DAY}])
	_run_to(state, DEADLINE)
	_seen = []
	for province: int in state.homeland("NLD"):
		state.set_controller(province, "BEL")
	state.tick()
	assert_eq(_endings(), [{"type": "game_over", "outcome": "lost"}])


func test_a_save_without_objectives_is_won_the_old_way() -> void:
	var data: Dictionary = JSON.parse_string(_state([{"kind": "own", "count": 1, "date": DAY}]).to_json())
	data.erase("objectives")
	var state := GameState.from_dict(data, _map())
	state.capitals.merge({"NLD": WEST, "BEL": EAST}, true)
	_run_to(state, DEADLINE)
	assert_eq(state.outcome("NLD"), "playing")
	for province: int in state.homeland("BEL"):
		state.set_controller(province, "NLD")
	assert_eq(state.outcome("NLD"), "won")


func test_the_1939_start_has_three_open_objectives_for_seven_countries() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	assert_eq(state.objectives.keys(), ["DEU", "FRA", "GBR", "POL", "NLD", "BEL", "ITA"])
	for country: String in state.objectives:
		assert_eq(state.objectives[country].size(), 3)
		for goal: Dictionary in state.objectives[country]:
			assert_eq(Objectives.verdict(state, country, goal), "open", "%s %s" % [country, goal["kind"]])
			assert_eq(Objectives.count(state, country, goal) > 0, goal["kind"] in ["hold", "own", "stands"])
	assert_eq(state.objectives["DEU"][2]["places"].size(), state.homeland("DEU").filter(func(p: int) -> bool: return provinces.get_province(p)["resources"].has("steel")).size(), "all of them")
	assert_eq(GameState.date_of(state.objectives["DEU"][2]["hour"]), {"year": 1940, "month": 9, "day": 1, "hour": 0})
	assert_eq(state.objectives["POL"][0]["hour"], 60 * 24)


## The 1939 start without the computer, with only the ground that a test changes.
func _start_1939(player: String) -> GameState:
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(ProvinceIndex.load_from("res://data/provinces.json"), tags)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	state.player = player
	return state


func test_belgium_counts_for_britain_while_it_is_neutral_and_until_it_capitulates() -> void:
	var state: GameState = _start_1939("GBR")
	var goal: Dictionary = state.objectives["GBR"][2]
	assert_false(state.at_war("DEU", "BEL"))
	assert_eq(Objectives.verdict(state, "GBR", goal), "open")
	state.hour = goal["hour"]
	assert_eq(Objectives.verdict(state, "GBR", goal), "done", "never attacked")
	state = _start_1939("GBR")
	DeclareWarCommand.new("DEU", "BEL").apply(state)
	for province: int in state.homeland("BEL"):
		state.set_controller(province, "DEU")
	state.tick()
	assert_eq(state.objectives["GBR"].map(func(g: Dictionary) -> String: return g["state"]), ["open", "open", "failed"])


func test_belgium_takes_a_province_from_its_attacker() -> void:
	var state: GameState = _start_1939("BEL")
	var german: int = state.homeland("DEU")[0]
	state.set_controller(german, "BEL")
	assert_eq(Objectives.verdict(state, "BEL", state.objectives["BEL"][2]), "open", "still at peace")
	DeclareWarCommand.new("DEU", "BEL").apply(state)
	state.tick()
	assert_eq(state.objectives["BEL"][2]["state"], "done")


func test_italy_is_judged_on_the_date() -> void:
	var state: GameState = _start_1939("ITA")
	var goals: Array = state.objectives["ITA"]
	state.hour = goals[1]["hour"]
	assert_eq(goals.map(func(g: Dictionary) -> String: return Objectives.verdict(state, "ITA", g)), ["open", "failed", "done"], "waiting isn't enough")
	DeclareWarCommand.new("ITA", "FRA").apply(state)
	state.set_controller(goals[0]["places"][0], "ITA")
	for province: int in state.homeland("FRA").slice(0, 9):
		state.set_controller(province, "ITA")
	assert_gte(Objectives.count(state, "ITA", goals[1]), 60)
	assert_eq(goals.map(func(g: Dictionary) -> String: return Objectives.verdict(state, "ITA", g)), ["done", "done", "done"])
	state.set_controller(state.homeland("ITA")[0], "FRA")
	assert_eq(Objectives.verdict(state, "ITA", goals[2]), "failed")
