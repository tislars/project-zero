class_name Hud
extends PanelContainer
## Top-right bar: the game date and the season, which open the war diary, and the speed buttons (pause, ×1 to ×5).

signal date_pressed

## So many days ahead the bar and a message say what comes.
const SEASON_AHEAD_DAYS := 7

const MONTHS: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

var clock: GameClock:
	set(value):
		clock = value
		clock.state.events.connect(_on_events)
		clock.speed_changed.connect(_on_speed_changed)
		_show_date()
		_on_speed_changed(clock.speed)

@onready var _date: Button = $Bar/Date
@onready var _speeds: Array[Button] = [$Bar/Pause, $Bar/X1, $Bar/X2, $Bar/X3, $Bar/X4, $Bar/X5]


func _ready() -> void:
	_date.icon = get_theme_icon("arrow", "OptionButton")
	_date.pressed.connect(func() -> void: date_pressed.emit())
	for i: int in _speeds.size():
		_speeds[i].pressed.connect(func() -> void: clock.speed = i)


static func format_date(game_hour: int) -> String:
	return "%s, %02d:00" % [format_day(game_hour), GameState.date_of(game_hour)["hour"]]


static func format_day(game_hour: int) -> String:
	var date: Dictionary = GameState.date_of(game_hour)
	return "%d %s %d" % [date["day"], MONTHS[date["month"] - 1], date["year"]]


func _show_date() -> void:
	_date.text = "%s\n%s" % [format_date(clock.state.hour), season_text(clock.state)]


## "Mud until 1 Dec", and in the last week "Winter in 5 days".
static func season_text(state: GameState) -> String:
	var days: int = ceili((state.season_ends - state.hour) / 24.0)
	if days > SEASON_AHEAD_DAYS:
		var day: String = format_day(state.season_ends)
		return "%s until %s" % [state.season.capitalize(), day.left(day.rfind(" "))]
	return "%s in %s" % [Seasons.at(state.season_ends).capitalize(), "1 day" if days == 1 else "%d days" % days]


func _on_events(list: Array[Dictionary]) -> void:
	for event: Dictionary in list:
		if event["type"] == "time_changed":
			_show_date()


func _on_speed_changed(speed: int) -> void:
	for i: int in _speeds.size():
		_speeds[i].button_pressed = i == speed
