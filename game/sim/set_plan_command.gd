class_name SetPlanCommand
extends RefCounted
## Sets the provinces an army is to attack, in order (ADR-022); an empty list drops the plan.

var country: String
var army: int
var targets: Array


func _init(p_country: String, p_army: int, p_targets: Array) -> void:
	country = p_country
	army = p_army
	targets = p_targets


## False, and nothing changes, unless the army is this country's and has a front, and every target is held by
## the country across it and can be reached from friendly ground or an earlier target. The start of the current
## plan is always fine, so targets can be dropped after the front has moved.
func apply(state: GameState) -> bool:
	if not state.armies.has(army) or state.armies[army]["owner"] != country or state.armies[army]["front"].is_empty():
		return false
	if targets == state.armies[army]["plan"].slice(0, targets.size()):
		state.set_plan(army, targets)
		return true
	var reached: Dictionary = {}
	for target: int in targets:
		if reached.has(target) or not state.has_province(target) or state.controller_of(target) != state.armies[army]["front"]:
			return false
		if not state.neighbours(target).any(func(n: int) -> bool: return reached.has(n) or state.is_behind_front(n, state.armies[army])):
			return false
		reached[target] = true
	state.set_plan(army, targets)
	return true
