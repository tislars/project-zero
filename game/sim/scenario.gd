class_name Scenario
extends RefCounted
## A starting position built by tools/build_map.py from data/scenario_1939.yaml: wars and divisions.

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
