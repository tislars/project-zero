class_name DeclareWarCommand
extends RefCounted
## One country declares war on another.

var attacker: String
var target: String


func _init(p_attacker: String, p_target: String) -> void:
	attacker = p_attacker
	target = p_target


## False, and nothing changes, for an unknown country, a country itself, a war that already exists, or an ally while
## divisions of one are on the other's ground (ADR-037).
func apply(state: GameState) -> bool:
	if not state.has_country(attacker) or not state.has_country(target) or attacker == target or state.at_war(attacker, target) or guests(state, attacker, target):
		return false
	state.declare_war(attacker, target)
	return true


## Whether these countries are allies and divisions of one are on the other's ground. A war would leave them behind
## the front, so they have to go first.
static func guests(state: GameState, a: String, b: String) -> bool:
	return state.allied(a, b) and state.units.values().any(func(unit: Dictionary) -> bool:
		var holder: String = state.controller_of(unit["province"])
		return unit["owner"] == a and holder == b or unit["owner"] == b and holder == a)
