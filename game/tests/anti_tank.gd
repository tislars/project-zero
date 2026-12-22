class_name AntiTank
extends RefCounted
## A soft type that is strong against armour, for tests: added as data only, like a new line in data/units.yaml.


static func add(state: GameState) -> void:
	state.unit_types = state.unit_types.duplicate()
	state.unit_types["anti_tank"] = {"speed_km_day": 40.0, "target": "soft", "attack": {"soft": 2.0, "armoured": 10.0}, "defence": 3.0}
	state._km_per_hour["anti_tank"] = 40.0 / 24.0
	state._build_routers()
