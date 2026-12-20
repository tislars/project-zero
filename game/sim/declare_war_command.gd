class_name DeclareWarCommand
extends RefCounted
## One country declares war on another.

var attacker: String
var target: String


func _init(p_attacker: String, p_target: String) -> void:
	attacker = p_attacker
	target = p_target


## False, and nothing changes, for an unknown country, a country itself, or a war that already exists.
func apply(state: GameState) -> bool:
	if not state.has_country(attacker) or not state.has_country(target) or attacker == target or state.at_war(attacker, target):
		return false
	state.declare_war(attacker, target)
	return true
