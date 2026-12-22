class_name SetFrontCommand
extends RefCounted
## Gives an army a front against a neighbouring country, or ends it with an empty enemy (ADR-022). Giving the
## front again brings back the divisions that were ordered away by hand. With a stretch, own or allied
## provinces along that border, the army covers only those (ADR-028, ADR-037).

var country: String
var army: int
var enemy: String
var stretch: Array


func _init(p_country: String, p_army: int, p_enemy: String, p_stretch: Array = []) -> void:
	country = p_country
	army = p_army
	enemy = p_enemy
	stretch = p_stretch


## False, and nothing changes, for another country's army, a stretch that isn't all on friendly ground next to the
## enemy, or without a stretch a country without a border with this one.
func apply(state: GameState) -> bool:
	if not state.armies.has(army) or state.armies[army]["owner"] != country:
		return false
	if enemy == country or not enemy.is_empty() and stretch.is_empty() and Fronts.border(state, country, enemy).is_empty():
		return false
	if not stretch.all(func(p: int) -> bool: return state.has_province(p) and Fronts.faces(state, country, enemy, p)):
		return false
	state.set_front(army, enemy, stretch)
	return true
