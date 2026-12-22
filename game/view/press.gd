class_name Press
extends RefCounted
## Writes the stories on the front page: what happened, in the plain words of a newspaper of the time.

const WITH_ARTICLE: Array[String] = ["GBR", "NLD"]
const TOWN := preload("res://data/terrain_art.png")
## The church and houses in terrain_art.png.
const TOWN_CELL := Vector2(1, 4)

var _state: GameState
## Country tag -> its name.
var _names: Dictionary[String, String] = {}
var _provinces: ProvinceIndex


func _init(state: GameState, provinces: ProvinceIndex, countries: Array) -> void:
	_state = state
	_provinces = provinces
	for country: Dictionary in countries:
		_names[country["tag"]] = country["name"]


## The stories that came with these notes, each {headline, lines, drawing}: first what befell the player's own
## country, then capitulations, capitals and wars.
func stories(notes: Array) -> Array[Dictionary]:
	var order: Array[String] = ["defeated", "capital", "war"]
	var rank: Callable = func(note: Dictionary) -> int:
		return order.find(note["type"]) + (0 if note.get("target", note.get("country")) == _state.player else order.size())
	var sorted: Array = notes.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return [rank.call(a), notes.find(a)] < [rank.call(b), notes.find(b)])
	var result: Array[Dictionary] = []
	for note: Dictionary in sorted:
		result.append(note["story"])
	return result


## What the paper writes about a note from the news, as things stand now.
func story(note: Dictionary) -> Dictionary:
	match note["type"]:
		"capital":
			return {
				"headline": "%s falls to %s" % [_city(note["country"]), _name(note["by"])],
				"lines": ["The capital of %s is in the hands of %s." % [_name(note["country"]), _name(note["by"])],
					"The country can fight on while it holds more than half of its provinces."],
				"drawing": _cut(TOWN, TOWN_CELL, Vector2.ONE * MapTerrain.CELL),
			}
		"defeated":
			return {
				"headline": _first_up("%s capitulates" % _name(note["country"])),
				"lines": ["With %s and at least half of its provinces lost, the country gives up the fight." % _city(note["country"]),
					"Its divisions are disbanded and its provinces pass to the victors."],
				"drawing": _unit("infantry_small"),
			}
		_:
			return {
				"headline": _first_up("%s declares war on %s" % [_name(note["attacker"]), _name(note["target"])]),
				"lines": [_first_line_of_war(note), _friends(note["target"])],
				"drawing": _unit("artillery"),
			}


func _first_line_of_war(note: Dictionary) -> String:
	if note["target"] == _state.player:
		return _first_up("%s is now our enemy, and its divisions may cross our border." % _name(note["attacker"]))
	if note["attacker"] == _state.player:
		return "Our divisions may now cross the border."
	return "Until today the two countries were at peace."


func _friends(country: String) -> String:
	var friends: Array = _names.keys().filter(func(tag: String) -> bool: return _state.allied(country, tag)).map(_name)
	if friends.is_empty():
		return _first_up("%s has no allies." % _name(country))
	var list: String = friends[0] if friends.size() == 1 else ", ".join(friends.slice(0, -1)) + " and " + friends[-1]
	return _first_up("%s is on the side of %s." % [_name(country), list])


func _name(country: String) -> String:
	return "the " + _names[country] if country in WITH_ARTICLE else _names[country]


func _city(country: String) -> String:
	return _provinces.get_province(_state.capitals[country])["name"]


func _first_up(text: String) -> String:
	return text[0].to_upper() + text.substr(1)


func _unit(type: String) -> AtlasTexture:
	return _cut(MapUnits.ART, MapUnits.CELLS[type], MapUnits.CELL * MapUnits.ART_SCALE)


func _cut(sheet: Texture2D, cell: Vector2, size: Vector2) -> AtlasTexture:
	var result := AtlasTexture.new()
	result.atlas = sheet
	result.region = Rect2(cell * size, size)
	return result
