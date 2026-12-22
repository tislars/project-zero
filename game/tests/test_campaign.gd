extends GutTest
## The M6 gate on the real map, played by its own plan. `make balance` compares it with brute force.


## Days until Belgium capitulates to a Dutch army of this size, and how many divisions that costs.
func _conquer_belgium(size: int) -> Array:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(provinces, tags, 1)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	state.player = "NLD"
	state.ai_enabled = true
	var belgian: Dictionary = {}
	for id: int in state.provinces_owned_by("BEL"):
		belgian[provinces.get_province(id)["name"]] = id
	var mine: Array = state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == "NLD")
	while mine.size() < size:
		mine.append(state.add_unit("NLD", state.capitals["NLD"]))
	AssignArmyCommand.new("NLD", mine).apply(state)
	SetFrontCommand.new("NLD", 1, "BEL").apply(state)
	for i: int in 24 * 6:
		state.tick()
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	assert_true(SetPlanCommand.new("NLD", 1, [belgian["Antwerp"], belgian["Brussels"], belgian["West Flanders"]]).apply(state))
	assert_true(RunPlanCommand.new("NLD", 1, true).apply(state))
	var began: int = state.hour
	while not state.is_defeated("BEL") and state.hour < began + 24 * 20:
		state.tick()
	return [(state.hour - began) / 24.0, mine.filter(func(id: int) -> bool: return not state.units.has(id)).size()]


func test_a_plan_beats_belgium_and_a_bigger_army_is_no_slower() -> void:
	var small: Array = _conquer_belgium(6)
	var big: Array = _conquer_belgium(12)
	gut.p("6 divisions: %.1f days, 12 divisions: %.1f days" % [small[0], big[0]])
	assert_lt(small[0], 10.0)
	assert_lte(big[0], small[0])
	assert_eq([small[1], big[1]], [0, 0], "no division lost")
