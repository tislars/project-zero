extends GutTest
## Every test plays a healthy game, breaks one rule on purpose and expects `make simulate`'s check to name it.

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const SOUTH := 3
const EAST := 4

var _provinces: ProvinceIndex
var _state: GameState
var _rules: RuleCheck


## NLD in West at war with BEL in South, each with one division; NLD's 1 marches on South in army 1.
func before_each() -> void:
	_provinces = ProvinceIndex.load_from(FIXTURE)
	_state = GameState.create(_provinces, ["NLD", "BEL", "DEU"] as Array[String], 1)
	_state.set_owner(SOUTH, "BEL")
	_state.set_controller(SOUTH, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(_state)
	SpawnUnitCommand.new("NLD", WEST).apply(_state)
	SpawnUnitCommand.new("BEL", SOUTH).apply(_state)
	AssignArmyCommand.new("NLD", [1]).apply(_state)
	MoveUnitCommand.new(1, SOUTH).apply(_state)
	_rules = RuleCheck.new(_provinces)


func _play(hours: int) -> void:
	for i: int in hours:
		_state.tick()
		_rules.check(_state)


func _assert_caught(parts: Array) -> void:
	assert_eq(_rules.broken.size(), 1, "one line: %s" % [_rules.broken])
	for part: String in parts:
		assert_string_contains("".join(_rules.broken), part)


func test_a_march_and_a_battle_to_the_end_break_no_rule() -> void:
	_play(24 * 10)
	assert_eq(_rules.broken, [] as Array[String])
	assert_gt(_rules.longest_battle, 10, "there was a battle")
	assert_false(_state.units.has(1), "and it was lost")


func test_a_battle_broken_off_breaks_no_rule() -> void:
	_play(40)
	assert_true(_state.attacking(1))
	RetreatCommand.new("NLD", SOUTH).apply(_state)
	_play(48)
	assert_eq(_rules.broken, [] as Array[String])


func test_knows_where_divisions_are() -> void:
	for i: int in 24 * 4:
		if i == 45:
			RetreatCommand.new("NLD", SOUTH).apply(_state)
		_play(1)
		for id: int in _state.units:
			var expected: Dictionary = _state.unit_leg(id)
			var leg: Dictionary = _rules._leg(_state, id)
			if leg["from"] != expected["from"] or leg["to"] != expected["to"] or not is_equal_approx(leg["fraction"], expected["fraction"]):
				fail_test("hour %d, division %d: %s instead of %s" % [_state.hour, id, leg, expected])
	assert_eq(_state.unit_leg(1)["to"], WEST, "it has been there and back")


func test_catches_a_jump_along_the_leg() -> void:
	_play(10)
	_state.units[1]["progress_km"] += 5.0
	_play(5)
	_assert_caught(["hour 11, division 1 (NLD) moved 6.7 km in an hour"])


func test_catches_a_jump_to_another_province() -> void:
	_play(10)
	_state.units[2]["province"] = EAST
	_play(1)
	_assert_caught(["hour 11, division 2 (BEL) moved", "from South (3) to East (4)"])


func test_catches_a_division_left_on_closed_ground() -> void:
	_state.units[2]["province"] = WEST
	_state.set_controller(WEST, "DEU")
	_state.units[1]["route"] = []
	_state.units[2]["province"] = SOUTH
	_state.units[1]["progress_km"] = 0.0
	_play(5)
	_assert_caught(["hour 1, division 1 (NLD) stands on closed ground in West (1)"])


func test_shelling_breaks_no_rule_and_a_gun_on_enemy_ground_is_caught() -> void:
	SpawnUnitCommand.new("NLD", WEST, "artillery").apply(_state)
	assert_true(MoveUnitCommand.new(3, SOUTH).apply(_state))
	_play(24)
	assert_lt(_state.units[2]["strength"], 100.0, "it was shelled")
	assert_eq(_rules.broken, [] as Array[String])
	_state = GameState.create(_provinces, ["NLD", "BEL"] as Array[String], 1)
	_state.set_controller(SOUTH, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(_state)
	SpawnUnitCommand.new("NLD", SOUTH, "artillery").apply(_state)
	_rules = RuleCheck.new(_provinces)
	_play(1)
	_assert_caught(["division 1 (NLD) stands on closed ground in South (3)"])


func test_a_division_without_a_way_home_may_stand_on_closed_ground() -> void:
	for province: int in [WEST, 2, EAST, 5]:
		_state.set_controller(province, "DEU")
	_state.units[1]["route"] = []
	_state.units[1]["progress_km"] = 0.0
	_play(1)
	assert_eq(_rules.broken, [] as Array[String])


func test_catches_a_march_that_gets_no_closer() -> void:
	for i: int in 24 * 4:
		_play(1)
		_state.units[1]["progress_km"] = 1.0
	_assert_caught(["division 1 (NLD) marches to South (3) but got no closer in 72 hours"])


func test_a_longer_way_round_ground_the_enemy_took_is_no_stall() -> void:
	for lost: bool in [true, false]:
		before_each()
		_state.set_owner(SOUTH, "NLD")
		_state.set_controller(SOUTH, "NLD")
		_state.units.erase(2)
		_state.units[1]["route"] = [SOUTH, EAST]
		_state.hour = 0
		_rules.check(_state)
		if lost:
			_state.set_controller(SOUTH, "BEL")
		_state.units[1]["route"] = [2, EAST]  # by North, which is longer
		_state.hour = RuleCheck.MAX_STALL_HOURS
		_rules.check(_state)
		assert_eq(_rules.broken.size(), 0 if lost else 1, "%s" % [_rules.broken])


func test_catches_impossible_strength_and_stock() -> void:
	_state.units[2]["strength"] = 101.0
	_rules.check(_state)
	_assert_caught(["division 2 (BEL) has strength 101"])
	_rules = RuleCheck.new(_provinces)
	_state.units[2]["strength"] = 100.0
	_state.stockpiles["NLD"] = {"steel": -1.0}
	_rules.check(_state)
	_assert_caught(["NLD has -1.0 steel"])


func test_catches_a_battle_between_countries_at_peace_or_with_the_dead() -> void:
	_play(40)
	_state._battles[SOUTH]["defenders"] = [2, 9]
	_rules.check(_state)
	_assert_caught(["battle for South (3) names division 9, which is gone"])
	_rules = RuleCheck.new(_provinces)
	_state._battles[SOUTH]["defenders"] = [2]
	_state._wars.clear()
	_rules.check(_state)
	_assert_caught(["battle for South (3) has division 1 (NLD) without an enemy"])


func test_catches_a_battle_that_never_ends() -> void:
	for i: int in 24 * 63:
		_play(1)
		for id: int in _state.units:
			_state.units[id]["strength"] = 100.0
	_assert_caught(["battle for South (3) lasts more than 1440 hours"])


func test_a_game_is_stuck_after_two_months_but_not_while_a_battle_drags_on() -> void:
	assert_false(_rules.is_stuck(RuleCheck.STUCK_HOURS - 1, 0))
	assert_true(_rules.is_stuck(RuleCheck.STUCK_HOURS, 0))
	assert_false(_rules.is_stuck(RuleCheck.STUCK_HOURS, 1), "a province changed hands since")
	while not _rules.is_stuck(_state.hour, 0) and _state.hour < 24 * 100:
		_play(1)
		for id: int in _state.units:
			_state.units[id]["strength"] = 100.0
		if not _rules.broken.is_empty():
			break
	_assert_caught(["battle for South (3) lasts more than 1440 hours"])


func test_catches_artillery_and_scouts_among_the_attackers() -> void:
	SpawnUnitCommand.new("NLD", WEST, "artillery").apply(_state)
	SpawnUnitCommand.new("NLD", WEST, "armoured_car").apply(_state)
	_play(40)
	assert_true(_state.attacking(1))
	for id: int in [3, 4]:
		_rules = RuleCheck.new(_provinces)
		_state._battles[SOUTH]["attackers"] = [1, id]
		_rules.check(_state)
		_assert_caught(["battle for South (3) has artillery or scouts among the attackers: division %d (NLD)" % id])


func test_scouts_among_the_enemy_break_no_rule_but_further_in_they_do() -> void:
	SpawnUnitCommand.new("NLD", WEST, "armoured_car").apply(_state)
	MoveUnitCommand.new(3, SOUTH).apply(_state)
	_play(31)
	assert_true(_state.scouting(3))
	_play(24 * 5)
	assert_eq(_rules.broken, [] as Array[String])
	_state.set_controller(EAST, "BEL")
	_state.set_controller(2, "BEL")
	_state.units[3]["province"] = EAST
	_state.units[3]["route"] = []
	_state.units[3]["progress_km"] = 0.0
	_rules.check(_state)
	assert_string_contains("".join(_rules.broken), "division 3 (NLD) stands on closed ground in East (4)")


func test_catches_an_army_with_a_dead_division_or_an_unknown_target() -> void:
	_state.armies[1]["units"] = [1, 9]
	_rules.check(_state)
	_assert_caught(["army 1 (NLD) names division 9"])
	_rules = RuleCheck.new(_provinces)
	_state.armies[1]["units"] = [1]
	_state.armies[1]["plan"] = [99]
	_rules.check(_state)
	_assert_caught(["army 1 (NLD) has an unknown province in its plan"])


func test_names_the_division_that_differs_between_two_games() -> void:
	var before: Dictionary = _state.units.duplicate(true)
	assert_eq(RuleCheck.difference(before, _state.units), "")
	_state.units[2]["strength"] = 99.0
	assert_string_starts_with(RuleCheck.difference(before, _state.units), "division 2 is ")
	_state.units.erase(2)
	assert_eq(RuleCheck.difference(before, _state.units), "division 2 is gone")


func test_catches_guns_left_alone_on_taken_ground() -> void:
	_state.set_controller(SOUTH, "NLD")
	_state.units.erase(2)
	SpawnUnitCommand.new("NLD", WEST).apply(_state)
	_state.set_route(3, PackedInt32Array([WEST, SOUTH]))  # a division on its way is no company yet
	_state.units[1]["route"] = []
	var gun: int = _state.add_unit("NLD", SOUTH, "artillery")
	AssignArmyCommand.new("NLD", [gun]).apply(_state)
	_state.set_owner(EAST, "BEL")
	_state.set_controller(EAST, "BEL")
	_state.armies[2]["front"] = "BEL"
	_rules.check(_state)
	_state.hour += RuleCheck.MAX_ALONE_HOURS - 1
	_rules.check(_state)
	assert_eq(_rules.broken, [] as Array[String])
	_state.hour += 80 - RuleCheck.MAX_ALONE_HOURS + 1  # as long as the way to West takes
	_rules.check(_state)
	assert_false("".join(_rules.broken).contains("alone"))
	_state._km_per_hour["artillery"] *= 3.0  # now West is near, and only the attack gives more than MAX_ALONE_HOURS
	_state.units[gun]["shelling"] = EAST
	_state.armies[2]["plan"] = [EAST]
	_state.armies[2]["attacking"] = true
	_rules = RuleCheck.new(_provinces)
	_rules.check(_state)
	_state.hour += RuleCheck.MAX_ALONE_SHELLING_HOURS - 1
	_rules.check(_state)
	assert_false("".join(_rules.broken).contains("alone"), "they may stay for the attack")
	_state.hour += 1
	_rules.check(_state)
	assert_string_contains("".join(_rules.broken), "division %d (NLD) is alone on taken ground in South (3)" % gun)
