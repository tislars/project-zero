class_name ResourceBar
extends PanelContainer
## Under the HUD: the player's manpower, steel and oil in stock, with what each earns a day.

const NAMES: Dictionary[String, String] = {"manpower": "Manpower", "steel": "Steel", "oil": "Oil"}

var state: GameState:
	set(value):
		state = value
		state.events.connect(_on_events)
		refresh()

@onready var _text: Label = $Text


static func format(stock: Dictionary, income: Dictionary) -> String:
	var parts: Array[String] = []
	for resource: String in NAMES:
		parts.append("%s %d (+%d)" % [NAMES[resource], floori(stock[resource]), roundi(income[resource])])
	return "    ".join(parts)


func refresh() -> void:
	visible = not state.player.is_empty()
	if visible:
		_text.text = format(state.stockpile(state.player), state.daily_income(state.player))


func _on_events(list: Array[Dictionary]) -> void:
	for event: Dictionary in list:
		if event["type"] in ["resources_changed", "controller_changed"]:
			refresh()
			return
