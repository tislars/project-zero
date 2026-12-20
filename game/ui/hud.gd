class_name Hud
extends PanelContainer
## Top-right bar: the game date and the speed buttons (pause, ×1 to ×5).

const MONTHS: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

var clock: GameClock:
	set(value):
		clock = value
		clock.state.events.connect(_on_events)
		clock.speed_changed.connect(_on_speed_changed)
		_date.text = format_date(clock.state.hour)
		_on_speed_changed(clock.speed)

@onready var _date: Label = $Bar/Date
@onready var _speeds: Array[Button] = [$Bar/Pause, $Bar/X1, $Bar/X2, $Bar/X3, $Bar/X4, $Bar/X5]


func _ready() -> void:
	for i: int in _speeds.size():
		_speeds[i].pressed.connect(func() -> void: clock.speed = i)


static func format_date(game_hour: int) -> String:
	var date: Dictionary = GameState.date_of(game_hour)
	return "%d %s %d, %02d:00" % [date["day"], MONTHS[date["month"] - 1], date["year"], date["hour"]]


func _on_events(list: Array[Dictionary]) -> void:
	for event: Dictionary in list:
		if event["type"] == "time_changed":
			_date.text = format_date(event["hour"])


func _on_speed_changed(speed: int) -> void:
	for i: int in _speeds.size():
		_speeds[i].button_pressed = i == speed
