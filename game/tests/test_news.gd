extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const EAST := 4
const ISLAND := 5


## The player leads the Netherlands, which holds every province but East, at war with Belgium. West is the capital.
func _state() -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL", "FRA"] as Array[String])
	for tag: String in state.country_tags():
		state.imports[tag] = {"manpower": 20.0}
	state.capitals["NLD"] = WEST
	state.set_controller(EAST, "BEL")
	DeclareWarCommand.new("BEL", "NLD").apply(state)
	state.player = "NLD"
	return state


func _types(state: GameState) -> Array:
	return state.news.map(func(note: Dictionary) -> String: return note["type"])


func test_nothing_is_noted_before_a_country_is_picked() -> void:
	var state: GameState = _state()
	assert_eq(state.news, [] as Array[Dictionary], "a province lost and a war, before the pick")


func test_ground_that_the_player_takes_and_loses_is_noted_with_the_hour() -> void:
	var state: GameState = _state()
	state.hour = 30
	state.set_controller(EAST, "NLD")
	state.set_controller(SOUTH, "BEL")
	assert_eq(state.news, [
		{"hour": 30, "type": "taken", "province": EAST, "country": "BEL"},
		{"hour": 30, "type": "lost", "province": SOUTH, "country": "BEL"},
	] as Array[Dictionary])


func test_ground_that_changes_hands_between_others_is_not_noted() -> void:
	var state: GameState = _state()
	state.set_controller(EAST, "FRA")
	assert_eq(state.news, [] as Array[Dictionary])


func test_wars_and_capitulations_are_noted_without_the_ground_that_goes_with_them() -> void:
	var state: GameState = _state()
	DeclareWarCommand.new("FRA", "BEL").apply(state)
	assert_eq(state.news[0], {"hour": 0, "type": "war", "attacker": "FRA", "target": "BEL"})
	state.set_controller(WEST, "BEL")
	state.set_controller(NORTH, "BEL")
	assert_true(state.is_defeated("NLD"))
	assert_eq(_types(state), ["war", "capital", "lost", "defeated"])
	assert_eq(state.news[-1], {"hour": 0, "type": "defeated", "country": "NLD", "by": "BEL"})


func test_a_battle_of_the_player_is_noted_with_who_was_the_enemy() -> void:
	var state: GameState = _state()
	SpawnUnitCommand.new("NLD", SOUTH).apply(state)
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	MoveUnitCommand.new(2, SOUTH).apply(state)
	var ended: Array[Dictionary] = []
	for i: int in 2000:
		ended.append_array(state.tick().filter(func(e: Dictionary) -> bool: return e["type"] == "battle_ended"))
		if not ended.is_empty():
			break
	var note: Dictionary = state.news.filter(func(n: Dictionary) -> bool: return n["type"] == "battle")[0]
	assert_eq(note["province"], SOUTH)
	assert_eq(note["attackers"], ["BEL"])
	assert_eq(note["won"], ended[0]["won"])
	assert_eq(note["losses"], ended[0]["losses"])
	assert_eq(note["enemies"], ["BEL"])
	state.player = "FRA"
	state.news.clear()
	state._note_battle(ended[0])
	assert_eq(state.news, [] as Array[Dictionary], "not a battle of the player")


func test_an_ally_that_gave_up_during_the_battle_was_no_enemy() -> void:
	var state: GameState = _state()
	DeclareWarCommand.new("FRA", "BEL").apply(state)
	assert_true(state.allied("NLD", "FRA"))
	state.set_owner(ISLAND, "FRA")
	state.capitals["FRA"] = ISLAND
	state.set_controller(ISLAND, "BEL")
	assert_true(state.is_defeated("FRA"))
	assert_eq(state.enemies_among(["NLD", "FRA", "BEL"]), ["BEL"])


func test_a_beaten_enemy_stays_the_enemy_of_the_battle_also_after_a_save() -> void:
	var state: GameState = _state()
	state.set_owner(EAST, "BEL")
	state.capitals["BEL"] = EAST
	state.set_controller(EAST, "NLD")
	assert_true(state.is_defeated("BEL"))
	assert_eq(state.enemies_among(["NLD", "FRA", "BEL"]), ["BEL"])
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.enemies_among(["NLD", "FRA", "BEL"]), ["BEL"])
	var old: Dictionary = state.to_dict()
	old.erase("beaten")
	assert_eq(GameState.from_dict(old, ProvinceIndex.load_from(FIXTURE)).to_dict()["beaten"], [])


func test_lost_scouts_are_noted() -> void:
	var state: GameState = _state()
	SpawnUnitCommand.new("BEL", EAST).apply(state)
	SpawnUnitCommand.new("NLD", SOUTH, "armoured_car").apply(state)
	MoveUnitCommand.new(2, EAST).apply(state)
	for i: int in 500:
		if state.units.has(2):
			state.units[2]["strength"] = 10.0
			state.tick()
	assert_eq(_types(state), ["scouts_lost"])
	assert_eq(state.news[0]["province"], EAST)


func test_only_the_newest_notes_are_kept() -> void:
	var state: GameState = _state()
	for i: int in GameState.NEWS_KEPT + 5:
		state.hour = i
		state._note({"type": "war", "attacker": "BEL", "target": "FRA"})
	assert_eq(state.news.size(), GameState.NEWS_KEPT)
	assert_eq(state.news[0]["hour"], 5)


func test_the_news_survives_a_save_and_older_saves_load_without_it() -> void:
	var state: GameState = _state()
	state.set_controller(EAST, "NLD")
	state._note_battle({"province": EAST, "attackers": ["NLD"], "won": true, "losses": {"NLD": 12.5, "BEL": 100.0}})
	var loaded: GameState = GameState.from_json(state.to_json(), ProvinceIndex.load_from(FIXTURE))
	assert_eq(loaded.news, state.news)
	assert_typeof(loaded.news[0]["province"], TYPE_INT)
	assert_typeof(loaded.news[0]["hour"], TYPE_INT)
	var old: Dictionary = state.to_dict()
	old.erase("news")
	assert_eq(GameState.from_dict(old, ProvinceIndex.load_from(FIXTURE)).news, [] as Array[Dictionary])


func test_a_fallen_capital_is_noted_also_between_others_but_only_when_it_falls() -> void:
	var state: GameState = _state()
	state.player = "FRA"
	state.set_controller(WEST, "BEL")
	assert_eq(state.news, [{"hour": 0, "type": "capital", "province": WEST, "country": "NLD", "by": "BEL"}] as Array[Dictionary])
	state.set_controller(WEST, "NLD")
	assert_eq(state.news.size(), 1, "not when it is freed")


func test_headlines_go_out_as_events() -> void:
	var state: GameState = _state()
	var seen: Array = []
	state.events.connect(func(list: Array[Dictionary]) -> void:
		seen.append_array(list.filter(func(e: Dictionary) -> bool: return e["type"] == "headline").map(func(e: Dictionary) -> String: return e["note"]["type"])))
	state.set_controller(SOUTH, "BEL")
	assert_eq(seen, [], "an ordinary province")
	state.set_controller(WEST, "BEL")
	assert_eq(seen, ["capital", "defeated"])
