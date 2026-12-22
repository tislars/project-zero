extends SceneTree
## Plays the Netherlands against Belgium without a screen, to see whether planning beats brute force (ADR-025, ADR-031,
## `make balance`). Every way has the same army and gets no new divisions; its days count from the declaration of war.
## - planned: SetFront, SetPlan and RunPlan, as a player would do it.
## - planned over Liège: the same with another plan, through the hills.
## - brute, from the front: the same start, spread along the border, then every division at the capital by hand.
## - brute, with a plan: from the front as well, by an army with a plan that is drawn but never started.
## - brute, from home: the same, but straight from the factories, without a front first.
## Then Germany against Poland by plan, with one army and with four that each hold a part of the border, and by brute force.
## Options: --seeds=N --first=N (the first seed) --sizes=5,7,9,12 --only=campaign|world --trace (the events of the first seed).

const ME := "NLD"
const ENEMY := "BEL"
const MAX_DAYS := 60
const WORLD_DAYS := 180
## Targets in each German plan.
const PLAN_SIZE := 4
## Where the divisions beyond the 1939 ones start: the Dutch factories.
const FACTORIES: Array[String] = ["The Hague", "Amsterdam", "Flevoland"]
const PLANNED := "planned"
const OVER_LIEGE := "planned over Liège"
const FROM_FRONT := "brute, from the front"
const WITH_PLAN := "brute, with a plan"
const FROM_HOME := "brute, from home"
const PLANS: Dictionary[String, Array] = {
	PLANNED: ["Antwerp", "Brussels", "West Flanders"],
	OVER_LIEGE: ["Liège", "Brussels", "Antwerp"],
	WITH_PLAN: ["Antwerp", "Brussels", "West Flanders"],
}
## What a player adds when the plan is carried out and Belgium still stands.
const AFTERWARDS: Array[String] = ["Antwerp", "Brussels", "West Flanders", "Hainaut", "Liège", "Belgian Luxembourg"]

var _provinces: ProvinceIndex
var _names: Dictionary = {}
var _trace := false


func _initialize() -> void:
	var args: Dictionary = {"seeds": "5", "first": "1", "sizes": "5,7,9,12", "only": ""}
	for arg: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	_provinces = ProvinceIndex.load_from("res://data/provinces.json")
	for id: int in _provinces.ids():
		var record: Dictionary = _provinces.get_province(id)
		_names[[record["country_1939"], record["name"]]] = id
	var seeds := int(args["seeds"])
	var first := int(args["first"])
	if args["only"] != "world":
		print("| Divisions | Way | Won | Days (min-max) | Divisions destroyed | Strength lost, in divisions |")
		print("| --- | --- | --- | --- | --- | --- |")
		for size: String in args["sizes"].split(","):
			for way: String in [PLANNED, OVER_LIEGE, FROM_FRONT, WITH_PLAN, FROM_HOME]:
				var results: Array = []
				for p_seed: int in range(first, first + seeds):
					_trace = args.has("trace") and p_seed == first
					results.append(_campaign(p_seed, int(size), way))
				_print_row(int(size), way, results)
	if args["only"] != "campaign":
		for armies: int in [1, 4, 0]:
			_print_row("DEU-POL", "brute" if armies == 0 else "planned, armies: %d" % armies, range(first, first + seeds).map(func(p_seed: int) -> Dictionary: return _poland(p_seed, armies)))
		_idle()
	quit()


func _new_state(p_seed: int, player: String) -> GameState:
	var tags: Array[String] = []
	for country: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		tags.append(country["tag"])
	var state := GameState.create(_provinces, tags, p_seed)
	Scenario.apply(Scenario.load_from(Scenario.PATH_1939), state)
	state.player = player
	state.ai_enabled = true
	return state


func _campaign(p_seed: int, size: int, way: String) -> Dictionary:
	var state: GameState = _new_state(p_seed, ME)
	var mine: Array = _units(state, ME)
	while mine.size() < size:
		mine.append(state.add_unit(ME, _names[[ME, FACTORIES[mine.size() % FACTORIES.size()]]]))
	AssignArmyCommand.new(ME, mine).apply(state)
	var army: int = state.army_of(mine[0])
	if way != FROM_HOME:
		SetFrontCommand.new(ME, army, ENEMY).apply(state)
	while not mine.all(func(id: int) -> bool: return state.is_idle(id)):
		state.tick()
	DeclareWarCommand.new(ME, ENEMY).apply(state)
	var began: int = state.hour
	if PLANS.has(way):
		SetPlanCommand.new(ME, army, PLANS[way].map(func(n: String) -> int: return _names[[ENEMY, n]])).apply(state)
	if way in [PLANNED, OVER_LIEGE]:
		RunPlanCommand.new(ME, army, true).apply(state)
	elif way != WITH_PLAN:
		AssignArmyCommand.new(ME, mine, AssignArmyCommand.NO_ARMY).apply(state)
	var losses := 0.0
	while not state.is_defeated(ENEMY) and state.hour < began + MAX_DAYS * 24 and not _units(state, ME).is_empty():
		if way in [PLANNED, OVER_LIEGE]:
			_steer(state, army)
		else:
			_charge(state, ME, ENEMY)
		var before: Dictionary = _strengths(state, ME)
		var happened: Array = state.tick()
		losses += _lost(state, before)
		if _trace:
			_log(state, happened, began)
	var left: Array = _units(state, ME)
	return {
		"won": state.is_defeated(ENEMY), "days": (state.hour - began) / 24.0, "lost": size - left.size(),
		"losses": losses,
	}


## The player gives a plan that is done or blocked new targets at once, and tries one that was too weak again a day later.
func _steer(state: GameState, army: int) -> void:
	if not state.armies.has(army) or state.armies[army]["attacking"]:
		return
	var plan: Array = state.armies[army]["plan"]
	if plan.is_empty() or not state.neighbours(plan[0]).any(func(n: int) -> bool: return state.controller_of(n) == ME):
		for place: String in AFTERWARDS:
			if SetPlanCommand.new(ME, army, [_names[[ENEMY, place]]]).apply(state):
				break
	elif state.hour % 24 != 0:
		return
	RunPlanCommand.new(ME, army, true).apply(state)


## Every division that stands still goes for the capital, and once that is taken for the nearest province left.
func _charge(state: GameState, country: String, enemy: String) -> void:
	var targets: Array = [state.capitals[enemy]]
	if state.controller_of(targets[0]) == country:
		targets = state.provinces_controlled_by(enemy)
	_advance(state, country, targets)


func _advance(state: GameState, country: String, targets: Array) -> void:
	for id: int in _units(state, country):
		if state.is_idle(id) and not targets.is_empty():
			var here: int = state.units[id]["province"]
			targets.sort_custom(func(a: int, b: int) -> bool: return state.distance_km(here, a) < state.distance_km(here, b))
			MoveUnitCommand.new(id, targets[0]).apply(state)


## Germany against Poland, with every division and every new infantry division: by plan in this many armies, or
## without any each at the nearest Polish province.
func _poland(p_seed: int, armies: int) -> Dictionary:
	var state: GameState = _new_state(p_seed, "DEU")
	var losses := 0.0
	var destroyed := 0
	while not state.is_defeated("POL") and state.hour < WORLD_DAYS * 24:
		if state.hour % 24 == 0:
			BuildUnitCommand.new("DEU", state.capitals["DEU"], "infantry").apply(state)
			if armies > 0:
				_command(state, armies, "DEU", "POL")
		if armies == 0:
			_advance(state, "DEU", state.provinces_controlled_by("POL"))
		var before: Dictionary = _strengths(state, "DEU")
		state.tick()
		losses += _lost(state, before)
		destroyed += before.keys().filter(func(id: int) -> bool: return not state.units.has(id)).size()
	return {"won": state.is_defeated("POL"), "days": state.hour / 24.0, "lost": destroyed, "losses": losses}


## The player gives each army a part of the border, seen from the enemy's capital, and the divisions that start nearest
## to it. Once a day new divisions join the smallest army, and every plan is filled up: from the last target on towards
## that capital.
func _command(state: GameState, count: int, country: String, enemy: String) -> void:
	var capital: int = state.capitals[enemy]
	var new: Array = _units(state, country).filter(func(id: int) -> bool: return state.army_of(id) == 0)
	if state.armies.is_empty():
		var abroad: Array = _allied_ground(state, country, enemy)
		var ground: Array = Fronts.border(state, country, enemy) if abroad.is_empty() else abroad
		var bearing: Callable = func(p: int) -> float: return fposmod((_centre(p) - _centre(capital)).angle() + PI / 2.0, TAU)
		ground.sort_custom(func(a: int, b: int) -> bool: return bearing.call(a) < bearing.call(b))
		new.sort_custom(func(a: int, b: int) -> bool: return bearing.call(state.units[a]["province"]) < bearing.call(state.units[b]["province"]))
		for i: int in count:
			var ids: Array = new.slice(i * new.size() / count, (i + 1) * new.size() / count)
			if ids.is_empty():
				continue
			AssignArmyCommand.new(country, ids).apply(state)
			var stretch: Array = abroad if count == 1 else ground.slice(i * ground.size() / count, (i + 1) * ground.size() / count)
			SetFrontCommand.new(country, state.army_of(ids[0]), enemy, stretch).apply(state)
	elif not new.is_empty():
		var smallest: Array = state.armies.keys()
		smallest.sort_custom(func(a: int, b: int) -> bool: return state.armies[a]["units"].size() < state.armies[b]["units"].size())
		AssignArmyCommand.new(country, new, smallest[0]).apply(state)
	for army: int in state.armies:
		var ground: Array = Fronts.covered(state, state.armies[army])
		var plan: Array = state.armies[army]["plan"].filter(func(p: int) -> bool: return state.controller_of(p) == enemy)
		var others: Array = []
		for other: int in state.armies:
			if other != army:
				others.append_array(state.armies[other]["plan"])
		while plan.size() < PLAN_SIZE and not ground.is_empty():
			var next: Array = state.provinces_controlled_by(enemy).filter(func(p: int) -> bool:
				return not plan.has(p) and not others.has(p) and state.neighbours(p).any(func(n: int) -> bool: return plan.has(n) or ground.has(n)))
			if next.is_empty():
				break
			var from: int = ground[0] if plan.is_empty() else plan.back()
			var detour: Callable = func(p: int) -> float: return state.distance_km(from, p) + state.distance_km(p, capital)
			next.sort_custom(func(a: int, b: int) -> bool: return detour.call(a) < detour.call(b))
			plan.append(next[0])
		if not SetPlanCommand.new(country, army, plan).apply(state):
			SetPlanCommand.new(country, army, []).apply(state)  # a target is out of reach: a new plan tomorrow
		RunPlanCommand.new(country, army, true).apply(state)


## For a country without a border with the enemy: the allied provinces next to it that its divisions can reach (ADR-037).
func _allied_ground(state: GameState, country: String, enemy: String) -> Array:
	var mine: Array = _units(state, country)
	if mine.is_empty() or not Fronts.border(state, country, enemy).is_empty():
		return []
	return _provinces.ids().filter(func(p: int) -> bool:
		return Fronts.faces(state, country, enemy, p) and not state.route_for(mine[0], p, GameState.Ground.FRIENDLY).is_empty())


func _centre(province: int) -> Vector2:
	var at: Array = _provinces.get_province(province)["centroid"]
	return Vector2(at[0], at[1])


## The Netherlands declares war on Belgium and then does nothing.
func _idle() -> void:
	var state: GameState = _new_state(1, ME)
	DeclareWarCommand.new(ME, ENEMY).apply(state)
	while state.hour < WORLD_DAYS * 24:
		state.tick()
	var moved: Array = _provinces.ids().filter(func(id: int) -> bool: return state.controller_of(id) != _provinces.get_province(id)["country_1939"])
	var stock: Dictionary = state.stockpile(ME)
	print("Idle Netherlands at war with Belgium: %d provinces changed hands in %d days, %d Belgian divisions" % [moved.size(), WORLD_DAYS, _units(state, ENEMY).size()])
	print("Dutch stock after %d days: %s; income a day: %s" % [WORLD_DAYS, stock, state.daily_income(ME)])


func _strengths(state: GameState, country: String) -> Dictionary:
	var result: Dictionary = {}
	for id: int in _units(state, country):
		result[id] = state.units[id]["strength"]
	return result


## The strength lost since then, in full divisions.
func _lost(state: GameState, before: Dictionary) -> float:
	var result := 0.0
	for id: int in before:
		result += maxf(0.0, before[id] - (state.units[id]["strength"] if state.units.has(id) else 0.0)) / 100.0
	return result


func _units(state: GameState, country: String) -> Array:
	return state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == country)


func _print_row(size: Variant, way: String, results: Array) -> void:
	var row: Array = [size, way, results.filter(func(r: Dictionary) -> bool: return r["won"]).size(), results.size()]
	for key: String in ["days", "lost", "losses"]:
		var values: Array = results.map(func(r: Dictionary) -> float: return r[key])
		row += [values.reduce(func(a: float, b: float) -> float: return a + b) / values.size(), values.min(), values.max()]
	print("| %s | %s | %d/%d | %.1f (%.1f-%.1f) | %.1f (%.0f-%.0f) | %.1f (%.1f-%.1f) |" % row)


func _log(state: GameState, happened: Array, began: int) -> void:
	for event: Dictionary in happened:
		if event["type"] in ["controller_changed", "battle_started", "battle_ended", "unit_destroyed", "unit_built", "plan_halted", "country_defeated"]:
			if event.get("province", 0) != 0 and not _provinces.get_province(event["province"])["country_1939"] in [ME, ENEMY]:
				continue
			var where: String = _provinces.get_province(event["province"])["name"] if event.get("province", 0) != 0 else ""
			print("  day %.1f %s %s %s" % [(state.hour - began) / 24.0, event["type"], where, event.get("reason", event.get("won", event.get("unit", "")))])
