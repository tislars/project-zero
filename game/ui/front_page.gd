class_name FrontPage
extends Control
## A newspaper's front page: the main story with a drawing, and the headlines of the others below it. A tap closes it.

signal closed

## A tap that was already on its way when the page came up doesn't close it.
const DEAF_MSEC := 500
const MOST_OTHERS := 4

static var settings_path := "user://settings.cfg"

var _opened_at: int = 0


## Whether the player wants front pages: a choice for this device, for every game.
static func wanted() -> bool:
	var settings := ConfigFile.new()
	settings.load(settings_path)
	return settings.get_value("news", "front_pages", true)


static func set_wanted(on: bool) -> void:
	var settings := ConfigFile.new()
	settings.load(settings_path)
	settings.set_value("news", "front_pages", on)
	settings.save(settings_path)


## stories: from Press, the most important first.
func open(dateline: String, stories: Array[Dictionary]) -> void:
	$Paper/Box/Dateline.text = dateline
	$Paper/Box/Headline.text = stories[0]["headline"]
	$Paper/Box/Story/Text.text = "\n\n".join(stories[0]["lines"])
	$Paper/Box/Story/Drawing.texture = stories[0]["drawing"]
	var others: Array = stories.slice(1).map(func(story: Dictionary) -> String: return story["headline"])
	if others.size() > MOST_OTHERS:
		others = others.slice(0, MOST_OTHERS - 1) + ["%d more in the diary" % (others.size() - MOST_OTHERS + 1)]
	$Paper/Box/Others.text = "\n".join(others)
	for part: Control in [$Paper/Box/OthersRule, $Paper/Box/Others]:
		part.visible = not others.is_empty()
	_opened_at = Time.get_ticks_msec()
	visible = true


## Closes on the release: after a press the map would get the rest of the touch.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and Time.get_ticks_msec() - _opened_at > DEAF_MSEC:
		close()


func close() -> void:
	visible = false
	closed.emit()
