class_name ArmyBar
extends ScrollContainer
## Down the right edge: a button for each of the player's armies, lit up while that army is selected.

signal tapped(army: int)

const ROW_HEIGHT := 80.0
const BOTTOM_MARGIN := 24.0
const STRIPE_WIDTH := 10.0
## The inks of a staff map and one white, told apart from each other, the country colours and the borders; armies past the last start over.
const COLOURS: Array[Color] = [
	Color("#9c2a1e"), Color("#23456e"), Color("#2f5a35"), Color("#5b3a66"),
	Color("#b0750f"), Color("#17696c"), Color("#a83a6a"), Color("#efe6cb"),
]

var state: GameState:
	set(value):
		state = value
		state.events.connect(_on_events)
		refresh()
## The selected army; 0 for none.
var selected: int = 0:
	set(value):
		selected = value
		for army: int in _buttons:
			_buttons[army].set_pressed_no_signal(army == selected)
## How much of the screen's bottom to leave free.
var bottom_margin: float = BOTTOM_MARGIN:
	set(value):
		bottom_margin = value
		_fit()
var _buttons: Dictionary[int, Button] = {}

@onready var _list: Control = $List


## The colour of an army's stripe in the bar and of its front line on the map.
static func colour(army: int) -> Color:
	return COLOURS[(army - 1) % COLOURS.size()]


func _ready() -> void:
	get_viewport().size_changed.connect(_fit)


## Keeps the buttons of armies that are still there, so a finger on one doesn't lose its tap.
func refresh() -> void:
	var armies: Array = state.armies.keys().filter(func(army: int) -> bool: return not state.player.is_empty() and state.armies[army]["owner"] == state.player)
	for army: int in _buttons.keys():
		if not armies.has(army):
			_buttons[army].queue_free()
			_buttons.erase(army)
	for army: int in armies:
		if not _buttons.has(army):
			_add_button(army)
		_buttons[army].text = "%s (%d)" % [state.armies[army]["name"], state.armies[army]["units"].size()]
	selected = selected
	visible = not _buttons.is_empty()
	_fit()


func _add_button(army: int) -> void:
	var button := Button.new()
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.mouse_filter = Control.MOUSE_FILTER_PASS  # so a drag over the buttons scrolls the list
	button.add_theme_font_size_override("font_size", 24)
	for colour: String in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(colour, MapUnits.HIGHLIGHT)
	button.pressed.connect(func() -> void: tapped.emit(army))
	var stripe := ColorRect.new()
	stripe.color = colour(army)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stripe.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	stripe.offset_right = STRIPE_WIDTH
	button.add_child(stripe)
	_list.add_child(button)
	_buttons[army] = button


## As tall as its buttons, so the map under the rest stays tappable, and scrolling when they don't fit.
func _fit() -> void:
	size.y = minf(_buttons.size() * ROW_HEIGHT, get_viewport_rect().size.y - position.y - bottom_margin)


func _on_events(list: Array[Dictionary]) -> void:
	if list.any(func(event: Dictionary) -> bool: return event["type"] == "armies_changed"):
		refresh()
