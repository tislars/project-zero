class_name GameState
extends RefCounted
## The whole game that changes while playing: who owns and controls each province, the countries, the
## units, the time and the RNG seed. Map data (provinces.json) stays outside and is passed in on load.
## Every change goes out as one `events` signal with a list of event dictionaries (ADR-016).

signal events(list: Array[Dictionary])

const SAVE_VERSION := 14
const UNITS_PATH := "res://data/units.json"
## ADR-018: a unit recovers 1 strength per 6 hours on ground its country or an ally controls.
const RECOVERY_PER_HOUR := 1.0 / 6.0
## ADR-018: defenders are dug in.
const DEFENDER_BONUS := 1.25
const DAMAGE_SCALE := 4.0
## ADR-035: shelling alone wears a division down to this strength, no further.
const SHELLING_LIMIT := 70.0
## ADR-041: what is left of shelling a province without scouts in it.
const BLIND_SHELLING := 0.5
## ADR-041: every CATCH_HOURS each enemy division in a province has this chance to catch scouts there, together at most
## MOST_CAUGHT, and enemy scouts among them double it. It costs the scouts CAUGHT_LOSS strength.
const CATCH_HOURS := 6
const CATCH_CHANCE := 0.1
const MOST_CAUGHT := 0.5
const CAUGHT_LOSS := 40.0
## ADR-025: a division attacks this much better where its army's plan sent it.
const PLAN_BONUS := 1.5
## ADR-046: a division that is cut off lives on what it has for this many hours. After that it no longer recovers, and
## loses CUT_OFF_LOSS strength a day, down to CUT_OFF_STRENGTH, and CUT_OFF_ATTACK of its attack a day, down to LEAST_ATTACK.
const SUPPLIES_LAST := 48
const CUT_OFF_LOSS := 5.0
const CUT_OFF_STRENGTH := 30.0
const CUT_OFF_ATTACK := 0.05
const LEAST_ATTACK := 0.5
## The player hears of it after this many hours, as contact is often back sooner.
const CUT_OFF_NEWS := 12
## ADR-048: a division at full strength costs this much manpower a day. Without manpower in stock divisions don't recover,
## and lose SHORT_LOSS strength a day, down to CUT_OFF_STRENGTH.
const UPKEEP := 1.0
const SHORT_LOSS := 1.0
## A stock holds the income of this many days.
const FULL_DAYS := 30
## The player hears it this many days before the manpower runs out, and again no sooner than NEWS_AGAIN days later.
const LOW_DAYS := 10
const NEWS_AGAIN := 30
## ADR-032: an enemy nobody knows counts as this type.
const UNKNOWN_TYPE := "infantry"

## This many notes stay in the news; the oldest go first.
const NEWS_KEPT := 300

## The notes that everybody hears of, which also go out as a "headline" event.
const HEADLINES: Array[String] = ["capital", "defeated", "war"]

## The events after which countries may see other things; battles, marches and shelling say so themselves.
const SIGHT_EVENTS: Array[String] = ["unit_spawned", "unit_moved", "unit_destroyed", "controller_changed", "war_declared", "country_defeated"]

## The events after which supply may take another way.
const SUPPLY_EVENTS: Array[String] = ["controller_changed", "owner_changed", "war_declared", "country_defeated"]

## Which ground a route may cross, see route_for.
enum Ground {OPEN, FRIENDLY, OWN}

static var _type_cache: Dictionary = {}
## 1939-09-01 00:00 UTC; game hour 0.
const START_UNIX := -957312000

var hour: int = 0:
	set(value):
		hour = value
		if hour < season_began or hour >= season_ends:
			season = Seasons.at(hour)
			season_began = hour
			season_ends = Seasons.ends(hour)
## The season of this hour (Seasons), the hour from which it is known to hold and the first hour of the next one.
var season: String = Seasons.at(0)
var season_began: int = 0
var season_ends: int = Seasons.ends(0)
var rng_seed: int = 0
var next_unit_id: int = 1
## The country the player commands (ADR-020); empty before one is chosen.
var player: String = ""
## Country tag -> its resources in stock (ADR-019), and its daily imports.
var stockpiles: Dictionary[String, Dictionary] = {}
var imports: Dictionary[String, Dictionary] = {}
## Whether the computer runs the countries other than the player's (ADR-021); off on a blank map.
var ai_enabled: bool = false
## Factory province -> divisions ordered there, in order: {owner, type, hours_left}. Only the first is
## being built.
var _queues: Dictionary[int, Array] = {}
## Unit ID -> {id, owner, type, strength (0–100), province, route (provinces still to enter),
## progress_km along the leg to route[0], back_from, back_over, by_plan (its route is an attack a plan ordered),
## retaking (its front sent it to hold a province the enemy has taken since, and it goes on to take it back),
## shelling (the province artillery is to shell, once it stands next to it; 0 for none, ADR-035),
## fired_at (the province it shelled by order in the last hour, 0 for none), cut_off (hours without supply)}. Negative progress means the unit is walking back
## into its province from back_from, after breaking off an attack; before that over the road from back_from through back_over, as far as it is
## further away than back_from. For scouts that stand on enemy ground back_from is where they came from (ADR-041).
var units: Dictionary[int, Dictionary] = {}
## Army ID -> {id, owner, name, units, front, stretch, detached, plan, drawn, attacking}: the unit IDs in order, the
## country its front faces ("" for none), the own provinces it covers there (none for the whole border; those that
## are off the border now stay in, ADR-028), its units ordered away from that front by hand, the provinces to
## attack in order, those with the ones it has taken since the plan was drawn (ADR-031), and whether it is attacking (ADR-022). A unit is in one army at most.
var armies: Dictionary[int, Dictionary] = {}
## Country -> its war aims, in order: each {against: countries}. The computer attacks for them (Offensive).
var aims: Dictionary = {}
var next_army_id: int = 1
## What the player's country has heard, oldest first: its battles, the ground it took and lost and the scouts it lost,
## and every war, fallen capital and capitulation. Each note is {hour, type} and what goes with the type.
var news: Array[Dictionary] = []
## The countries that capitulated while the player fought them; those that did as allies are not in it.
var beaten: Array[String] = []
## Country -> its objectives (Objectives), of which only the player's are judged. Without any, only beating every enemy wins.
var objectives: Dictionary = {}
## Unit type -> its fastest routes over the terrain (ADR-022).
var _routers: Dictionary[String, Router] = {}
## Country tag -> its capital province, from the map's capital cities.
var capitals: Dictionary[String, int] = {}
## Unit type -> speed_km_day, target, attack (per kind of target), defence, cost, build_days, terrain (data/units.yaml).
var unit_types: Dictionary = {}
var _km_per_hour: Dictionary[String, float] = {}
var _provinces: ProvinceIndex
var _countries: Array[String] = []
var _owner: Dictionary[int, String] = {}
var _controller: Dictionary[int, String] = {}
var _rng := RandomNumberGenerator.new()
## Province under attack -> {countries, attackers, defenders, losses}: the attacking countries, the unit IDs on each
## side, and the strength each country has lost there. Not all on one side need be at war with all on the other (ADR-037). All but the losses, and _fighting (the units in those battles),
## are rebuilt from the units by _update_battles.
var _battles: Dictionary[int, Dictionary] = {}
var _fighting: Dictionary[int, bool] = {}
## Whether divisions can be hidden (ADR-039); off in the tests of what a country does with full knowledge.
var fog := true
## Country -> what it sees, until something moves; see sight().
var _sights: Dictionary[String, Sight] = {}
## Country -> the provinces where its divisions get supplies, until ground changes hands; see is_supplied().
var _supplied: Dictionary[String, Dictionary] = {}
## The units shelled this hour, which don't recover.
var _shelled: Dictionary[int, bool] = {}
## The provinces with another holder, or whose holder is in a new war, since the last _check_marches.
var _changed_hands: Dictionary[int, bool] = {}
## Pairs of countries at war, keyed by _war_key.
var _wars: Dictionary[String, bool] = {}
## Pairs of allied countries, keyed alike; follows from _wars, see _find_allies.
var _allies: Dictionary[String, bool] = {}
## While a tick or together() runs, changes collect here and go out as one list at its end.
var _tick_events: Array[Dictionary] = []
var _ticking := false


static func create(provinces: ProvinceIndex, country_tags: Array[String], p_seed: int = 0) -> GameState:
	var state := GameState.new()
	state._use_map(provinces)
	state._countries = country_tags.duplicate()
	state.rng_seed = p_seed
	state._rng.seed = p_seed
	for id: int in provinces.ids():
		var tag: String = provinces.get_province(id)["country_1939"]
		state._owner[id] = tag
		state._controller[id] = tag
	return state


func _use_map(provinces: ProvinceIndex) -> void:
	_provinces = provinces
	for id: int in provinces.ids():
		var city: Variant = provinces.get_province(id)["city"]
		if city is Dictionary and city["capital"]:
			capitals[provinces.get_province(id)["country_1939"]] = id
	if _type_cache.is_empty():
		_type_cache = JSON.parse_string(FileAccess.get_file_as_string(UNITS_PATH))
	unit_types = _type_cache
	for unit_type: String in unit_types:
		_km_per_hour[unit_type] = unit_types[unit_type]["speed_km_day"] / 24.0
	_build_routers()


func _build_routers() -> void:
	for unit_type: String in unit_types:
		var speeds: Dictionary = {}
		var effects: Dictionary = unit_types[unit_type].get("terrain", {})
		for terrain: String in effects:
			speeds[terrain] = effects[terrain]["speed"]
		_routers[unit_type] = Router.new(_provinces, speeds)


## What a country sees of the others' divisions (ADR-039): the same as all its allies when they are each other's too.
func sight(country: String) -> Sight:
	if not _sights.has(country):
		var friends: Array = _countries.filter(func(tag: String) -> bool: return tag == country or allied(country, tag)) if fog else []
		var same: Array = _sights.values().filter(func(other: Sight) -> bool: return other.friends == friends)
		_sights[country] = Sight.new(self, friends) if same.is_empty() else same[0]
	return _sights[country]


## A unit's data, as in units, also of a division that Sight only estimates.
func unit(id: int) -> Dictionary:
	return units[id] if id > 0 else Sight.estimated(self, id)


func has_province(province: int) -> bool:
	return _owner.has(province)


func province_ids() -> Array[int]:
	return _provinces.ids()


## The middle of a province on the map.
func centre(province: int) -> Vector2:
	var at: Array = _provinces.get_province(province)["centroid"]
	return Vector2(at[0], at[1])


func has_country(tag: String) -> bool:
	return tag in _countries


func owner_of(province: int) -> String:
	return _owner.get(province, "")


func controller_of(province: int) -> String:
	return _controller.get(province, "")


func set_owner(province: int, tag: String) -> void:
	if _owner.get(province) != tag:
		_owner[province] = tag
		_report({"type": "owner_changed", "province": province})


func set_controller(province: int, tag: String) -> void:
	if _controller.get(province) != tag:
		var before: String = controller_of(province)
		_controller[province] = tag
		_changed_hands[province] = true
		_report({"type": "controller_changed", "province": province})
		var owner: String = _owner[province]
		if capitals.get(owner) == province and at_war(owner, tag) and (before == owner or allied(owner, before)):
			_note({"type": "capital", "province": province, "country": owner, "by": tag})
		elif player in [tag, before]:
			_note({"type": "taken" if tag == player else "lost", "province": province, "country": before if tag == player else tag})
			if at_war(player, tag):
				_report({"type": "ground_lost", "province": province})
		_extend_stretch(province, before)
		_pull_back_stretches(province, before)
		if _queues.erase(province):
			_report({"type": "build_queued", "province": province})
		_check_capitulation(_owner[province])
		_check_marches()


## A country that has lost its capital and at least half of its provinces to its enemies capitulates
## (ADR-018): each province goes to the enemy holding it, the rest to whoever holds the capital. Its
## divisions are disbanded and its wars end.
func _check_capitulation(country: String) -> void:
	if not capitals.has(country) or _owner[capitals[country]] != country:
		return
	var victor: String = _controller[capitals[country]]
	if not at_war(country, victor):
		return
	var own: Array[int] = []
	var lost := 0
	for province: int in _owner:
		if _owner[province] == country:
			own.append(province)
			if at_war(country, _controller[province]):
				lost += 1
	if lost * 2 < own.size():
		return
	own.sort()
	for province: int in own:
		var taker: String = _controller[province] if at_war(country, _controller[province]) else victor
		_owner[province] = taker
		_report({"type": "owner_changed", "province": province})
		if _controller[province] != taker:
			_controller[province] = taker
			_changed_hands[province] = true
			_report({"type": "controller_changed", "province": province})
		if _queues.erase(province):
			_report({"type": "build_queued", "province": province})
	var ids: Array[int] = units.keys()
	ids.sort()
	for id: int in ids:
		if units[id]["owner"] == country:
			units.erase(id)
			_fighting.erase(id)
			_leave_army(id)
			_report({"type": "unit_destroyed", "unit": id})
	if at_war(player, country):
		beaten.append(country)
	for key: String in _wars.keys():
		if key.split("|").has(country):
			_wars.erase(key)
	_find_allies()
	_hold_allied_ground(own)
	_report({"type": "country_defeated", "country": country, "by": victor})
	_note({"type": "defeated", "country": country, "by": victor})
	if not player.is_empty() and (country == player or _has_beaten_all(player)):
		_report({"type": "game_over", "outcome": outcome(player)})
	_update_battles()


## When a country capitulates, divisions of its allies in its provinces fight on: they hold those for their own country,
## as if they had marched in, instead of standing on ground the enemy got for free (ADR-037).
func _hold_allied_ground(provinces: Array[int]) -> void:
	var standing: Dictionary[int, Array] = _by_province()
	for province: int in provinces:
		for id: int in standing.get(province, []):
			var country: String = units[id]["owner"]
			var enemy: String = _controller[province]
			var held: bool = _hostile(standing[province], country).any(func(o: int) -> bool: return not is_scout(o))
			if holds_ground(id) and at_war(country, enemy) and not held:
				_controller[province] = country
				_report({"type": "controller_changed", "province": province})
				_extend_stretch(province, enemy)


## "lost" once the country has capitulated; "won" once it has beaten every enemy or reached enough objectives; else
## "playing".
func outcome(country: String) -> String:
	if is_defeated(country):
		return "lost"
	return "won" if _has_beaten_all(country) or Objectives.won(self, country) else "playing"


## Whether a country has beaten an enemy and has no wars left (capitulation ends wars, ADR-021).
func _has_beaten_all(country: String) -> bool:
	if _wars.keys().any(func(key: String) -> bool: return key.split("|").has(country)):
		return false
	return capitals.keys().any(func(other: String) -> bool: return other != country and is_defeated(other) and _owner[capitals[other]] == country)


## Settles the player's objectives that are done or have failed. The last one it needs ends the game.
func _judge_objectives() -> void:
	if not objectives.has(player) or is_defeated(player):
		return
	var had_won: bool = Objectives.won(self, player)
	for i: int in objectives[player].size():
		var goal: Dictionary = objectives[player][i]
		if goal["state"] != "open":
			continue
		goal["state"] = Objectives.verdict(self, player, goal)
		if goal["state"] != "open":
			_report({"type": "objective", "objective": i, "state": goal["state"]})
			_note({"type": "objective", "objective": i, "state": goal["state"]})
	if not had_won and Objectives.won(self, player) and not _has_beaten_all(player):
		_report({"type": "game_over", "outcome": "won", "by_objectives": true})


## Whether the computer plays this country and has war aims for it.
func is_attacker(country: String) -> bool:
	return ai_enabled and country != player and aims.has(country) and not is_defeated(country)


func is_defeated(country: String) -> bool:
	return capitals.has(country) and _owner[capitals[country]] != country


## Advances one game hour and returns (and emits) what changed.
func tick() -> Array[Dictionary]:
	_ticking = true
	hour += 1
	_tick_events = [{"type": "time_changed", "hour": hour}]
	_march()
	_fight()
	_shell()
	_supply()
	_recover()
	if hour % CATCH_HOURS == 0:
		_catch_scouts()
	_build()
	if hour % 24 == 0:
		_collect_income()
	if hour % Ai.EVERY_HOURS == 0:
		_review_marches()
		Fronts.run(self)
	if ai_enabled and hour % Ai.EVERY_HOURS == 0:
		Ai.run(self)
	Offensive.run(self)
	_judge_objectives()
	return _emit_collected()


## Runs a function that gives several orders and sends all that happens out as one list of events (ADR-016), so
## listeners refresh once. Returns what the function returns.
func together(orders: Callable) -> Variant:
	if _ticking:
		return orders.call()
	_ticking = true
	var result: Variant = orders.call()
	if _tick_events.is_empty():
		_ticking = false
	else:
		_emit_collected()
	return result


func _emit_collected() -> Array[Dictionary]:
	_ticking = false
	var happened: Array[Dictionary] = _tick_events
	_tick_events = []
	events.emit(happened)
	return happened


## A country's units may enter its own and its allies' provinces, and those of countries it is at war with.
func can_enter(country: String, province: int) -> bool:
	return friendly(country, province) or at_war(country, _controller[province])


## Whether a country or an ally of it controls a province.
func friendly(country: String, province: int) -> bool:
	return _controller[province] == country or allied(country, _controller[province])


## Artillery only marches over friendly ground: it never takes any (ADR-035). Scouts also enter enemy provinces next to it
## (ADR-041).
func _may_march(unit: int, province: int) -> bool:
	var country: String = units[unit]["owner"]
	if is_scout(unit):
		return friendly(country, province) or at_war(country, _controller[province]) and neighbours(province).any(func(p: int) -> bool: return friendly(country, p))
	return friendly(country, province) if is_artillery(unit) else can_enter(country, province)


## After ground closed (ADR-026): a march stops before the first province it may no longer enter, and a unit left on
## closed ground walks home. A march to hold a front stops before a province the enemy got, unless those on their way can
## take it back together.
func _check_marches() -> void:
	var ids: Array[int] = units.keys()
	ids.sort()
	var changed := false
	var own: Dictionary[String, Array] = {}  # per country, for its divisions that walk home
	var enemy_ground: Dictionary[String, Array] = {}
	var can_take: Dictionary[Array, bool] = {}  # [country, province], for those that marched there to hold it
	for id: int in ids:
		var data: Dictionary = units[id]
		var open: Callable = func(p: int) -> bool: return _may_march(id, p)
		var route: Array = data["route"]
		var legs := 0
		if not open.call(data["province"]):
			while legs < route.size() and not open.call(route[legs]):
				legs += 1  # on its way out
		while legs < route.size() and open.call(route[legs]) and not _lost_on_march(id, route[legs], can_take):
			legs += 1
		if legs < route.size():
			if legs == 0 and data["progress_km"] > 0.0:
				data["back_from"] = route[0]
				data["progress_km"] = -data["progress_km"]
			data["route"] = route.slice(0, legs)
			changed = true
			_report({"type": "unit_ordered", "unit": id})
		if not open.call(data["province"] if data["route"].is_empty() else data["route"].back()):
			var country: String = data["owner"]
			if not own.has(country):
				own[country] = provinces_controlled_by(country)
				enemy_ground[country] = _controller.keys().filter(func(p: int) -> bool: return at_war(country, _controller[p]))
			var home: PackedInt32Array = _route_home(id, own[country], enemy_ground[country])
			if not home.is_empty():
				_give_route(id, home)
				changed = true
	_changed_hands.clear()
	if changed:
		_update_battles()


## Whether the enemy just got a province on the route of a unit that its front sent to hold ground, and those on their way
## can't take it back. Not for an attack by a plan, an order by hand, or one that fights there already: its front pulls it
## out when that turns hopeless.
func _lost_on_march(unit: int, province: int, can_take: Dictionary[Array, bool]) -> bool:
	var country: String = units[unit]["owner"]
	if not _changed_hands.has(province) or not at_war(country, _controller[province]) or units[unit]["by_plan"] or battle_of(unit) == province:
		return false
	var army: int = army_of(unit)
	if army == 0 or armies[army]["front"].is_empty() or armies[army]["detached"].has(unit):
		return false
	if not can_take.has([country, province]):
		can_take[[country, province]] = Odds.can_take(self, province, country)
	if can_take[[country, province]]:
		units[unit]["retaking"] = true
	return not can_take[[country, province]]


## Weighs again whether divisions that march to take a province back are enough.
func _review_marches() -> void:
	for data: Dictionary in units.values():
		if data["retaking"]:
			for province: int in data["route"]:
				_changed_hands[province] = true
	if not _changed_hands.is_empty():
		_check_marches()


## A unit's route towards the nearest province its country controls, up to the first one on the way; over any
## ground, but around enemies if it can, and artillery only then. Empty if there is none.
func _route_home(unit: int, own: Array, enemy_ground: Array) -> PackedInt32Array:
	var start: int = route_start(unit)
	var country: String = units[unit]["owner"]
	var by_distance: Array = own.map(func(p: int) -> Array: return [distance_km(start, p), p])
	by_distance.sort()
	var around := PackedInt32Array(enemy_ground.filter(func(p: int) -> bool: return p != start))
	for closed: PackedInt32Array in [around] if is_artillery(unit) else [around, PackedInt32Array()]:
		for pair: Array in by_distance:
			var route: PackedInt32Array = _routers[units[unit]["type"]].route(start, pair[1], closed)
			for i: int in route.size():
				if _controller[route[i]] == country:
					return route.slice(0, i + 1)
	return PackedInt32Array()


## The route a unit would take to a province over this ground: OPEN is all it may enter, FRIENDLY what its country and
## its allies control, OWN what its country controls. Scouts cross only friendly ground on their way to an enemy province.
## Empty if there is none.
func route_for(unit: int, destination: int, ground: Ground = Ground.OPEN) -> PackedInt32Array:
	var start: int = route_start(unit)
	var country: String = units[unit]["owner"]
	var scout: bool = is_scout(unit)
	var passable: Callable = func(p: int) -> bool:
		return _controller[p] == country or ground == Ground.FRIENDLY and friendly(country, p) \
			or ground == Ground.OPEN and (p == destination or not scout or friendly(country, p)) and _may_march(unit, p)
	if not has_province(destination) or not passable.call(destination):
		return PackedInt32Array()
	var closed := PackedInt32Array()
	for province: int in _controller:
		if province != start and not passable.call(province):
			closed.append(province)
	return _routers[units[unit]["type"]].route(start, destination, closed)


func at_war(a: String, b: String) -> bool:
	return _wars.has(_war_key(a, b))


## Whether two countries fight the same enemy, and not each other (ADR-037). There are no other alliances.
func allied(a: String, b: String) -> bool:
	return _allies.has(_war_key(a, b))


func has_allies(country: String) -> bool:
	return _allies.keys().any(func(key: String) -> bool: return key.split("|").has(country))


## Works out again who is allied, after a war began or ended.
func _find_allies() -> void:
	_allies.clear()
	var enemies: Dictionary[String, Array] = {}
	for key: String in _wars:
		var pair: PackedStringArray = key.split("|")
		enemies.get_or_add(pair[0], []).append(pair[1])
		enemies.get_or_add(pair[1], []).append(pair[0])
	for side: Array in enemies.values():
		for a: String in side:
			for b: String in side:
				if a != b and not at_war(a, b):
					_allies[_war_key(a, b)] = true


func declare_war(attacker: String, target: String) -> void:
	_wars[_war_key(attacker, target)] = true
	for goal: Dictionary in objectives.get(target, []):
		if goal.has("attackers"):
			goal["attackers"].append(attacker)
	_find_allies()
	_report({"type": "war_declared", "attacker": attacker, "target": target})
	_note({"type": "war", "attacker": attacker, "target": target})
	for province: int in _controller:
		if _controller[province] in [attacker, target]:
			_changed_hands[province] = true
	_check_marches()  # an ally's ground closes to artillery


static func _war_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


func add_unit(owner_tag: String, province: int, unit_type: String = "infantry") -> int:
	var id: int = next_unit_id
	next_unit_id += 1
	units[id] = {"id": id, "owner": owner_tag, "type": unit_type, "strength": 100.0, "province": province, "route": [], "progress_km": 0.0, "back_from": 0, "back_over": [], "by_plan": false, "retaking": false, "shelling": 0, "fired_at": 0, "cut_off": 0}
	_report({"type": "unit_spawned", "unit": id})
	return id


## Where a new order starts from: the province a marching unit is heading to (it finishes the leg it is
## on, ADR-017), else the province it stands in.
func route_start(unit: int) -> int:
	var data: Dictionary = units[unit]
	return data["route"][0] if data["progress_km"] > 0.0 and not attacking(unit) else data["province"]


## Sends a unit along a route that starts at route_start(unit). A unit attacking at a border that gets
## a route elsewhere breaks off: it walks back the way it came (ADR-018).
func set_route(unit: int, route: PackedInt32Array, by_plan: bool = false) -> void:
	_give_route(unit, route, by_plan)
	_update_battles()


func _give_route(unit: int, route: PackedInt32Array, by_plan: bool = false) -> void:
	var data: Dictionary = units[unit]
	data["by_plan"] = by_plan
	data["retaking"] = false
	if data["shelling"] != 0:
		_sights.clear()
	data["shelling"] = 0
	var legs: Array = Array(route)
	var is_attacking: bool = attacking(unit)
	if data["progress_km"] <= 0.0 or is_attacking:
		legs = legs.slice(1)
	if is_attacking and (legs.is_empty() or legs[0] != data["route"][0]):
		data["back_from"] = data["route"][0]
		data["progress_km"] = -data["progress_km"]
	data["route"] = legs
	_report({"type": "unit_ordered", "unit": unit})


## Pulls a unit out of the province it defends: it counts as in the neighbouring one at once and walks back into it,
## like an attacker that breaks off. From the road to other provinces it walks back over that road first.
func fall_back(unit: int, to: int) -> void:
	var data: Dictionary = units[unit]
	var off: float = absf(data["progress_km"])
	var road: Array = _road_to(unit)
	var leg: float = distance_km(data["province"], to)
	if road.size() == 2 and road[1] == to:
		road = [to, data["province"]]
		off = leg - off
	elif road.size() > 2 and road[1] == to:
		road.pop_front()
		off -= leg
	else:
		road.push_front(to)
		off += leg
	data["province"] = to
	data["back_from"] = road[1]
	data["back_over"] = road.slice(2)
	data["progress_km"] = -maxf(off, 0.001)
	data["route"] = []
	data["shelling"] = 0
	_sights.clear()
	_report({"type": "unit_ordered", "unit": unit})
	_update_battles()


## Whether a unit shells the next province instead of marching into it (ADR-035).
func is_artillery(unit: int) -> bool:
	return _stats(unit).get("shells", false)


## Whether a unit enters enemy provinces without a battle, to see what is there, and never attacks (ADR-041).
func is_scout(unit: int) -> bool:
	return _stats(unit).get("scouts", false)


## Whether a unit takes and holds ground, as all but artillery and scouts do.
func holds_ground(unit: int) -> bool:
	return not is_artillery(unit) and not is_scout(unit)


## Whether scouts are in a province that isn't friendly: they fight nobody there, and count for nothing but sight.
func scouting(unit: int) -> bool:
	return is_scout(unit) and not friendly(units[unit]["owner"], units[unit]["province"])


## Whether a country knows where to aim in a province: it or an ally holds it or has scouts there.
func is_scouted(country: String, province: int) -> bool:
	return friendly(country, province) or units.keys().any(func(id: int) -> bool:
		return units[id]["province"] == province and is_scout(id) and (units[id]["owner"] == country or allied(country, units[id]["owner"])))


## The chance that these divisions catch scouts in their province, every CATCH_HOURS.
func catch_chance(ids: Array) -> float:
	return minf(MOST_CAUGHT, CATCH_CHANCE * ids.size()) * (2.0 if ids.any(is_scout) else 1.0)


## The friendly province next to scouts that they go back to when caught: the one they came from, else the nearest; 0 if
## there is none.
func way_back(unit: int) -> int:
	var here: int = units[unit]["province"]
	var near: Array = neighbours(here).filter(func(p: int) -> bool: return friendly(units[unit]["owner"], p))
	if near.is_empty() or near.has(units[unit]["back_from"]):
		return 0 if near.is_empty() else units[unit]["back_from"]
	return near.reduce(func(best: int, p: int) -> int: return p if distance_km(here, p) < distance_km(here, best) else best)


## Enemy divisions may catch the scouts among them (ADR-041), with one random draw for each scout at risk, in ID order.
func _catch_scouts() -> void:
	var scouts: Array = units.keys().filter(scouting)
	if scouts.is_empty():
		return
	scouts.sort()
	var standing: Dictionary[int, Array] = _by_province()
	for id: int in scouts:
		standing[units[id]["province"]].erase(id)
	for id: int in scouts:
		var province: int = units[id]["province"]
		var country: String = units[id]["owner"]
		var enemies: Array = _hostile(standing[province], country)
		if enemies.is_empty() or _rng.randf() >= catch_chance(enemies):
			continue
		_damage(id, CAUGHT_LOSS)
		_report({"type": "scouts_caught", "unit": id, "country": country, "province": province, "lost": not units.has(id)})
		if country == player and not units.has(id):
			_note({"type": "scouts_lost", "province": province})
		if units.has(id) and way_back(id) != 0:
			fall_back(id, way_back(id))


## Orders artillery to shell a province from the end of this route, which starts at route_start(unit).
func shell(unit: int, target: int, route: PackedInt32Array) -> void:
	_give_route(unit, route)
	units[unit]["shelling"] = target
	_sights.clear()
	_update_battles()


## The province artillery shells now, by order; 0 while it marches, is attacked itself or has no enemy to shell.
func shells(unit: int) -> int:
	var target: int = units[unit]["shelling"]
	return target if target != 0 and _stands(unit) and neighbours(units[unit]["province"]).has(target) and enemies_in(units[unit]["owner"], target) else 0


## Whether a unit's shells do only BLIND_SHELLING of their damage: nobody shows where to aim.
func shells_blind(unit: int) -> bool:
	return shells(unit) != 0 and not is_scouted(units[unit]["owner"], shells(unit)) and not _supports(unit, shells(unit))


## The artillery shelling a province now, in ID order.
func guns_on(province: int) -> Array[int]:
	var result: Array[int] = []
	for id: int in units:
		if units[id]["shelling"] == province and shells(id) != 0:
			result.append(id)
	result.sort()
	return result


## All artillery that fires now -> the province it fires at: the one it shells, else the one that enemy artillery shells
## it from. One pass over the units, so ask once for many.
func gunfire() -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	var guns: Array = units.keys().filter(is_artillery)
	if guns.is_empty():
		return result
	guns.sort()
	var standing: Dictionary[int, Array] = _by_province()
	var shelling: Dictionary[int, Array] = {}  # province -> the guns that shell it, in ID order
	for id: int in guns:
		var target: int = units[id]["shelling"]
		if target != 0 and _stands(id) and neighbours(units[id]["province"]).has(target) and not _hostile(standing.get(target, []), units[id]["owner"]).is_empty():
			result[id] = target
			shelling.get_or_add(target, []).append(id)
	for id: int in guns:
		if not result.has(id) and _stands(id):
			var hostile: Array = _hostile(shelling.get(units[id]["province"], []), units[id]["owner"])
			if not hostile.is_empty():
				result[id] = units[hostile[0]]["province"]
	return result


## Province -> the units in it, in ID order.
func _by_province() -> Dictionary[int, Array]:
	var result: Dictionary[int, Array] = {}
	var ids: Array[int] = units.keys()
	ids.sort()
	for id: int in ids:
		result.get_or_add(units[id]["province"], []).append(id)
	return result


## Those of these units whose country is at war with this one, without scouts on enemy ground.
func _hostile(ids: Array, country: String) -> Array:
	return ids.filter(func(id: int) -> bool: return at_war(country, units[id]["owner"]) and not scouting(id))


## Whether a unit is neither on the road nor in battle.
func _stands(unit: int) -> bool:
	return units[unit]["route"].is_empty() and units[unit]["progress_km"] == 0.0 and not in_battle(unit)


## The provinces from the one a unit counts in along the road to where it is; the last two are the ends of the leg it is on.
func _road_to(unit: int) -> Array:
	var data: Dictionary = units[unit]
	if data["progress_km"] == 0.0:
		return [data["province"]]
	if data["progress_km"] > 0.0:
		return [data["province"], data["route"][0]]
	var road: Array = [data["province"], data["back_from"]] + data["back_over"]
	var km: float = 0.0
	for i: int in range(1, road.size()):
		km += distance_km(road[i - 1], road[i])
		if km >= -data["progress_km"]:
			return road.slice(0, i + 1)
	return road


## The speed on the leg a unit is on, set by the province it leads into (ADR-022).
func km_per_hour(unit: int) -> float:
	var data: Dictionary = units[unit]
	if data["progress_km"] < 0.0:
		return _speed_into(data["type"], _road_to(unit)[-2])
	return _speed_into(data["type"], data["province"] if data["route"].is_empty() else data["route"][0])


## Dry hours (_on_calendar) a unit has been on its leg; negative for those it still needs to walk back into its province.
func _hours_on_leg(unit: int) -> float:
	var data: Dictionary = units[unit]
	var km: float = data["progress_km"]
	var hours := 0.0
	if km < 0.0:
		var road: Array = _road_to(unit)
		for i: int in range(1, road.size() - 1):
			var leg: float = distance_km(road[i - 1], road[i])
			hours -= leg / _dry_speed_into(data["type"], road[i - 1])
			km += leg
	return hours + km / km_per_hour(unit) * Seasons.speed(season, data["type"])


## Its progress_km an hour from now, each part of the road back at its own speed. Past its province or the end of its
## leg, it goes on at the speed of that last part.
func _km_in_an_hour(unit: int) -> float:
	var data: Dictionary = units[unit]
	var km: float = data["progress_km"]
	var speed: float = km_per_hour(unit)
	if km >= 0.0:
		return km + speed
	var road: Array = _road_to(unit)
	var end := 0.0
	for i: int in range(1, road.size() - 1):
		end -= distance_km(road[i - 1], road[i])
	var hours := 1.0
	for i: int in range(road.size() - 2, 0, -1):
		if km + speed * hours <= end:
			break
		hours -= (end - km) / speed
		km = end
		end += distance_km(road[i - 1], road[i])
		speed = _speed_into(data["type"], road[i - 1])
	return km + speed * hours


func _speed_into(unit_type: String, province: int) -> float:
	return _km_per_hour[unit_type] * speed_effect(unit_type, province)


## The share of its speed a unit type keeps into a province now: by its terrain and the season.
func speed_effect(unit_type: String, province: int) -> float:
	return terrain_effect(unit_type, province, "speed") * Seasons.speed(season, unit_type)


func _dry_speed_into(unit_type: String, province: int) -> float:
	return _km_per_hour[unit_type] * terrain_effect(unit_type, province, "speed")


## The hours from now in which a unit type does what takes it this many on dry ground, each season on the way at its own
## speed. A season slows a type down alike on all terrain, so it never changes which route is the fastest.
func _on_calendar(unit_type: String, dry_hours: float) -> float:
	var passed := 0.0
	var from: int = hour + 1  # an hour's march goes at the speed of the season in which it ends
	var now: String = season
	var ends: int = season_ends
	while true:
		var speed: float = Seasons.speed(now, unit_type)
		if dry_hours <= (ends - from) * speed:
			return passed + dry_hours / speed
		dry_hours -= (ends - from) * speed
		passed += ends - from
		from = ends
		now = Seasons.at(from)
		ends = Seasons.ends(from)
	return passed


## The share of its attack or speed a unit type keeps when it goes into a province (ADR-022).
func terrain_effect(unit_type: String, province: int, stat: String) -> float:
	var effects: Dictionary = unit_types[unit_type].get("terrain", {})
	return effects.get(terrain_of(province), {}).get(stat, 1.0)


func terrain_of(province: int) -> String:
	var terrain: Variant = _provinces.get_province(province)["terrain"]
	return terrain if terrain is String else "plains"


## How far a marching unit is along its current leg, 0 to 1, extra_hours from now; 0 for a unit that stands.
func leg_fraction(unit: int, extra_hours: float = 0.0) -> float:
	var data: Dictionary = units[unit]
	if data["route"].is_empty():
		return 0.0
	var next: int = data["route"][0]
	var leg: float = distance_km(data["province"], next)
	var km: float = data["progress_km"] + km_per_hour(unit) * extra_hours
	var border: float = border_km(data["province"], next)
	if km > border and is_stopped(unit, next):
		km = maxf(border, data["progress_km"])  # it doesn't get past them
	return clampf(km / leg, 0.0, 1.0) if leg > 0.0 else 1.0


## Where a unit is: on the leg from one province to another, fraction 0 to 1 of the way. A standing unit
## is at fraction 0 of a leg from its province to itself.
func unit_leg(unit: int, extra_hours: float = 0.0) -> Dictionary:
	var data: Dictionary = units[unit]
	var km: float = data["progress_km"] + km_per_hour(unit) * extra_hours
	if data["progress_km"] < 0.0:
		var road: Array = _road_to(unit)
		for i: int in range(1, road.size() - 1):
			km += distance_km(road[i - 1], road[i])
		var leg: float = distance_km(road[-2], road[-1])
		return {"from": road[-2], "to": road[-1], "fraction": clampf(-km / leg, 0.0, 1.0) if leg > 0.0 else 0.0}
	if data["route"].is_empty():
		return {"from": data["province"], "to": data["province"], "fraction": 0.0}
	return {"from": data["province"], "to": data["route"][0], "fraction": leg_fraction(unit, extra_hours)}


## The province whose ground a unit is on: past the border on a leg it is on the other side, though it still counts in the
## province it came from.
func ground_under(unit: int) -> int:
	var leg: Dictionary = unit_leg(unit)
	var km: float = leg["fraction"] * distance_km(leg["from"], leg["to"])
	return leg["to"] if km >= border_km(leg["from"], leg["to"]) - 0.001 else leg["from"]


## Provinces under attack, in ID order.
func battle_provinces() -> Array[int]:
	var result: Array[int] = _battles.keys()
	result.sort()
	return result


func battle_at(province: int) -> bool:
	return _battles.has(province)


## A battle as in _battles; empty if there is none in the province.
func battle(province: int) -> Dictionary:
	return _battles.get(province, {})


## The province a unit fights over; 0 when it isn't in battle.
func battle_of(unit: int) -> int:
	if not in_battle(unit):
		return 0
	var route: Array = units[unit]["route"]
	# A defender marching out of its province still fights there.
	return route[0] if not route.is_empty() and battle(route[0]).get("attackers", []).has(unit) else units[unit]["province"]


func in_battle(unit: int) -> bool:
	return _fighting.has(unit)


## In battle at a border, attacking the province beyond (not defending its own).
func attacking(unit: int) -> bool:
	return _fighting.has(unit) and not units[unit]["route"].is_empty() and units[unit]["progress_km"] > 0.0


## Hours until a unit reaches the end of its route, or a province on it.
func eta_hours(unit: int, until: int = 0) -> int:
	var data: Dictionary = units[unit]
	if data["route"].is_empty() and data["progress_km"] >= 0.0:
		return 0
	var route: Array = data["route"].slice(0, data["route"].find(until) + 1) if data["route"].has(until) else data["route"]
	return ceili(_on_calendar(data["type"], _dry_hours(data["type"], [data["province"]] + route) - _hours_on_leg(unit)) - 0.000001)


## How long a unit type takes to march a whole route from now, its start included.
func route_hours(unit_type: String, route: Array) -> float:
	return _on_calendar(unit_type, _dry_hours(unit_type, route))


func _dry_hours(unit_type: String, route: Array) -> float:
	var hours := 0.0
	for i: int in range(1, route.size()):
		hours += distance_km(route[i - 1], route[i]) / _dry_speed_into(unit_type, route[i])
	return hours


## The same up to the border of its last province.
func _dry_hours_to_border(unit_type: String, route: Array) -> float:
	var from: int = route[-2]
	var to: int = route[-1]
	return _dry_hours(unit_type, route) - (distance_km(from, to) - border_km(from, to)) / _dry_speed_into(unit_type, to)


## Hours until a unit can attack a province: until it is at the border on its route there, or on the way from the
## province it stands in.
func hours_to(unit: int, target: int) -> float:
	var data: Dictionary = units[unit]
	var route: Array = data["route"].slice(0, data["route"].find(target) + 1) if data["route"].has(target) else [target]
	return maxf(0.0, _on_calendar(data["type"], _dry_hours_to_border(data["type"], [data["province"]] + route) - _hours_on_leg(unit)))


## How long a unit type takes from now to march a route up to the border of its last province.
func attack_hours(unit_type: String, route: Array) -> float:
	return _on_calendar(unit_type, _dry_hours_to_border(unit_type, route))


func distance_km(from: int, to: int) -> float:
	return (_provinces.get_province(from)["position_km"] as Vector2).distance_to(_provinces.get_province(to)["position_km"])


## How far the border is on the way from a province to the one next to it. Battles are fought there.
func border_km(from: int, to: int) -> float:
	var record: Dictionary = _provinces.get_province(from)
	return distance_km(from, to) * record["borders"][record["neighbours"].find(to)]


func _march() -> void:
	var ids: Array[int] = units.keys()
	ids.sort()
	for id: int in ids:
		if not units.has(id):
			continue  # disbanded this hour, when its country capitulated
		var data: Dictionary = units[id]
		if data["route"].is_empty() and data["progress_km"] >= 0.0:
			continue
		_sights.clear()
		var was_back: bool = data["progress_km"] < 0.0
		var speed: float = _speed_into(data["type"], data["province"]) if was_back else km_per_hour(id)
		var stood: float = data["progress_km"]
		data["progress_km"] = _km_in_an_hour(id)
		if data["progress_km"] < 0.0:
			continue
		if was_back:
			data["back_from"] = 0
			speed = _carry_over(id, speed)
		while not data["route"].is_empty():
			var next: int = data["route"][0]
			var border: float = border_km(data["province"], next)
			if data["progress_km"] >= border and is_stopped(id, next):
				if is_artillery(id):
					data["route"] = []
					data["back_from"] = next
					data["progress_km"] = -data["progress_km"]
					break
				data["progress_km"] = maxf(border, stood)  # stops at the border, or beyond it where it is, and attacks
				break
			if data["progress_km"] < distance_km(data["province"], next):
				break
			stood = 0.0
			data["progress_km"] -= distance_km(data["province"], next)
			data["back_from"] = data["province"] if is_scout(id) else 0
			data["province"] = data["route"].pop_front()
			speed = _carry_over(id, speed)
			_report({"type": "unit_moved", "unit": id, "province": data["province"]})
			if at_war(data["owner"], _controller[data["province"]]) and not is_scout(id):
				# Ground the enemy took from an ally goes back to it (ADR-037).
				var before: String = _owner[data["province"]]
				set_controller(data["province"], before if allied(data["owner"], before) else data["owner"])
			if not units.has(id):
				break
		if not units.has(id):
			continue
		if data["route"].is_empty() and data["progress_km"] >= 0.0:
			data["progress_km"] = 0.0
			_report({"type": "unit_arrived", "unit": id})


## Turns the km left over from a leg walked at this speed into km on the next leg, and returns its speed.
func _carry_over(unit: int, speed: float) -> float:
	var next: float = km_per_hour(unit)
	units[unit]["progress_km"] *= next / speed
	return next


## Whether a country at war with this one has units in the province, other than scouts on enemy ground.
func enemies_in(country: String, province: int) -> bool:
	for data: Dictionary in units.values():
		if data["province"] == province and at_war(country, data["owner"]) and not scouting(data["id"]):
			return true
	return false


## Whether a unit gets no further than the border of a province, because of the enemies there. Scouts slip past them.
func is_stopped(unit: int, province: int) -> bool:
	return not is_scout(unit) and enemies_in(units[unit]["owner"], province)


## Units at a border, attacking the province beyond: province -> unit IDs, in ID order.
func _attackers() -> Dictionary:
	var result: Dictionary = {}
	var ids: Array[int] = units.keys()
	ids.sort()
	for id: int in ids:
		var data: Dictionary = units[id]
		if data["route"].is_empty() or data["progress_km"] <= 0.0:
			continue
		var target: int = data["route"][0]
		if data["progress_km"] >= border_km(data["province"], target) and is_stopped(id, target):
			if not result.has(target):
				result[target] = []
			result[target].append(id)
	return result


func _defenders(province: int, attacking_countries: Array) -> Array[int]:
	var result: Array[int] = []
	for id: int in units:
		if units[id]["province"] == province and attacking_countries.any(at_war.bind(units[id]["owner"])) and not scouting(id):
			result.append(id)
	result.sort()
	return result


## Rebuilds which provinces are under attack and which units fight, reporting battles that start or end.
func _update_battles(report: bool = true) -> void:
	var attackers: Dictionary = _attackers()
	var before: Dictionary[int, Dictionary] = _battles
	_battles = {}
	_fighting.clear()
	for province: int in attackers:
		var countries: Array = _countries_of(attackers[province])
		var defenders: Array[int] = _defenders(province, countries)
		var losses: Dictionary = before.get(province, {}).get("losses", {})
		for id: int in attackers[province] + defenders:
			_fighting[id] = true
			losses[units[id]["owner"]] = losses.get(units[id]["owner"], 0.0)
		_battles[province] = {"countries": countries, "attackers": attackers[province], "defenders": defenders, "losses": losses}
	if _battles.keys() != before.keys() or _battles.keys().any(func(p: int) -> bool: return _battles[p]["attackers"] != before[p].get("attackers") or _battles[p]["defenders"] != before[p].get("defenders")):
		_sights.clear()
	if not report:
		return
	var battles: Dictionary[int, Dictionary] = _battles  # a listener may give orders, which rebuilds them
	var provinces: Array = battles.keys() + before.keys()
	provinces.sort()
	for province: int in provinces:
		if battles.has(province) and not before.has(province):
			_report({"type": "battle_started", "province": province})
		elif before.has(province) and not battles.has(province):
			var ended: Dictionary = before[province]
			# Won by the attackers when the defenders are gone and one of their divisions is left to move in.
			var won: bool = ended["attackers"].any(func(id: int) -> bool: return units.has(id) and not enemies_in(units[id]["owner"], province))
			var event: Dictionary = {"type": "battle_ended", "province": province, "attackers": ended["countries"], "won": won, "losses": ended["losses"]}
			_report(event)
			_note_battle(event)


## The countries of these units, in the order of the units.
func _countries_of(ids: Array) -> Array:
	var result: Array = []
	for id: int in ids:
		var country: String = unit(id)["owner"]
		if not result.has(country):
			result.append(country)
	return result


## Whether a country has divisions in the battle for a province.
func fights(country: String, province: int) -> bool:
	var fight: Dictionary = battle(province)
	return (fight.get("attackers", []) + fight.get("defenders", [])).any(func(id: int) -> bool: return units.has(id) and units[id]["owner"] == country)


## Whether artillery that shells a province adds to the attack on it: when not all attackers are its enemies, and some
## defender is (ADR-037).
func _supports(gun: int, province: int) -> bool:
	var country: String = units[gun]["owner"]
	var fight: Dictionary = battle(province)
	return fight.get("countries", []).any(func(other: String) -> bool: return not at_war(country, other)) \
		and fight["defenders"].any(func(id: int) -> bool: return units.has(id) and at_war(country, units[id]["owner"]))


## One hour of every battle (ADR-018), with one random draw per side, attackers first; a unit at 0
## strength is destroyed.
func _fight() -> void:
	_update_battles()
	var provinces: Array[int] = battle_provinces()
	var alive: Callable = func(id: int) -> bool: return units.has(id)
	for province: int in provinces:
		# A unit can fight in two battles; one destroyed in an earlier battle this hour is gone.
		var attacking_units: Array = _battles[province]["attackers"].filter(alive)
		var defending: Array = _battles[province]["defenders"].filter(alive)
		attacking_units = attacking_units.filter(func(id: int) -> bool: return not _hostile(defending, units[id]["owner"]).is_empty())
		defending = defending.filter(func(id: int) -> bool: return not _hostile(attacking_units, units[id]["owner"]).is_empty())
		if attacking_units.is_empty() or defending.is_empty():
			continue
		var strengths: Dictionary = {}
		var guns: Array = guns_on(province).filter(_supports.bind(province))
		for id: int in attacking_units + defending + guns:
			strengths[id] = units[id]["strength"]
		var attack_luck: float = _rng.randf_range(0.8, 1.2)
		var damage: Dictionary = battle_damage(province, attacking_units, defending, strengths, attack_luck, _rng.randf_range(0.8, 1.2), [], guns)
		var losses: Dictionary = _battles[province]["losses"]
		for id: int in damage:
			losses[units[id]["owner"]] += minf(damage[id], strengths[id])
			_damage(id, damage[id])
	if not provinces.is_empty():
		_update_battles()


## One hour of artillery fire outside battles (ADR-035), with one random draw per gun, in ID order. All fire at once.
func _shell() -> void:
	_shelled.clear()
	var ids: Array = units.keys().filter(is_artillery)
	if ids.is_empty():
		return
	ids.sort()
	var fire: Dictionary[int, int] = gunfire()
	for id: int in ids:
		if _shelling_is_over(id, fire.get(id, 0)):
			units[id]["shelling"] = 0
			_sights.clear()
			_report({"type": "unit_ordered", "unit": id})
		var target: int = units[id]["shelling"] if fire.has(id) else 0
		if units[id]["fired_at"] != target:
			units[id]["fired_at"] = target
			_sights.clear()
	var standing: Dictionary[int, Array] = _by_province()
	var strengths: Dictionary = {}
	for id: int in units:
		strengths[id] = units[id]["strength"]
	for id: int in ids:
		var target: int = fire.get(id, 0)
		var by_order: bool = units[id]["shelling"] != 0
		var country: String = units[id]["owner"]
		if target == 0 or by_order and _supports(id, target):
			continue  # those count in the battle
		var hit: Array = _hostile(standing[target], country)
		if not by_order:
			hit = hit.filter(func(gun: int) -> bool: return units[gun]["shelling"] == units[id]["province"] and fire.has(gun))
		var aim: float = 1.0 if is_scouted(country, target) else BLIND_SHELLING
		var damage: Dictionary = battle_damage(target, [], hit, strengths, _rng.randf_range(0.8, 1.2) * aim, 1.0, [], [id])
		for unit: int in hit:
			_shelled[unit] = true
			var spare: float = units[unit]["strength"] - SHELLING_LIMIT
			if spare > 0.0:
				_damage(unit, minf(damage[unit], spare))


## No enemy is left in the target, or the guns stand where they can't reach it. fires_at: where the unit fires now.
func _shelling_is_over(unit: int, fires_at: int) -> bool:
	var target: int = units[unit]["shelling"]
	if target == 0:
		return false
	if _stands(unit):
		return fires_at != target
	var country: String = units[unit]["owner"]
	return not at_war(country, _controller[target]) and not enemies_in(country, target)


## What one hour of battle costs each unit, defenders first (ADR-018): each side's damage, times its luck, is
## spread evenly over the other side, and a unit takes it at the attack against its own kind of target (ADR-032). A
## country hits only its enemies, or everyone on the other side when it isn't at war with any yet: a forecast.
## strengths: unit -> its strength; planned: those a plan would send; guns: artillery next
## door that shells the defenders, out of their reach (ADR-035); counts: how many alike a unit stands for, if not one.
func battle_damage(province: int, attacking_units: Array, defending: Array, strengths: Dictionary, attack_luck: float = 1.0, defence_luck: float = 1.0, planned: Array = [], guns: Array = [], counts: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {}
	for id: int in defending + attacking_units:
		result[id] = 0.0
	var number: Callable = func(sum: int, id: int) -> int: return sum + counts.get(id, 1)
	for volley: Array in _aims(attacking_units + guns, defending):
		var attack: Dictionary[String, float] = {"soft": 0.0, "armoured": 0.0}
		for id: int in volley[0]:
			var numbers: Dictionary = _stats(id)["attack"]
			var terrain: float = terrain_effect(units[id]["type"], province, "attack")
			var plan: float = plan_effect(id, province, planned.has(id))
			var supply: float = supply_effect(id)
			for kind: String in attack:
				attack[kind] += numbers[kind] * strengths[id] / 100.0 * terrain * plan * supply * counts.get(id, 1)
		var hit: int = volley[1].reduce(number, 0)
		for id: int in volley[1]:
			var stats: Dictionary = _stats(id)
			result[id] += attack[stats["target"]] * attack_luck * DAMAGE_SCALE / hit / (stats["defence"] * DEFENDER_BONUS)
	for volley: Array in _aims(defending, attacking_units):
		var defence: Dictionary[String, float] = {"soft": 0.0, "armoured": 0.0}
		for id: int in volley[0]:
			var numbers: Dictionary = _stats(id)["attack"]
			var supply: float = supply_effect(id)
			for kind: String in defence:
				defence[kind] += numbers[kind] * strengths[id] / 100.0 * supply * counts.get(id, 1)
		var hit: int = volley[1].reduce(number, 0)
		for id: int in volley[1]:
			var stats: Dictionary = _stats(id)
			result[id] += defence[stats["target"]] * defence_luck * DAMAGE_SCALE / hit / stats["defence"]
	return result


## Who fires at whom, as [units, their targets]: one entry unless some countries have other enemies than the rest.
func _aims(firing: Array, targets: Array) -> Array:
	var hit_by: Dictionary[String, Array] = {}  # country -> the units it hits
	var others: Array = _countries_of(targets)
	for country: String in _countries_of(firing):
		var enemies: Array = others.filter(at_war.bind(country))
		hit_by[country] = targets if enemies.size() in [0, others.size()] else targets.filter(func(id: int) -> bool: return enemies.has(unit(id)["owner"]))
	var result: Array = []
	for hit: Array in hit_by.values():
		if not result.any(func(volley: Array) -> bool: return volley[1] == hit):
			result.append([firing.filter(func(id: int) -> bool: return hit_by[unit(id)["owner"]] == hit), hit])
	return result


## The army a unit is in; 0 for none.
func army_of(unit: int) -> int:
	for army: int in armies:
		if armies[army]["units"].has(unit):
			return army
	return 0


## Moves units into an army: an existing one, AssignArmyCommand.NEW_ARMY or NO_ARMY. The caller checks them.
func assign_army(country: String, ids: Array, army: int) -> void:
	for id: int in ids:
		_drop_from_army(id, army)
	if army == AssignArmyCommand.NEW_ARMY:
		army = next_army_id
		next_army_id += 1
		armies[army] = {"id": army, "owner": country, "name": _free_army_name(country), "units": [], "front": "", "stretch": [], "detached": [], "plan": [], "drawn": [], "attacking": false, "waits": []}
	if army != AssignArmyCommand.NO_ARMY:
		for id: int in ids:
			if not armies[army]["units"].has(id):
				armies[army]["units"].append(id)
		armies[army]["units"].sort()
	_report({"type": "armies_changed"})


func _free_army_name(country: String) -> String:
	var taken: Array = armies.values().filter(func(a: Dictionary) -> bool: return a["owner"] == country).map(func(a: Dictionary) -> String: return a["name"])
	var number := 1
	while taken.has(army_name(number)):
		number += 1
	return army_name(number)


static func army_name(number: int) -> String:
	var suffix := "th"
	if number / 10 % 10 != 1:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(number % 10, "th")
	return "%d%s Army" % [number, suffix]


## Gives an army a front, or none with ""; all its units belong to it again and take their places at once. With another
## stretch than before, those marching over own ground stop at the next province to be placed anew.
func set_front(army: int, enemy: String, stretch: Array = []) -> void:
	together(func() -> void:
		if armies[army]["front"] != enemy:
			armies[army]["plan"] = []
			armies[army]["drawn"] = []
			armies[army]["attacking"] = false
		armies[army]["front"] = enemy
		armies[army]["detached"] = []
		if armies[army]["stretch"] != stretch:
			armies[army]["stretch"] = stretch.duplicate()
			for id: int in armies[army]["units"]:
				var path: Array = [units[id]["province"]] + units[id]["route"]
				if path.size() > 1 and path.all(func(p: int) -> bool: return friendly(armies[army]["owner"], p)):
					set_route(id, PackedInt32Array([route_start(id)]))
		_report({"type": "armies_changed"})
		if not is_attacker(armies[army]["owner"]):  # those run by themselves
			Fronts.run(self, true, Offensive.armies_of(self, armies[army]["owner"])))


## The border is gone: the army stays where it is.
func end_front(army: int) -> void:
	var enemy: String = armies[army]["front"]
	armies[army]["front"] = ""
	armies[army]["stretch"] = []
	armies[army]["detached"] = []
	armies[army]["plan"] = []
	armies[army]["drawn"] = []
	armies[army]["attacking"] = false
	_report({"type": "armies_changed"})
	_report({"type": "front_ended", "army": army, "enemy": enemy})


## Nothing of an army's stretch is left on the border: it covers the whole border again.
func end_stretch(army: int) -> void:
	armies[army]["stretch"] = []
	_report({"type": "armies_changed"})
	_report({"type": "stretch_ended", "army": army, "enemy": armies[army]["front"]})


## Ground taken from the enemy joins one stretch facing it (ADR-028): the one it was in before, else that of the army
## whose division took it, else of the first army with a stretch next to it.
func _extend_stretch(province: int, enemy: String) -> void:
	var country: String = controller_of(province)
	var ids: Array = armies.keys().filter(func(a: int) -> bool:
		return friendly(armies[a]["owner"], province) and armies[a]["front"] == enemy and not armies[a]["stretch"].is_empty())
	if ids.any(func(a: int) -> bool: return armies[a]["stretch"].has(province)):
		return
	ids.sort()
	var takers: Array = ids.filter(func(a: int) -> bool:
		return armies[a]["units"].any(func(u: int) -> bool: return units[u]["province"] == province and holds_ground(u) and not armies[a]["detached"].has(u)))
	var beside: Array = ids.filter(func(a: int) -> bool:
		return neighbours(province).any(func(n: int) -> bool: return armies[a]["stretch"].has(n) and _controller[n] == country))
	for army: int in (takers + beside).slice(0, 1):
		armies[army]["stretch"].append(province)


## A stretch that loses a province to the country it faces falls back to the provinces behind it of the country that lost
## it: those that weren't on that border yet.
func _pull_back_stretches(province: int, country: String) -> void:
	var enemy: String = controller_of(province)
	var behind: Array = Array(neighbours(province)).filter(func(n: int) -> bool:
		return controller_of(n) == country and not neighbours(n).any(func(o: int) -> bool: return o != province and controller_of(o) == enemy))
	for army: int in armies:
		var data: Dictionary = armies[army]
		if (data["owner"] == country or allied(data["owner"], country)) and data["front"] == enemy and data["stretch"].has(province):
			data["stretch"].append_array(behind.filter(func(n: int) -> bool: return not data["stretch"].has(n)))


## The provinces an army is to attack, in order; the caller checks them. Without any, it stops attacking. Those it has
## taken already keep their place in the drawn plan, unless this is another plan or they are what is dropped from its end.
func set_plan(army: int, targets: Array) -> void:
	var data: Dictionary = armies[army]
	var finished: bool = data["plan"].all(is_behind_front.bind(data))
	var shortened: bool = targets == data["plan"].slice(0, targets.size())
	var drawn: Array = [] if finished else data["drawn"].filter(func(p: int) -> bool:
		return targets.has(p) or not data["plan"].has(p) or not shortened and is_behind_front(p, data))
	drawn.append_array(targets.filter(func(p: int) -> bool: return not drawn.has(p)))
	data["drawn"] = drawn if not targets.is_empty() and drawn.filter(targets.has) == targets else targets.duplicate()
	data["plan"] = targets.duplicate()
	armies[army]["attacking"] = armies[army]["attacking"] and not targets.is_empty()
	_report({"type": "armies_changed"})


func run_plan(army: int, start: bool) -> void:
	together(func() -> void:
		armies[army]["attacking"] = start
		_report({"type": "armies_changed"})
		if not is_attacker(armies[army]["owner"]):  # those run by themselves
			Fronts.run(self, true, Offensive.armies_of(self, armies[army]["owner"])))


## Whether a province is on an army's side of its front: its country or an ally holds it, and that is not the one it faces.
## The army can attack from there, and as a target it is taken.
func is_behind_front(province: int, army: Dictionary) -> bool:
	return friendly(army["owner"], province) and _controller[province] != army["front"]


## Taken targets leave an army's plan, and those the enemy took back return to their place in it (ADR-031). A plan
## with nothing left is forgotten.
func update_plan(army: int) -> void:
	var data: Dictionary = armies[army]
	var left: Array = data["drawn"].filter(func(p: int) -> bool:
		return not is_behind_front(p, data) and (data["plan"].has(p) or _controller[p] == data["front"]))
	if left != data["plan"]:
		data["plan"] = left
		if left.is_empty():
			data["drawn"] = []
		_report({"type": "armies_changed"})


## An army stops attacking by itself: its plan is "done", or its next target is "unreachable" or it is "too_weak"
## for it.
func halt_plan(army: int, reason: String, target: int) -> void:
	armies[army]["attacking"] = false
	_report({"type": "armies_changed"})
	_report({"type": "plan_halted", "army": army, "reason": reason, "province": target})


## An army pulls its divisions out of a battle by itself, too weak to go on.
func report_broken_off(army: int, target: int, without_guns: bool = false) -> void:
	_report({"type": "attack_broken_off", "army": army, "province": target, "without_guns": without_guns})


## An order by hand takes a unit off its army's front until the front is given again.
func detach(unit: int) -> void:
	var army: int = army_of(unit)
	if army != 0 and not armies[army]["front"].is_empty() and not armies[army]["detached"].has(unit):
		armies[army]["detached"].append(unit)
		_report({"type": "armies_changed"})


## Whether a unit stands still, out of battle, and isn't shelling.
func is_idle(unit: int) -> bool:
	return _stands(unit) and units[unit]["shelling"] == 0


## A destroyed unit leaves its army.
func _leave_army(unit: int) -> void:
	if army_of(unit) != 0:
		_drop_from_army(unit)
		_report({"type": "armies_changed"})


## Takes a unit out of its army, unless that is the one to keep; an army without units is gone.
func _drop_from_army(unit: int, keep: int = 0) -> void:
	var army: int = army_of(unit)
	if army == 0 or army == keep:
		return
	armies[army]["units"].erase(unit)
	armies[army]["detached"].erase(unit)
	if armies[army]["units"].is_empty():
		armies.erase(army)


## What the units on one side are to those on the other, for attack_power (ADR-032): the share of them that is each
## kind of target; and staying, their defence for every point they fire at each kind. No units means unknown ones:
## UNKNOWN_TYPE.
func opposition(ids: Array) -> Dictionary:
	var targets: Dictionary[String, float] = {"soft": 0.0, "armoured": 0.0}
	var fire: Dictionary[String, float] = {"soft": 0.0, "armoured": 0.0}
	var defence := 0.0
	for id: int in ids:
		var stats: Dictionary = _stats(id)
		var strength: float = unit(id)["strength"] / 100.0
		targets[stats["target"]] += 1.0
		defence += stats["defence"] * strength
		for kind: String in fire:
			fire[kind] += stats["attack"][kind] * strength
	for kind: String in targets:
		targets[kind] /= maxi(1, ids.size())  # at the end, so that all of one kind is exactly 1 and equal threats stay equal
	if ids.is_empty():
		var stats: Dictionary = unit_types[UNKNOWN_TYPE]
		targets[stats["target"]] = 1.0
		defence = stats["defence"]
		fire.assign(stats["attack"])
	return {"targets": targets, "staying": {"soft": defence / fire["soft"], "armoured": defence / fire["armoured"]}}


## The attack of a unit type against a mix of targets, given as the share of each kind.
func attack_against(unit_type: String, targets: Dictionary) -> float:
	var numbers: Dictionary = unit_types[unit_type]["attack"]
	return numbers["soft"] * targets["soft"] + numbers["armoured"] * targets["armoured"]


## How well a unit suits an attack on this province against these units (from opposition), to choose between units: the
## mean of the damage it does and the damage it can take from them, times its strength. Terrain weakens only the damage
## it does. Whether an attack is wise is up to Odds.
func attack_power(unit: int, province: int, against: Dictionary) -> float:
	var stats: Dictionary = _stats(unit)
	var dealt: float = attack_against(units[unit]["type"], against["targets"]) * terrain_effect(units[unit]["type"], province, "attack") * supply_effect(unit)
	return sqrt(dealt * stats["defence"] * against["staying"][stats["target"]]) * units[unit]["strength"] / 100.0


## The units a unit is in battle with; none when it isn't.
func opponents(unit: int) -> Array:
	var fight: Dictionary = battle(battle_of(unit))
	if fight.is_empty():
		return []
	return fight["defenders" if fight["attackers"].has(unit) else "attackers"].filter(func(id: int) -> bool: return units.has(id) and at_war(units[unit]["owner"], units[id]["owner"]))


## What a plan adds to a unit's attack on a province: only when the plan sent it there, or would, not an order by
## hand (ADR-025).
func plan_effect(id: int, province: int, planned: bool = false) -> float:
	return PLAN_BONUS if planned or unit(id)["by_plan"] and unit(id)["route"].has(province) else 1.0


func _stats(id: int) -> Dictionary:
	return unit_types[units[id]["type"] if id > 0 else UNKNOWN_TYPE]


func _damage(unit: int, amount: float) -> void:
	units[unit]["strength"] -= amount
	if units[unit]["strength"] <= 0.0:
		units.erase(unit)
		_fighting.erase(unit)
		_leave_army(unit)
		_report({"type": "unit_destroyed", "unit": unit})
	else:
		_report({"type": "unit_damaged", "unit": unit})


func neighbours(province: int) -> Array:
	return _provinces.get_province(province)["neighbours"]


func provinces_owned_by(country: String) -> Array[int]:
	var result: Array[int] = []
	for province: int in _owner:
		if _owner[province] == country:
			result.append(province)
	return result


## The provinces a country has on the map of 1939, whoever holds them now.
func homeland(country: String) -> Array:
	return _provinces.ids().filter(func(p: int) -> bool: return _provinces.get_province(p)["country_1939"] == country)


func provinces_controlled_by(country: String) -> Array[int]:
	return provinces_controlled_by_any([country])


func provinces_controlled_by_any(countries: Array) -> Array[int]:
	var result: Array[int] = []
	for province: int in _controller:
		if countries.has(_controller[province]):
			result.append(province)
	return result


func country_tags() -> Array[String]:
	return _countries


func is_factory(province: int) -> bool:
	return has_province(province) and _provinces.get_province(province).get("factory", false)


func queue(province: int) -> Array:
	return _queues.get(province, [])


## Whether a country can order this unit type in this province: a factory it owns and controls, and
## enough of every resource the unit costs.
func can_build(country: String, province: int, unit_type: String) -> bool:
	if not unit_types.has(unit_type) or not is_factory(province):
		return false
	if _owner[province] != country or _controller[province] != country:
		return false
	var cost: Dictionary = unit_types[unit_type]["cost"]
	var stock: Dictionary = stockpile(country)
	return cost.keys().all(func(resource: String) -> bool: return stock[resource] >= cost[resource])


## Pays for a unit and puts it at the back of the factory's queue; check can_build first.
func queue_build(country: String, province: int, unit_type: String) -> void:
	var stock: Dictionary = stockpile(country)
	var cost: Dictionary = unit_types[unit_type]["cost"]
	for resource: String in cost:
		stock[resource] -= cost[resource]
	stockpiles[country] = stock
	if not _queues.has(province):
		_queues[province] = []
	_queues[province].append({"owner": country, "type": unit_type, "hours_left": int(unit_types[unit_type]["build_days"]) * 24})
	_report({"type": "build_queued", "province": province})
	_report({"type": "resources_changed"})


func _build() -> void:
	var provinces: Array = _queues.keys()
	provinces.sort()
	for province: int in provinces:
		var order: Dictionary = _queues[province][0]
		order["hours_left"] -= 1
		if order["hours_left"] > 0:
			continue
		_queues[province].pop_front()
		if _queues[province].is_empty():
			_queues.erase(province)
		var unit: int = add_unit(order["owner"], province, order["type"])
		_report({"type": "unit_built", "unit": unit, "province": province})


func stockpile(country: String) -> Dictionary:
	return stockpiles.get(country, _no_resources())


## What a country earns a day (ADR-019): the yield of the provinces it controls, half for those it
## occupies, plus its imports.
func daily_income(country: String) -> Dictionary:
	var income: Dictionary = _no_resources()
	var imported: Dictionary = imports.get(country, {})
	for resource: String in imported:
		income[resource] += imported[resource]
	for province: int in _controller:
		if _controller[province] != country:
			continue
		var share: float = 1.0 if _owner[province] == country else 0.5
		var yields: Dictionary = _provinces.get_province(province).get("resources", {})
		for resource: String in yields:
			income[resource] += yields[resource] * share
	return income


static func _no_resources() -> Dictionary:
	return {"manpower": 0.0, "steel": 0.0, "oil": 0.0}


func _collect_income() -> void:
	for country: String in _countries:
		var income: Dictionary = daily_income(country)
		var stock: Dictionary = stockpile(country)
		for resource: String in income:
			var net: float = income[resource] - (upkeep(country) if resource == "manpower" else 0.0)
			stock[resource] = clampf(stock[resource] + net, 0.0, maxf(stock[resource], FULL_DAYS * income[resource]))
		stockpiles[country] = stock
	_tell_manpower()
	_report({"type": "resources_changed"})


## Tells the player that manpower runs out, or that it has.
func _tell_manpower() -> void:
	if player.is_empty():
		return
	var net: float = net_income(player)["manpower"]
	var left: float = stockpile(player)["manpower"]
	if net >= 0.0 or left > LOW_DAYS * -net:
		return
	var type: String = "manpower_low" if left > 0.0 else "manpower_out"
	if news.any(func(n: Dictionary) -> bool: return n["type"] == type and n["hour"] > hour - NEWS_AGAIN * 24):
		return
	var note: Dictionary = {"type": type, "country": player, "days": ceili(left / -net), "divisions": divisions_of(player), "keeps": keeps(player)}
	_report(note)
	_note(note.duplicate())


func divisions_of(country: String) -> int:
	return units.values().filter(func(u: Dictionary) -> bool: return u["owner"] == country).size()


## What a country's divisions cost a day (ADR-048): manpower, less for those that are weakened.
func upkeep(country: String) -> float:
	var result := 0.0
	for data: Dictionary in units.values():
		if data["owner"] == country:
			result += UPKEEP * data["strength"] / 100.0
	return result


## The income that is left after upkeep.
func net_income(country: String) -> Dictionary:
	var income: Dictionary = daily_income(country)
	income["manpower"] -= upkeep(country)
	return income


## How many divisions at full strength a country's income can keep.
func keeps(country: String) -> int:
	return kept_by(daily_income(country))


static func kept_by(income: Dictionary) -> int:
	return floori(income["manpower"] / UPKEEP)


## Whether a country has no manpower left for all its divisions.
func is_short(country: String) -> bool:
	return stockpile(country)["manpower"] <= 0.0 and net_income(country)["manpower"] < 0.0


## Whether a stock doesn't grow any more because it is full; one that goes down isn't.
func is_full(country: String, resource: String) -> bool:
	var most: float = FULL_DAYS * daily_income(country)[resource]
	return most > 0.0 and stockpile(country)[resource] >= most and net_income(country)[resource] >= 0.0


## Whether a country's divisions in a province get supplies (ADR-046): over ground of its own and its allies from a
## capital, factory or port of one of them that its owner still holds. Always for a country without a capital on the map.
func is_supplied(country: String, province: int) -> bool:
	if not _supplied.has(country):
		_supplied[country] = _find_supplied(country)
	return not capitals.has(country) or _supplied[country].has(province)


func _find_supplied(country: String) -> Dictionary:
	var friends: Array = _countries.filter(func(tag: String) -> bool: return tag == country or allied(country, tag))
	var ground: Array[int] = provinces_controlled_by_any(friends)
	var left: Dictionary[int, bool] = {}
	for province: int in ground:
		left[province] = true
	var next: Array[int] = ground.filter(func(p: int) -> bool: return _owner[p] == _controller[p] \
		and (is_factory(p) or capitals.get(_owner[p]) == p or _provinces.get_province(p).get("port", false)))
	var result: Dictionary[int, bool] = {}
	while not next.is_empty():
		var province: int = next.pop_back()
		if left.erase(province):
			result[province] = true
			next.append_array(neighbours(province))
	return result


## Counts the hours that each unit is cut off, and tells the player about its own.
func _supply() -> void:
	var news_of: Dictionary[int, int] = {}
	for data: Dictionary in units.values():
		var country: String = data["owner"]
		var supplied: bool = is_supplied(country, data["province"]) or scouting(data["id"]) and neighbours(data["province"]).any(func(p: int) -> bool: return is_supplied(country, p))
		data["cut_off"] = 0 if supplied else data["cut_off"] + 1
		if country == player and data["cut_off"] == CUT_OFF_NEWS:
			news_of[data["province"]] = news_of.get(data["province"], 0) + 1
	if not news_of.is_empty():
		var most: int = news_of.values().max()
		var divisions: int = news_of.values().reduce(func(a: int, b: int) -> int: return a + b)
		var note: Dictionary = {"type": "cut_off", "province": news_of.find_key(most), "divisions": divisions, "more": news_of.size() - 1}
		_report(note.duplicate())
		_note(note)


## The share of its attack that a unit keeps without supplies.
func supply_effect(id: int) -> float:
	var hours: int = units[id]["cut_off"] if id > 0 else 0
	return maxf(LEAST_ATTACK, 1.0 - CUT_OFF_ATTACK * (maxi(0, hours - SUPPLIES_LAST) / 24))


func _recover() -> void:
	var short: Array = _countries.filter(is_short)
	for id: int in units:
		var data: Dictionary = units[id]
		if data["cut_off"] >= SUPPLIES_LAST:
			data["strength"] = minf(data["strength"], maxf(CUT_OFF_STRENGTH, data["strength"] - CUT_OFF_LOSS / 24.0))
		elif short.has(data["owner"]):
			if hour % 24 == 0:
				data["strength"] = minf(data["strength"], maxf(CUT_OFF_STRENGTH, data["strength"] - SHORT_LOSS))
		elif data["strength"] < 100.0 and not _fighting.has(id) and not _shelled.has(id) and friendly(data["owner"], data["province"]):
			data["strength"] = minf(100.0, data["strength"] + recovery(data["province"]))


## The strength a unit in a province recovers in an hour now.
func recovery(province: int) -> float:
	return RECOVERY_PER_HOUR * Seasons.recovery(season, terrain_of(province))


## Tells listeners the date after it was set by hand.
func report_time() -> void:
	_report({"type": "time_changed", "hour": hour})


func _report(event: Dictionary) -> void:
	if event["type"] in SIGHT_EVENTS:
		_sights.clear()
	if event["type"] in SUPPLY_EVENTS:
		_supplied.clear()
	if _ticking:
		_tick_events.append(event)
	else:
		events.emit([event] as Array[Dictionary])


## Adds to the news, once the player has a country.
func _note(note: Dictionary) -> void:
	if player.is_empty():
		return
	note["hour"] = hour
	news.append(note)
	if news.size() > NEWS_KEPT:
		news.pop_front()
	if note["type"] in HEADLINES:
		_report({"type": "headline", "note": note})


func _note_battle(event: Dictionary) -> void:
	if event["losses"].has(player):
		_note({"type": "battle", "province": event["province"], "attackers": event["attackers"], "won": event["won"], "losses": event["losses"], "enemies": enemies_among(event["losses"].keys())})


## Which of these countries the player fights or has beaten.
func enemies_among(countries: Array) -> Array:
	return countries.filter(func(tag: String) -> bool: return at_war(player, tag) or beaten.has(tag))


## The game hour of a date as from date_of.
static func hour_of(date: Dictionary) -> int:
	return (int(Time.get_unix_time_from_datetime_dict(date.merged({"minute": 0, "second": 0}))) - START_UNIX) / 3600


## Calendar date of a game hour: year, month, day and hour.
static func date_of(game_hour: int) -> Dictionary:
	var date: Dictionary = Time.get_datetime_dict_from_unix_time(START_UNIX + game_hour * 3600)
	return {"year": date["year"], "month": date["month"], "day": date["day"], "hour": date["hour"]}


func to_dict() -> Dictionary:
	var battle_losses: Dictionary = {}
	for province: int in _battles:
		battle_losses[province] = _battles[province]["losses"].duplicate()
	return {
		"version": SAVE_VERSION,
		"hour": hour,
		"rng_seed": rng_seed,
		"next_unit_id": next_unit_id,
		"countries": _countries.duplicate(),
		"owner": _owner.duplicate(),
		"controller": _controller.duplicate(),
		"units": units.duplicate(true),
		"wars": _wars.keys(),
		"armies": armies.duplicate(true),
		"next_army_id": next_army_id,
		"aims": aims.duplicate(true),
		"news": news.duplicate(true),
		"beaten": beaten.duplicate(),
		"objectives": objectives.duplicate(true),
		"player": player,
		"ai_enabled": ai_enabled,
		"stockpiles": stockpiles.duplicate(true),
		"imports": imports.duplicate(true),
		"queues": _queues.duplicate(true),
		"rng_state": str(_rng.state),
		"battles": battle_losses,
	}


## Full precision. Godot can read a float back one bit off; SaveFile stores floats exactly.
func to_json() -> String:
	return JSON.stringify(to_dict(), "", true, true)


static func from_json(text: String, provinces: ProvinceIndex) -> GameState:
	return from_dict(JSON.parse_string(text), provinces)


## JSON turns ints into floats and int keys into strings; this turns them back.
static func from_dict(data: Dictionary, provinces: ProvinceIndex) -> GameState:
	assert(int(data["version"]) == SAVE_VERSION, "unknown save version")
	var state := GameState.new()
	state._use_map(provinces)
	state.hour = int(data["hour"])
	state.rng_seed = int(data["rng_seed"])
	state.next_unit_id = int(data["next_unit_id"])
	state._countries.assign(data["countries"])
	for key: Variant in data["owner"]:
		state._owner[int(key)] = data["owner"][key]
	for key: Variant in data["controller"]:
		state._controller[int(key)] = data["controller"][key]
	for key: Variant in data["units"]:
		var unit: Dictionary = data["units"][key]
		unit["id"] = int(unit["id"])
		unit["province"] = int(unit["province"])
		unit["route"] = unit["route"].map(func(p: float) -> int: return int(p))
		unit["progress_km"] = float(unit["progress_km"])
		unit["strength"] = float(unit["strength"])
		unit["back_from"] = int(unit["back_from"])
		unit["back_over"] = unit.get("back_over", []).map(func(p: float) -> int: return int(p))  # not in saves from before ADR-030
		unit["shelling"] = int(unit.get("shelling", 0))  # nor from before ADR-035
		unit["fired_at"] = int(unit.get("fired_at", 0))  # nor from before ADR-039
		unit["retaking"] = unit.get("retaking", false)
		unit["cut_off"] = int(unit.get("cut_off", 0))  # nor from before ADR-046
		state.units[int(key)] = unit
	state.next_army_id = int(data["next_army_id"])
	for key: Variant in data["armies"]:
		var army: Dictionary = data["armies"][key]
		army["id"] = int(army["id"])
		army["stretch"] = army.get("stretch", [])  # the M6 preview saved none
		army["drawn"] = army.get("drawn", army["plan"])  # nor this
		army["waits"] = army.get("waits", [])  # not in older saves
		for list: String in ["units", "stretch", "detached", "plan", "drawn", "waits"]:
			army[list] = army[list].map(func(u: float) -> int: return int(u))
		state.armies[int(key)] = army
	state.aims = data.get("aims", {})  # nor these: such a game goes on without attacks
	for note: Dictionary in data.get("news", []):  # not in saves from before #199
		for key: String in ["hour", "province", "divisions", "days", "keeps", "more", "objective"]:
			if note.has(key):
				note[key] = int(note[key])
		state.news.append(note)
	state.beaten.assign(data.get("beaten", []))  # nor this
	state.objectives = data.get("objectives", {})  # nor these: such a game is won by beating every enemy
	for goals: Array in state.objectives.values():
		goals.map(Objectives.typed)
	state.player = data["player"]
	state.ai_enabled = data["ai_enabled"]
	for tag: String in data["stockpiles"]:
		state.stockpiles[tag] = data["stockpiles"][tag]
	for key: Variant in data["queues"]:
		var orders: Array = data["queues"][key]
		for order: Dictionary in orders:
			order["hours_left"] = int(order["hours_left"])
		state._queues[int(key)] = orders
	for tag: String in data["imports"]:
		state.imports[tag] = data["imports"][tag]
	state._rng.seed = state.rng_seed
	state._rng.state = int(data["rng_state"])
	for key: Variant in data["battles"]:
		state._battles[int(key)] = {"losses": data["battles"][key]}
	for key: Variant in data["wars"]:
		state._wars[key] = true
	state._find_allies()
	assert(state._owner.size() == provinces.size(), "save does not match the map")
	state._update_battles(false)
	return state
