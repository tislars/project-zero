class_name RuleCheck
extends RefCounted
## Watches one game and collects what should never happen (`make simulate`). Call check() after every tick; it also
## sees what orders given between two ticks did.

const MAX_BATTLE_HOURS := 60 * 24
## A game is stuck when no province has changed hands for this long.
const STUCK_HOURS := 60 * 24
## Far longer than a normal battle takes, about 4 days at most.
const LONG_BATTLE_HOURS := 10 * 24
const MAX_STALL_HOURS := 3 * 24
const STALL_CHECK_HOURS := 6
## A front looks every 6 hours whether its artillery has another division beside it, or will have one within 12.
## That one may move on when the next is near. It may wait longer when the way to another division took longer
## at the start.
const MAX_ALONE_HOURS := 36
## Rounding in positions, in km.
const SLACK_KM := 0.01

## One line per broken rule and division (or province, army, country), the first time it is seen.
var broken: Array[String] = []
var longest_battle := 0
var _provinces: ProvinceIndex
var _reported: Dictionary = {}
var _legs: Dictionary = {}  # division -> its unit_leg after the last hour
var _places: Dictionary = {}  # division -> [progress_km, province, other end of its leg] then: most stand still
var _marches: Dictionary = {}  # division -> [destination, fewest hours left so far, hour of that, the friendly ground on its route then]
var _alone: Dictionary = {}  # artillery on taken ground without another division -> [since which hour, how many hours it may]
var _battles: Dictionary = {}  # province -> hour its battle was first seen


func _init(provinces: ProvinceIndex) -> void:
	_provinces = provinces


func check(state: GameState) -> void:
	_check_divisions(state)
	_check_battles(state)
	_check_armies(state)
	_check_guns(state)
	for country: String in state.stockpiles:
		for resource: String in state.stockpiles[country]:
			if not state.stockpiles[country][resource] >= 0.0:
				_break(state, "stock", country, "has %s %s" % [state.stockpiles[country][resource], resource])


## Whether a game can stop, as nothing has happened since the last conquest. Not while a battle takes suspiciously long:
## that goes on until it ends or breaks the rule.
func is_stuck(hour: int, conquest: int) -> bool:
	return hour >= conquest + STUCK_HOURS and not _battles.values().any(func(began: int) -> bool: return hour - began >= LONG_BATTLE_HOURS)


## What differs between the divisions of two games that should be the same; empty when nothing does.
static func difference(expected: Dictionary, units: Dictionary) -> String:
	for id: int in expected:
		if not units.has(id):
			return "division %d is gone" % id
		if units[id] != expected[id]:
			return "division %d is %s instead of %s" % [id, units[id], expected[id]]
	for id: int in units:
		if not expected.has(id):
			return "division %d is new" % id
	return ""


func _check_divisions(state: GameState) -> void:
	var legs: Dictionary = {}
	var places: Dictionary = {}
	for id: int in state.units:
		var data: Dictionary = state.units[id]
		var province: int = data["province"]
		if not (data["strength"] > 0.0 and data["strength"] <= 100.0):
			_break(state, "strength", _who(state, id), "has strength %s" % data["strength"])
		var standing: bool = data["route"].is_empty() and data["progress_km"] == 0.0
		var place: Array = [data["progress_km"], province, 0 if standing else data["route"][0] if data["progress_km"] > 0.0 else data["back_from"]]
		places[id] = place
		if _places.has(id) and _places[id] == place:
			legs[id] = _legs[id]
		else:
			legs[id] = _leg(state, id)
			if _legs.has(id):
				_check_speed(state, id, _legs[id], legs[id])
		if standing and not state._may_march(id, province) and _has_way_out(state, id):
			_break(state, "closed ground", _who(state, id), "stands on closed ground in %s, with a way home" % _province(province))
		if data["route"].is_empty() or state.in_battle(id):
			_marches.erase(id)
		elif state.hour % STALL_CHECK_HOURS == 0:
			_check_stall(state, id)
	_legs = legs
	_places = places


## The same as unit_leg, which for a division on its way ahead also searches all others for enemies: too slow to do every hour.
func _leg(state: GameState, unit: int) -> Dictionary:
	var data: Dictionary = state.units[unit]
	if data["progress_km"] <= 0.0:
		return state.unit_leg(unit)
	var next: int = data["route"][0]
	return {"from": data["province"], "to": next, "fraction": minf(1.0, data["progress_km"] / state.distance_km(data["province"], next))}


func _check_speed(state: GameState, unit: int, before: Dictionary, now: Dictionary) -> void:
	var km: float = _at(before).distance_to(_at(now))
	var allowed := 0.0
	for province: int in [before["from"], before["to"], now["from"], now["to"]]:
		allowed = maxf(allowed, state._speed_into(state.units[unit]["type"], province))
	if km > allowed + SLACK_KM:
		_break(state, "speed", _who(state, unit), "moved %.1f km in an hour, at most %.1f is possible, from %s to %s" % [km, allowed, _name(before), _name(now)])


func _check_stall(state: GameState, unit: int) -> void:
	var route: Array = state.units[unit]["route"]
	var destination: int = route.back()
	var left: int = state.eta_hours(unit)
	var march: Array = _marches.get(unit, [0, 0, 0, []])
	var open: Callable = func(p: int) -> bool: return state.friendly(state.units[unit]["owner"], p)
	var closed: bool = not march[3].all(open)  # then it goes round
	if march[0] != destination or left < march[1] or closed:
		_marches[unit] = [destination, left, state.hour, route.filter(open)]
	elif state.hour - march[2] >= MAX_STALL_HOURS:
		_break(state, "stalled", _who(state, unit), "marches to %s but got no closer in %d hours" % [_province(destination), MAX_STALL_HOURS])


## By the game's own rule: artillery doesn't go home through enemy ground (ADR-035).
func _has_way_out(state: GameState, unit: int) -> bool:
	var country: String = state.units[unit]["owner"]
	var enemy_ground: Array = _provinces.ids().filter(func(p: int) -> bool: return state.at_war(country, state.controller_of(p)))
	return not state._route_home(unit, state.provinces_controlled_by(country), enemy_ground).is_empty()


func _check_battles(state: GameState) -> void:
	var began: Dictionary = {}
	for province: int in state.battle_provinces():
		var battle: Dictionary = state.battle(province)
		var where := "battle for %s" % _province(province)
		began[province] = _battles.get(province, state.hour)
		var hours: int = state.hour - began[province] + 1
		longest_battle = maxi(longest_battle, hours)
		if hours > MAX_BATTLE_HOURS:
			_break(state, "battle length", where, "lasts more than %d hours" % MAX_BATTLE_HOURS)
		for id: int in battle["attackers"].filter(func(id: int) -> bool: return state.units.has(id) and not state.holds_ground(id)):
			_break(state, "attackers", where, "has artillery or scouts among the attackers: division %d (%s)" % [id, state.units[id]["owner"]])
		for side: Array in [[battle["attackers"], battle["defenders"]], [battle["defenders"], battle["attackers"]]]:
			if side[0].is_empty():
				_break(state, "battle side", where, "has nobody on one side: %s" % battle)
			for id: int in side[0]:
				if not state.units.has(id):
					_break(state, "battle side", where, "names division %d, which is gone" % id)
				elif not side[1].any(func(other: int) -> bool: return state.units.has(other) and state.at_war(state.units[id]["owner"], state.units[other]["owner"])):
					_break(state, "battle side", where, "has division %d (%s) without an enemy: %s" % [id, state.units[id]["owner"], battle])
	_battles = began


func _check_armies(state: GameState) -> void:
	var taken: Dictionary = {}
	for army: int in state.armies:
		var data: Dictionary = state.armies[army]
		var who := "army %d (%s)" % [army, data["owner"]]
		for id: int in data["units"]:
			if not state.units.has(id) or state.units[id]["owner"] != data["owner"] or taken.has(id):
				_break(state, "army", who, "names division %d, which is gone, another country's or in two armies" % id)
			taken[id] = true
		if data["units"].is_empty() or not data["detached"].all(data["units"].has):
			_break(state, "army", who, "has no divisions, or detached ones that aren't its own: %s" % data)
		if not data["front"].is_empty() and not state.has_country(data["front"]):
			_break(state, "army", who, "has a front with unknown country %s" % data["front"])
		for list: String in ["stretch", "plan", "drawn"]:
			if not data[list].all(state.has_province):
				_break(state, "army", who, "has an unknown province in its %s: %s" % [list, data[list]])


## The artillery of an army with a front goes back to another division if it can, unless it shells a target that
## is attacked (ADR-036).
func _check_guns(state: GameState) -> void:
	var alone: Dictionary = {}
	for army: Dictionary in state.armies.values().filter(func(a: Dictionary) -> bool: return not a["front"].is_empty()):
		for id: int in army["units"]:
			var here: int = state.units[id]["province"]
			if not state.is_artillery(id) or not state.units[id]["route"].is_empty() or state.in_battle(id) or army["detached"].has(id) or not state.at_war(army["owner"], state.owner_of(here)):
				continue
			var target: int = state.units[id]["shelling"]
			if target != 0 and state.units.values().any(func(u: Dictionary) -> bool: return u["owner"] == army["owner"] and state.holds_ground(u["id"]) and u["route"].slice(-1) == [target]):
				continue
			var posts: Array = Fronts.posts(state, army["owner"])
			var way: PackedInt32Array = Fronts.route_to_nearest(state, id, posts)
			if not posts.has(here) and not way.is_empty():
				alone[id] = _alone.get(id, [state.hour, maxf(MAX_ALONE_HOURS, state.route_hours(state.units[id]["type"], way) + STALL_CHECK_HOURS)])
				if state.hour - alone[id][0] >= alone[id][1]:
					_break(state, "alone", _who(state, id), "is alone on taken ground in %s for %d hours" % [_province(here), state.hour - alone[id][0]])
	_alone = alone


func _break(state: GameState, rule: String, who: String, what: String) -> void:
	if not _reported.has([rule, who]):
		_reported[[rule, who]] = true
		broken.append("hour %d, %s %s" % [state.hour, who, what])


func _at(leg: Dictionary) -> Vector2:
	var from: Vector2 = _provinces.get_province(leg["from"])["position_km"]
	return from.lerp(_provinces.get_province(leg["to"])["position_km"], leg["fraction"])


func _who(state: GameState, unit: int) -> String:
	return "division %d (%s)" % [unit, state.units[unit]["owner"]]


func _name(leg: Dictionary) -> String:
	if leg["from"] == leg["to"]:
		return _province(leg["from"])
	return "%s-%s %d%%" % [_province(leg["from"]), _province(leg["to"]), roundi(leg["fraction"] * 100.0)]


func _province(id: int) -> String:
	return "%s (%d)" % [_provinces.get_province(id).get("name", "?"), id]
