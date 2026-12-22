extends GutTest
## Soft and armoured targets, and strength ratings that look at who is on the other side (ADR-032).

const FIXTURE := "res://tests/fixtures/route_graph.json"
const WEST := 1
const NORTH := 2
const SOUTH := 3
const TYPES: Array[String] = ["infantry", "armour", "anti_tank"]
const TERRAINS: Array[String] = ["plains", "forest", "hills", "mountains", "city"]


## Dutch divisions in West, Belgian ones in South, at war.
func _state(attackers: Array, defenders: Array) -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	state.fog = false
	state.set_owner(SOUTH, "BEL")
	state.set_controller(SOUTH, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	for unit_type: String in attackers:
		state.add_unit("NLD", WEST, unit_type)
	for unit_type: String in defenders:
		state.add_unit("BEL", SOUTH, unit_type)
	return state


func _damage(state: GameState, attackers: Array, defenders: Array) -> Dictionary:
	var strengths: Dictionary = {}
	for id: int in state.units:
		strengths[id] = state.units[id]["strength"]
	return state.battle_damage(SOUTH, attackers, defenders, strengths)


func test_each_target_takes_damage_at_the_number_for_its_kind() -> void:
	var state: GameState = _state(["infantry", "anti_tank"], ["infantry", "armour"])
	var damage: Dictionary = _damage(state, [1, 2], [3, 4])
	# Attack 4 + 2 on soft and 3 + 10 on armoured, the guns' at 40%, spread over two; defence 4 and 3, dug in.
	assert_almost_eq(damage[3], 4.8 * 4.0 / 2.0 / (4.0 * 1.25), 0.0001)
	assert_almost_eq(damage[4], 7.0 * 4.0 / 2.0 / (3.0 * 1.25), 0.0001)
	# The defenders fire 4 + 8 at soft targets.
	assert_almost_eq(damage[1], 12.0 * 4.0 / 2.0 / 4.0, 0.0001)
	assert_almost_eq(damage[2], 12.0 * 4.0 / 2.0 / 3.0, 0.0001)


func test_attackers_take_damage_at_the_number_for_their_kind() -> void:
	var state: GameState = _state(["infantry", "armour"], ["anti_tank"])
	var damage: Dictionary = _damage(state, [1, 2], [3])
	assert_almost_eq(damage[1], 2.0 * 4.0 / 2.0 / 4.0, 0.0001)
	assert_almost_eq(damage[2], 10.0 * 4.0 / 2.0 / 3.0, 0.0001)


func test_a_rating_depends_on_who_is_on_the_other_side() -> void:
	var state: GameState = _state(["infantry", "armour"], ["infantry"])
	var infantry: Dictionary = state.opposition(Odds.garrison(state, SOUTH, "NLD"))
	assert_eq(state.attack_power(1, SOUTH, infantry), 4.0)
	assert_gt(state.attack_power(2, SOUTH, infantry), 4.0, "armour beats infantry")
	state = _state(["infantry", "armour"], ["anti_tank"])
	var guns: Dictionary = state.opposition(Odds.garrison(state, SOUTH, "NLD"))
	assert_gt(state.attack_power(1, SOUTH, guns), state.attack_power(2, SOUTH, guns), "but not anti-tank guns")
	state = _state(["infantry", "armour"], ["infantry", "anti_tank"])
	var mixed: Dictionary = state.opposition(Odds.garrison(state, SOUTH, "NLD"))
	assert_between(state.attack_power(2, SOUTH, mixed), state.attack_power(2, SOUTH, guns), state.attack_power(2, SOUTH, infantry))


func test_an_unknown_enemy_counts_as_infantry() -> void:
	var state: GameState = _state(["infantry", "armour", "anti_tank"], ["infantry"])
	var infantry: Dictionary = state.opposition(Odds.garrison(state, SOUTH, "NLD"))
	var unknown: Dictionary = state.opposition([])
	for id: int in [1, 2, 3]:
		assert_eq(state.attack_power(id, SOUTH, unknown), state.attack_power(id, SOUTH, infantry))


## Every group of up to this many divisions.
func _groups(most: int) -> Array:
	var result: Array = []
	var last: Array = [[]]
	for size: int in most:
		var next: Array = []
		for group: Array in last:
			for type: String in TYPES:
				if group.is_empty() or TYPES.find(type) >= TYPES.find(group.back()):
					next.append(group + [type])
		result.append_array(next)
		last = next
	return result


func _attackers(state: GameState) -> Array:
	return state.units.keys().filter(func(id: int) -> bool: return state.units[id]["route"] == [SOUTH])


func test_a_plan_attacks_exactly_when_the_player_sees_good_odds() -> void:
	for terrain: String in TERRAINS:
		var attacks := 0
		for attackers: Array in _groups(3):
			for defenders: Array in _groups(2):
				var state: GameState = _state(attackers, defenders)
				state._provinces.get_province(SOUTH)["terrain"] = terrain
				AssignArmyCommand.new("NLD", range(1, attackers.size() + 1)).apply(state)
				state.armies[1]["front"] = "BEL"
				SetPlanCommand.new("NLD", 1, [SOUTH]).apply(state)
				var odds: String = Odds.of_plan(state, 1)[SOUTH]["odds"]
				RunPlanCommand.new("NLD", 1, true).apply(state)
				if _attackers(state).is_empty() == (odds == "good"):
					fail_test("%s on %s, %s: %s" % [attackers, defenders, terrain, odds])
				attacks += 0 if _attackers(state).is_empty() else 1
		assert_between(attacks, 1, 19 * 9 - 1, terrain)


func test_the_ai_attacks_exactly_when_the_odds_are_strong() -> void:
	for terrain: String in TERRAINS:
		var attacks := 0
		for attackers: Array in _groups(3):
			for defenders: Array in _groups(2):
				var state: GameState = _state(attackers, defenders)
				state._provinces.get_province(SOUTH)["terrain"] = terrain
				state.set_owner(SOUTH, "NLD")
				state.player = "BEL"
				var all: Dictionary = Odds.choices(state, range(1, attackers.size() + 1))[SOUTH]
				Ai.run(state)
				var sent: Array = _attackers(state)
				var odds: Dictionary = all if sent.is_empty() else Odds.at(state, SOUTH, "NLD")
				if sent.is_empty() == Odds.is_strong(odds):
					fail_test("%s of %s on %s, %s: %s" % [sent, attackers, defenders, terrain, odds["attackers_left"]])
				attacks += 0 if sent.is_empty() else 1
		assert_between(attacks, 1, 19 * 9 - 1, terrain)


func test_a_plan_does_not_send_armour_into_anti_tank_guns() -> void:
	for case: Array in [[["infantry"], true], [["infantry", "anti_tank"], false]]:
		var state: GameState = _state(["armour"], case[0])
		AssignArmyCommand.new("NLD", [1]).apply(state)
		SetFrontCommand.new("NLD", 1, "BEL").apply(state)
		state.units[1]["route"] = []
		SetPlanCommand.new("NLD", 1, [SOUTH]).apply(state)
		RunPlanCommand.new("NLD", 1, true).apply(state)
		assert_eq(state.units[1]["route"] == [SOUTH], case[1], "%s" % [case[0]])
		assert_eq(state.armies[1]["attacking"], case[1], "it halts when too weak")


func test_the_ai_picks_the_attackers_that_suit_the_enemy() -> void:
	for case: Array in [["anti_tank", [2, 3]], ["infantry", [1, 2]]]:
		var state: GameState = _state(["armour", "infantry", "infantry", "infantry"], [case[0]])
		state.set_owner(SOUTH, "NLD")
		state.capitals["NLD"] = NORTH
		state.ai_enabled = true
		state.player = "BEL"
		for i: int in Ai.EVERY_HOURS:
			state.tick()
		var sent: Array = [1, 2, 3, 4].filter(func(id: int) -> bool: return state.units[id]["route"] == [SOUTH])
		assert_eq(sent, case[1], "against %s" % case[0])


func test_a_threat_depends_on_who_holds_the_front() -> void:
	var state: GameState = _state(["infantry", "armour"], ["anti_tank"])
	assert_eq(Ai.threat(state, "NLD", ["BEL"], [1])[WEST], Ai.FRONT_THREAT + 2.0 / 4.0)
	assert_eq(Ai.threat(state, "NLD", ["BEL"], [2])[WEST], Ai.FRONT_THREAT + 10.0 / 4.0)
	assert_eq(Ai.threat(state, "NLD", ["BEL"], [1, 2])[WEST], Ai.FRONT_THREAT + 6.0 / 4.0)


func test_an_army_of_one_type_rates_equal_threats_equal() -> void:
	for size: int in range(1, 13):
		var state: GameState = _state([], ["infantry"])
		for i: int in size:
			state.add_unit("NLD", WEST)
		assert_eq(Ai.threat(state, "NLD", ["BEL"], range(2, size + 2))[WEST], Ai.FRONT_THREAT + 1.0, "%d divisions" % size)
