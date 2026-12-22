class_name RunPlanCommand
extends RefCounted
## Starts or stops an army's attack plan (ADR-022). Stopping keeps the plan; divisions already fighting go on
## until they win or it turns hopeless.

var country: String
var army: int
var start: bool


func _init(p_country: String, p_army: int, p_start: bool) -> void:
	country = p_country
	army = p_army
	start = p_start


## False, and nothing changes, for another country's army, a start without a plan or a war, or no change.
func apply(state: GameState) -> bool:
	if not state.armies.has(army) or state.armies[army]["owner"] != country or state.armies[army]["attacking"] == start:
		return false
	if start and (state.armies[army]["plan"].is_empty() or not state.at_war(country, state.armies[army]["front"])):
		return false
	state.run_plan(army, start)
	return true
