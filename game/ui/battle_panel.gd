class_name BattlePanel
extends PanelContainer
## A battle or the attack that leads to one: both sides' divisions, why the odds are what they are and how it will
## end. In a battle of the player's own there are buttons to retreat and reinforce.

signal retreat
signal reinforce

## Odds as the player sees them -> text and colour; also for the marks on the map.
const VERDICTS: Dictionary = {
	"good": ["Good odds", Color("#7ddc6a")],
	"even": ["Even odds", Color("#ffc53d")],
	"poor": ["Poor odds", Color("#ff7a66")],
	"open": ["Undefended", Color("#7ddc6a")],
	"shell": ["Shell", Color("#ffb066")],
	"scout": ["Scout", Color("#8fd0ff")],
	"unknown": ["Not visible", Color("#b9b4a8")],
}
## Sight's sizes in words.
const SIZE_NAMES: Dictionary[int, String] = {2: "a few", 5: "several", 8: "many"}
## Lines of divisions per side that leave the bars at the top free at 1280x800, with the buttons and without.
const LINES := 5
const LINES_WITHOUT_BUTTONS := 7
const LINE_HEIGHT := 34.0

var state: GameState
## The province shown.
var province: int = 0
## Names for a province ID and a country tag, and text for a number of hours.
var place: Callable
var country_name: Callable
var duration: Callable

@onready var _title: Label = $Box/Head/Title
@onready var _odds: Label = $Box/Head/Odds
@onready var _attackers: Label = $Box/Sides/Attackers
@onready var _defenders: Label = $Box/Sides/Defenders
@onready var _why: Label = $Box/Why
@onready var _outcome: Label = $Box/Outcome
@onready var _buttons: Control = $Box/Buttons
@onready var _retreat: Button = $Box/Buttons/Retreat
@onready var _reinforce: Button = $Box/Buttons/Reinforce


func _ready() -> void:
	_retreat.pressed.connect(retreat.emit)
	_reinforce.pressed.connect(reinforce.emit)


## Shows an Odds forecast for a province, seen by this country.
func open(p_province: int, forecast: Dictionary, country: String) -> void:
	province = p_province
	var attackers: Array[String] = _owners_of(forecast["attackers"])
	var defenders: Array[String] = _owners_of(forecast["defenders"])
	var defending: bool = not attackers.has(country) and defenders.any(func(tag: String) -> bool: return tag == country or state.allied(country, tag))
	var odds: String = forecast["odds"]
	if defending:
		odds = {"good": "poor", "poor": "good"}.get(odds, odds)
	_title.text = ("Battle for %s" if state.battle_at(province) else "Attack on %s") % place.call(province)
	_odds.text = verdict(forecast, odds)
	_odds.add_theme_color_override("font_color", VERDICTS[odds][1])
	_buttons.visible = state.fights(country, province)
	var room: int = LINES if _buttons.visible else LINES_WITHOUT_BUTTONS
	room += int(maxf(get_viewport_rect().size.y - 800.0, 0.0) / LINE_HEIGHT)
	var guns_text: String = "" if forecast["guns"].is_empty() else "\n" + _guns_text(forecast["guns"])
	_attackers.text = "%s\n%s%s" % [_names(attackers, "attack"), _divisions(forecast["attackers"], state.battle_at(province), room - guns_text.count("\n")), guns_text]
	_defenders.text = "%s\n%s" % [_names(defenders, "defend"), _divisions(forecast["defenders"], true, room)]
	var why: Array[String] = []
	if forecast["terrain"] < 1.0:
		# On plains only guns that are made to defend lose anything.
		var terrain: String = state.terrain_of(province)
		why.append("%s -%d%%" % ["towed guns" if terrain == "plains" else terrain, roundi((1.0 - forecast["terrain"]) * 100)])
	if forecast["plan"] > 1.0:
		why.append("planned +%d%%" % roundi((forecast["plan"] - 1.0) * 100))
	if forecast["supply"] < 1.0:
		why.append("cut off -%d%%" % roundi((1.0 - forecast["supply"]) * 100))
	_why.text = ("" if why.is_empty() else "Attack: %s\n" % ", ".join(why)) + "Dug in: defence +%d%%" % roundi((GameState.DEFENDER_BONUS - 1.0) * 100)
	if forecast["enemy_supply"] < 1.0:
		_why.text += "\nDefenders cut off: they hit %d%% less hard" % roundi((1.0 - forecast["enemy_supply"]) * 100)
	_outcome.text = _outcome_text(forecast, attackers, defenders, country)
	if _buttons.visible:
		_show_orders(country)
	reset_size.call_deferred()


## What the buttons would do; greyed out with the reason when they can't.
func _show_orders(country: String) -> void:
	var refuges: Array = RetreatCommand.refuges(state, country, province).values()
	_retreat.disabled = refuges.is_empty()
	_retreat.text = "Retreat\n"
	if refuges.is_empty():
		_retreat.text += "no friendly land next to it"
	else:
		_retreat.text += "to %s" % place.call(refuges[0]) if refuges.count(refuges[0]) == refuges.size() else "to where they came from"
	var sent: Dictionary = ReinforceCommand.choose(state, country, province)
	_reinforce.disabled = sent.is_empty()
	_reinforce.text = "Reinforce\n"
	if sent.is_empty():
		_reinforce.text += "no idle divisions"
	else:
		var defending: bool = Odds.defends(state, province, country)
		var hours: Array = sent.keys().map(func(id: int) -> float: return ReinforceCommand.hours(state, id, sent[id], defending))
		_reinforce.text += "%s, %s" % [count(sent.size()), duration.call(ceili(hours.min()))]


## Per unit type how many there are and their average strength, then those still on their way. The types that don't fit
## in this many lines are taken together.
func _divisions(arrivals: Dictionary, count_the_way: bool, room: int) -> String:
	var unknown: int = arrivals.keys().filter(func(id: int) -> bool: return id < 0).size()
	var here: Array = arrivals.keys().filter(func(id: int) -> bool: return id > 0 and (arrivals[id] == 0 or not count_the_way))
	var coming: Array = arrivals.values().filter(func(hours: int) -> bool: return hours > 0 and count_the_way)
	var strengths: Dictionary[String, Array] = {}
	for unit_type: String in state.unit_types:
		var found: Array = here.filter(func(id: int) -> bool: return state.units[id]["type"] == unit_type).map(func(id: int) -> float: return state.units[id]["strength"])
		if not found.is_empty():
			strengths[state.unit_types[unit_type]["name"].to_lower()] = found
	room -= int(unknown > 0) + int(not coming.is_empty())
	if strengths.size() > room:
		var others: Array = []
		for type_name: String in strengths.keys().slice(room - 1):
			others += strengths[type_name]
			strengths.erase(type_name)
		strengths["others"] = others
	var lines: Array[String] = []
	for type_name: String in strengths:
		var found: Array = strengths[type_name]
		lines.append("%d %s, %d%%" % [found.size(), type_name, ceili(found.reduce(func(a: float, b: float) -> float: return a + b) / found.size())])
	if unknown > 0:
		lines.append(unknown_text(unknown))
	if not coming.is_empty():
		lines.append("+%d in %s" % [coming.size(), duration.call(coming.min())])
	return "\n".join(lines)


## The artillery that shells the province from next door, or will.
func _guns_text(arrivals: Dictionary) -> String:
	var firing: int = arrivals.values().count(0)
	var lines: Array[String] = []
	if firing > 0:
		lines.append("%s next door" % guns(firing))
	if firing < arrivals.size():
		lines.append("+%s in %s" % [guns(arrivals.size() - firing), duration.call(arrivals.values().filter(func(hours: int) -> bool: return hours > 0).min())])
	return "\n".join(lines)


func _outcome_text(forecast: Dictionary, attackers: Array[String], defenders: Array[String], country: String) -> String:
	var now: String = "At this rate" if state.battle_at(province) else "Expected:"
	var time: String = duration.call(forecast["hours"])
	var winners: Array[String] = attackers if forecast["won"] else defenders
	var left: int = roundi((forecast["attackers_left"] if forecast["won"] else forecast["defenders_left"]) * 100)
	if winners.has(country):
		return "%s you win in %s\nand keep %d%% of your strength" % [now, time, left]
	if country in attackers + defenders:
		return "%s you lose in %s\nand they keep %d%% of their strength" % [now, time, left]
	return "%s %s in %s\nwith %d%% of the strength left" % [now, _names(winners, "win"), time, left]


func _owners_of(ids: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for id: int in ids:
		if not result.has(state.unit(id)["owner"]):
			result.append(state.unit(id)["owner"])
	return result


## "France attacks", "France and Britain attack", or "France and 2 allies attack".
func _names(countries: Array[String], verb: String) -> String:
	var names: Array = countries.map(country_name)
	if names.size() > 2:
		names = [names[0], "%d allies" % (names.size() - 1)]
	return " and ".join(names) + " " + verb + ("s" if countries.size() == 1 else "")


## "Good odds", or "Good odds, estimate" when some of the defenders are only estimated.
static func verdict(forecast: Dictionary, odds: String) -> String:
	return VERDICTS[odds][0] + (", estimate" if forecast.get("estimate", false) else "")


## "Several divisions, type unknown", for one of Sight's sizes.
static func unknown_text(size_there: int) -> String:
	return SIZE_NAMES[size_there].left(1).to_upper() + SIZE_NAMES[size_there].substr(1) + " divisions, type unknown"


## How many divisions these are: "3", "several", or "1 + several" when some are only estimated.
static func number_of(ids: Array) -> String:
	var known: int = ids.filter(func(id: int) -> bool: return id > 0).size()
	if known == ids.size():
		return str(known)
	return ("%d + " % known if known > 0 else "") + SIZE_NAMES[ids.size() - known]


static func guns(number: int) -> String:
	return "%d artillery" % number


static func count(divisions: int) -> String:
	return "1 division" if divisions == 1 else "%d divisions" % divisions
