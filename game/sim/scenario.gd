class_name Scenario
extends RefCounted
## A starting position built by tools/build_map.py from data/scenario_1939.yaml: wars, war aims, objectives,
## divisions, daily imports and stockpiles.

const DEFAULT_STOCK_DAYS := 3.0
const MINIMUM_INFANTRY := 2

const PATH_1939 := "res://data/scenario_1939.json"


static func load_from(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


## Divisions spawn in file order through SpawnUnitCommand, so their IDs are the same every game.
static func apply(scenario: Dictionary, state: GameState) -> void:
	for pair: Array in scenario["wars"]:
		var declared: bool = DeclareWarCommand.new(pair[0], pair[1]).apply(state)
		assert(declared, "scenario war can't be declared: %s" % [pair])
	for division: Dictionary in scenario["divisions"]:
		var spawned: bool = SpawnUnitCommand.new(division["owner"], int(division["province"]), division["type"]).apply(state)
		assert(spawned, "scenario division can't spawn: %s" % division)
	state.aims = scenario.get("aims", {}).duplicate(true)
	for country: String in scenario.get("objectives", {}):
		state.objectives[country] = Objectives.from_scenario(scenario["objectives"][country])
	var imports: Dictionary = scenario.get("imports", {})
	var stocks: Dictionary = scenario.get("stockpiles", {})
	var infantry: Dictionary = state.unit_types["infantry"]["cost"]
	for country: String in state.country_tags():
		state.imports[country] = imports.get(country, {}).duplicate()
	for country: String in state.country_tags():
		var stock: Dictionary = {"manpower": 0.0, "steel": 0.0, "oil": 0.0}
		if stocks.has(country):
			for resource: String in stocks[country]:
				stock[resource] = float(stocks[country][resource])
		else:
			# ADR-019: three days of income, and at least enough for two infantry divisions.
			var income: Dictionary = state.daily_income(country)
			for resource: String in stock:
				stock[resource] = maxf(DEFAULT_STOCK_DAYS * income[resource], MINIMUM_INFANTRY * infantry.get(resource, 0.0))
		state.stockpiles[country] = stock
