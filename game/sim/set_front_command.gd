class_name SetFrontCommand
extends RefCounted
## Gives an army a front against a neighbouring country, or ends it with an empty enemy (ADR-022). Giving the
## front again brings back the divisions that were ordered away by hand. With a stretch, own provinces along that
## border, the army covers only those (ADR-028).

var country: String
var army: int
var enemy: String
var stretch: Array


func _init(p_country: String, p_army: int, p_enemy: String, p_stretch: Array = []) -> void:
	country = p_country
	army = p_army
	enemy = p_enemy
	stretch = p_stretch


## False, and nothing changes, for another country's army, a country without a border with this one, or a stretch
## that isn't all on that border.
func apply(state: GameState) -> bool:
	if not state.armies.has(army) or state.armies[army]["owner"] != country:
		return false
	var border: Array[int] = Fronts.border(state, country, enemy)
	if not enemy.is_empty() and (enemy == country or border.is_empty()) or not stretch.all(border.has):
		return false
	state.set_front(army, enemy, stretch)
	return true
