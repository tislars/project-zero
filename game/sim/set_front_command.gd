class_name SetFrontCommand
extends RefCounted
## Gives an army a front against a neighbouring country, or ends it with an empty enemy (ADR-022). Giving the
## front again brings back the divisions that were ordered away by hand.

var country: String
var army: int
var enemy: String


func _init(p_country: String, p_army: int, p_enemy: String) -> void:
	country = p_country
	army = p_army
	enemy = p_enemy


## False, and nothing changes, for another country's army or a country without a border with this one.
func apply(state: GameState) -> bool:
	if not state.armies.has(army) or state.armies[army]["owner"] != country:
		return false
	if not enemy.is_empty() and (enemy == country or Fronts.border(state, country, enemy).is_empty()):
		return false
	state.set_front(army, enemy)
	return true
