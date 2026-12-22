class_name AssignArmyCommand
extends RefCounted
## Puts divisions of one country together in a new army, into an existing one, or out of any army (ADR-022).

const NEW_ARMY := 0
const NO_ARMY := -1

var country: String
var units: Array
var army: int


func _init(p_country: String, p_units: Array, p_army: int = NEW_ARMY) -> void:
	country = p_country
	units = p_units
	army = p_army


## False, and nothing changes, without divisions, or when a division or the army isn't this country's.
func apply(state: GameState) -> bool:
	if units.is_empty() or not units.all(func(id: int) -> bool: return state.units.has(id) and state.units[id]["owner"] == country):
		return false
	if army > NEW_ARMY and (not state.armies.has(army) or state.armies[army]["owner"] != country):
		return false
	if army < NO_ARMY:
		return false
	state.assign_army(country, units, army)
	return true
