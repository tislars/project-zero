extends SceneTree
## Plays the Netherlands against Belgium without a screen, to see whether planning beats brute force (ADR-025,
## `make balance`). Every way has the same army and gets no new divisions; its days count from the declaration of war.
## - planned: SetFront, SetPlan and RunPlan, as a player would do it.
## - brute, from the front: the same start, spread along the border, then every division at the capital by hand.
## - brute, with a plan: from the front as well, by an army with a plan that is drawn but never started.
## - brute, from home: the same, but straight from the factories, without a front first.
## Options: --seeds=N --first=N (the first seed) --sizes=5,7,9,12 --only=campaign|world --trace (the events of the first seed).

const ME := "NLD"
const ENEMY := "BEL"
const MAX_DAYS := 60
const WORLD_DAYS := 180
## Where the divisions beyond the 1939 ones start: the Dutch factories.
const FACTORIES: Array[String] = ["The Hague", "Amsterdam", "Flevoland"]
const PLANNED := "planned"
const FROM_FRONT := "brute, from the front"
const WITH_PLAN := "brute, with a plan"
const FROM_HOME := "brute, from home"
const PLAN: Array[String] = ["Antwerp", "Brussels", "West Flanders"]
## What a player adds when the plan is carried out and Belgium still stands.
const AFTERWARDS: Array[String] = ["Hainaut", "Liège", "Luxembourg"]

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
			for way: String in [PLANNED, FROM_FRONT, WITH_PLAN, FROM_HOME]:
				var results: Array = []
				for p_seed: int in range(first, first + seeds):
					_trace = args.has("trace") and p_seed == first
					results.append(_campaign(p_seed, int(size), way))
				_print_row(int(size), way, results)
	if args["only"] != "campaign":
		_poland()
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
	if way in [PLANNED, WITH_PLAN]:
		SetPlanCommand.new(ME, army, PLAN.map(func(n: String) -> int: return _names[[ENEMY, n]])).apply(state)
	if way == PLANNED:
		RunPlanCommand.new(ME, army, true).apply(state)
	elif way != WITH_PLAN:
		AssignArmyCommand.new(ME, mine, AssignArmyCommand.NO_ARMY).apply(state)
	var losses := 0.0
	while not state.is_defeated(ENEMY) and state.hour < began + MAX_DAYS * 24 and not _units(state, ME).is_empty():
		if way == PLANNED:
			_steer(state, army)
		else:
			_charge(state)
		var before: Dictionary = {}
		for id: int in _units(state, ME):
			before[id] = state.units[id]["strength"]
		var happened: Array = state.tick()
		for id: int in before:
			losses += maxf(0.0, before[id] - (state.units[id]["strength"] if state.units.has(id) else 0.0)) / 100.0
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
		for place: String in PLAN + AFTERWARDS:
			if SetPlanCommand.new(ME, army, [_names[[ENEMY, place]]]).apply(state):
				break
	elif state.hour % 24 != 0:
		return
	RunPlanCommand.new(ME, army, true).apply(state)


## Every division that stands still goes for the capital, and once that is taken for the nearest province left.
func _charge(state: GameState) -> void:
	var targets: Array = [state.capitals[ENEMY]]
	if state.controller_of(targets[0]) == ME:
		targets = state.provinces_controlled_by(ENEMY)
	_advance(state, ME, targets)


func _advance(state: GameState, country: String, targets: Array) -> void:
	for id: int in _units(state, country):
		if state.is_idle(id) and not targets.is_empty():
			var here: int = state.units[id]["province"]
			targets.sort_custom(func(a: int, b: int) -> bool: return state.distance_km(here, a) < state.distance_km(here, b))
			MoveUnitCommand.new(id, targets[0]).apply(state)


## Germany with a player who builds infantry and sends every division at the nearest Polish province.
func _poland() -> void:
	var state: GameState = _new_state(1, "DEU")
	while not state.is_defeated("POL") and state.hour < WORLD_DAYS * 24:
		if state.hour % 24 == 0:
			BuildUnitCommand.new("DEU", state.capitals["DEU"], "infantry").apply(state)
		_advance(state, "DEU", state.provinces_controlled_by("POL"))
		state.tick()
	print("Germany against Poland: %s on day %d, %d German divisions" % ["won" if state.is_defeated("POL") else "not won", state.hour / 24, _units(state, "DEU").size()])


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


func _units(state: GameState, country: String) -> Array:
	return state.units.keys().filter(func(id: int) -> bool: return state.units[id]["owner"] == country)


func _print_row(size: int, way: String, results: Array) -> void:
	var row: Array = [size, way, results.filter(func(r: Dictionary) -> bool: return r["won"]).size(), results.size()]
	for key: String in ["days", "lost", "losses"]:
		var values: Array = results.map(func(r: Dictionary) -> float: return r[key])
		row += [values.reduce(func(a: float, b: float) -> float: return a + b) / values.size(), values.min(), values.max()]
	print("| %d | %s | %d/%d | %.1f (%.1f-%.1f) | %.1f (%.0f-%.0f) | %.1f (%.1f-%.1f) |" % row)


func _log(state: GameState, happened: Array, began: int) -> void:
	for event: Dictionary in happened:
		if event["type"] in ["controller_changed", "battle_started", "battle_ended", "unit_destroyed", "unit_built", "plan_halted", "country_defeated"]:
			if event.get("province", 0) != 0 and not _provinces.get_province(event["province"])["country_1939"] in [ME, ENEMY]:
				continue
			var where: String = _provinces.get_province(event["province"])["name"] if event.get("province", 0) != 0 else ""
			print("  day %.1f %s %s %s" % [(state.hour - began) / 24.0, event["type"], where, event.get("reason", event.get("won", event.get("unit", "")))])
