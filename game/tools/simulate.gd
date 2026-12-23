extends "res://tools/campaign.gd"
## Plays full games without a screen, checks the rules after every hour (RuleCheck) and prints a table (`make
## simulate`). A script plays the player, who attacks; Poland and France may be attacked as well (ADR-043). The seed also
## picks how it plays: of every
## four seeds, two use plans, one charges at the capital and one gives random orders.
## Afterwards the first month is played again with the same seed, and the second half from a save. Both have to go the
## same way; the days in between are not played twice, to keep the run short.
## Options: --player=NLD,DEU --seed=1,2 --days=N --part=1 to 20 (only one in 20 games, so that
## the Makefile can run two at once).

const SETUPS: Dictionary[String, Array] = {
	"NLD": ["BEL"],
	"DEU": ["POL", "FRA", "GBR"],
	"FRA": ["DEU"],
	"POL": ["DEU"],
	"ITA": ["CHE"],
	"GBR": ["DEU"],
}
const STYLES: Array[String] = ["plan, 1 army", "plan, 2 armies", "charge", "random"]
## The player first brings its divisions to the border.
const WAR_HOUR := 6 * 24
## One division in this many is armour, when there is oil for it.
const ARMOUR_SHARE := 4
## And one in this many is artillery.
const GUNS_SHARE := 6
## More divisions than this are too many to command, and slow the run down.
const MAX_DIVISIONS := 60
## The random player declares war on another country about once in this many orders.
const WAR_ODDS := 1000
## The random player conquers nothing on purpose, so it gives more orders for fewer days.
const RANDOM_DAYS := 120
const RANDOM_ORDERS := 3
const PARTS := 20
const DAYS_AGAIN := 30
## The game is saved this often, as nobody knows yet when it will be halfway.
const SAVE_DAYS := 5

var _part := ""


func _initialize() -> void:
	var args: Dictionary = {"player": ",".join(SETUPS.keys()), "seed": "1,2,3,4", "days": "365", "part": "0"}
	for arg: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		if parts.size() != 2 or not args.has(parts[0]):
			_refuse("unknown option %s" % arg)
			return
		args[parts[0]] = parts[1]
	for tag: String in args["player"].split(","):
		if not SETUPS.has(tag):
			_refuse("--player is one or more of %s" % ",".join(SETUPS.keys()))
			return
	_provinces = ProvinceIndex.load_from("res://data/provinces.json")
	_part = args["part"]
	print("| # | Game | Seed | Player | Result | Days | Built %s | Lost | Enemy built | Enemy lost | Unspent manpower/steel/oil | Longest battle | Plan idle: hours, longest |" % "/".join(JSON.parse_string(FileAccess.get_file_as_string(GameState.UNITS_PATH)).keys()))
	print("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
	var game := 0
	var broken := 0
	for tag: String in args["player"].split(","):
		for p_seed: String in args["seed"].split(","):
			game += 1
			if args["part"] == "0" or game % PARTS == int(args["part"]) % PARTS:
				broken += _game(game, tag, int(p_seed), int(args["days"]))
	quit(0 if broken == 0 else 1)


func _refuse(why: String) -> void:
	printerr(why)
	quit(2)


## Plays one game twice, prints its row and what went wrong, and returns the number of broken rules.
func _game(number: int, me: String, p_seed: int, days: int) -> int:
	var style: String = STYLES[posmod(p_seed - 1, STYLES.size())]
	var state: GameState = _new_state(p_seed, me)
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var rules := RuleCheck.new(_provinces)
	var kinds: Dictionary = {}  # division -> [owner, type], also of those that are gone
	var tally: Dictionary = {}  # [built or lost, country] -> type -> divisions
	var idle := 0
	var idle_run := 0
	var idle_longest := 0
	var daily: Array[Dictionary] = []  # the divisions at every midnight
	var luck: Array[int] = []  # and how far the random player's generator was
	var conquest := 0  # the last hour a province changed hands
	if style == "random":
		days = mini(days, RANDOM_DAYS)
		conquest = days * 24  # it is never stuck
	while state.hour < days * 24 and state.outcome(me) == "playing" and not rules.is_stuck(state.hour, conquest):
		if state.hour % 24 == 0:
			daily.append(state.units.duplicate(true))
			luck.append(rng.state)
		if state.hour % (SAVE_DAYS * 24) == 0:
			SaveFile.path = _save_path(state.hour / 24)
			SaveFile.write(state)
		_order(state, me, style, rng)
		for id: int in state.units:
			if not kinds.has(id):
				kinds[id] = [state.units[id]["owner"], state.units[id]["type"]]
		for event: Dictionary in state.tick():
			if event["type"] == "controller_changed":
				conquest = maxi(conquest, state.hour)
			elif event["type"] == "unit_built":
				var unit: Dictionary = state.units[event["unit"]]
				_count(tally, "built", unit["owner"], unit["type"])
			elif event["type"] == "unit_destroyed" and not state.is_defeated(kinds[event["unit"]][0]):
				_count(tally, "lost", kinds[event["unit"]][0], kinds[event["unit"]][1])
		rules.check(state)
		if state.armies.values().any(func(a: Dictionary) -> bool: return a["owner"] == me and a["attacking"] and not _attacks(state, a)):
			idle += 1
			idle_run += 1
			idle_longest = maxi(idle_longest, idle_run)
		else:
			idle_run = 0
	var problems: Array[String] = rules.broken
	var saved: int = state.hour / 48 / SAVE_DAYS * SAVE_DAYS
	SaveFile.path = _save_path(saved)
	for again: Array in [["played again", _new_state(p_seed, me), 0, mini(DAYS_AGAIN * 24, state.hour)], ["after loading the save of hour %d" % (saved * 24), SaveFile.read(_provinces), saved, state.hour]]:
		rng.state = luck[again[2]]
		var difference: String = _replay(again[1], state, daily, again[3], me, style, rng)
		if not difference.is_empty():
			problems.append("%s, %s" % [again[0], difference])
	var stock: Dictionary = state.stockpile(me)
	var row: Array = ["%02d" % number, "%s–%s" % [me, "/".join(SETUPS[me])], p_seed, style, "stuck" if rules.is_stuck(state.hour, conquest) else {"playing": "not won"}.get(state.outcome(me), state.outcome(me)), "%.1f" % (state.hour / 24.0)]
	for side: Array in [[me], SETUPS[me]]:
		for what: String in ["built", "lost"]:
			row.append("/".join(state.unit_types.keys().map(func(unit_type: String) -> String:
				return str(side.reduce(func(sum: int, tag: String) -> int: return sum + tally.get([what, tag], {}).get(unit_type, 0), 0)))))
	row += ["%d/%d/%d" % [stock["manpower"], stock["steel"], stock["oil"]], "%d h" % rules.longest_battle, "%d, %d" % [idle, idle_longest] if style.begins_with("plan") else "-"]
	print("| %s |" % " | ".join(row.map(str)))
	for problem: String in problems:
		print("BROKEN: %s, seed %d, %s" % [me, p_seed, problem])
	return problems.size()


func _count(tally: Dictionary, what: String, country: String, unit_type: String) -> void:
	var count: Dictionary = tally.get_or_add([what, country], {})
	count[unit_type] = count.get(unit_type, 0) + 1


func _attacks(state: GameState, army: Dictionary) -> bool:
	return army["units"].any(func(id: int) -> bool: return state.units[id]["by_plan"] and not state.units[id]["route"].is_empty())


func _save_path(day: int) -> String:
	return "user://simulate-%s-%d.json" % [_part, day]


## Plays on until an hour and returns the first difference with the divisions of every midnight, or with the whole game
## at its end; empty without any.
func _replay(state: GameState, played: GameState, daily: Array[Dictionary], until: int, me: String, style: String, rng: RandomNumberGenerator) -> String:
	var difference := ""
	while state.hour < until and difference.is_empty():
		_order(state, me, style, rng)
		state.tick()
		if state.hour == played.hour:
			difference = RuleCheck.difference(played.units, state.units)
			if difference.is_empty() and state.to_json() != played.to_json():
				difference = "the divisions are the same, but something else is not"
		elif state.hour % 24 == 0:
			difference = RuleCheck.difference(daily[state.hour / 24], state.units)
	return "" if difference.is_empty() else "hour %d: %s" % [state.hour, difference]


func _order(state: GameState, me: String, style: String, rng: RandomNumberGenerator) -> void:
	var enemies: Array = SETUPS[me].filter(func(tag: String) -> bool: return not state.is_defeated(tag))
	if state.hour == WAR_HOUR:
		for enemy: String in enemies:
			DeclareWarCommand.new(me, enemy).apply(state)
	if style == "random":
		for i: int in RANDOM_ORDERS:
			_random_order(state, me, rng)
		return
	if state.hour % 24 == 0:
		_spend(state, me)
	if enemies.is_empty():
		return
	if state.hour % Ai.EVERY_HOURS == 0:
		Ai._scout(state, me, _units(state, me).filter(state.is_scout))
	if style == "charge":
		if state.hour % Ai.EVERY_HOURS == 0:
			_charge(state, me, enemies[0])
	elif state.hour % 24 == 0:
		for army: int in Offensive.armies_of(state, me):
			if state.armies[army]["front"].is_empty():
				SetFrontCommand.new(me, army, enemies[0], Offensive.allied_ground(state, me, enemies[0])).apply(state)
		_command(state, STYLES.find(style) + 1, me, enemies[0])


## Orders divisions until the stock runs out or the army is big enough, each at the factory with the shortest queue.
func _spend(state: GameState, me: String) -> void:
	var factories: Array = state.provinces_owned_by(me).filter(state.is_factory)
	var types: Array = _units(state, me).map(func(id: int) -> String: return state.units[id]["type"])
	for factory: int in factories:
		types.append_array(state.queue(factory).map(func(order: Dictionary) -> String: return order["type"]))
	while not factories.is_empty() and types.size() < MAX_DIVISIONS:
		factories.sort_custom(func(a: int, b: int) -> bool: return [state.queue(a).size(), a] < [state.queue(b).size(), b])
		var unit_type := "infantry"
		if types.count("armour") * ARMOUR_SHARE < types.size() and state.stockpile(me)["oil"] >= state.unit_types["armour"]["cost"]["oil"]:
			unit_type = "armour"
		elif types.count("armoured_car") == 0 and state.can_build(me, factories[0], "armoured_car"):
			unit_type = "armoured_car"
		elif types.count("artillery") * GUNS_SHARE < types.size():
			unit_type = "artillery"
		if not BuildUnitCommand.new(me, factories[0], unit_type).apply(state):
			return
		types.append(unit_type)


## One order, as a player who taps at random could give it. Most are possible, some are refused.
func _random_order(state: GameState, me: String, rng: RandomNumberGenerator) -> void:
	var pick: Callable = func(from: Array) -> Variant: return from[rng.randi() % from.size()]
	var countries: Array = state.country_tags()
	if rng.randi() % WAR_ODDS == 0 and state.hour > WAR_HOUR:
		DeclareWarCommand.new(me, pick.call(countries)).apply(state)
	var mine: Array = _units(state, me)
	mine.sort()
	var armies: Array = Offensive.armies_of(state, me)
	armies.sort()
	var army: int = pick.call(armies) if not armies.is_empty() else 0
	var chance: int = rng.randi_range(1, 100)
	if chance <= 10 or mine.is_empty():
		BuildUnitCommand.new(me, pick.call(state.provinces_owned_by(me)), pick.call(state.unit_types.keys())).apply(state)
	elif chance <= 45:
		var unit: int = pick.call(mine)
		var near: Array = state.neighbours(state.units[unit]["province"])
		MoveUnitCommand.new(unit, pick.call(near if chance <= 35 and not near.is_empty() else _provinces.ids())).apply(state)
	elif chance <= 60:
		var battles: Array = state.battle_provinces().filter(func(p: int) -> bool: return state.battle(p)["losses"].has(me))
		if not battles.is_empty():
			(RetreatCommand if chance <= 50 else ReinforceCommand).new(me, pick.call(battles)).apply(state)
	elif chance <= 70:
		var some: Array = range(rng.randi_range(1, 5)).map(func(_i: int) -> int: return pick.call(mine))
		AssignArmyCommand.new(me, some, pick.call([AssignArmyCommand.NEW_ARMY, AssignArmyCommand.NO_ARMY] + armies)).apply(state)
	elif army == 0:
		return
	elif chance <= 80:
		var near: Array = state.neighbours(state.units[pick.call(mine)]["province"])
		var enemy: String = state.controller_of(pick.call(near)) if not near.is_empty() else me
		if enemy != me:
			SetFrontCommand.new(me, army, enemy, Fronts.border(state, me, enemy).filter(func(_p: int) -> bool: return chance <= 75 and rng.randi() % 2 == 0)).apply(state)
	elif chance <= 90:
		var plan: Array = []
		for i: int in rng.randi_range(0, Offensive.PLAN_SIZE):
			var next: Array = state.provinces_controlled_by(state.armies[army]["front"]).filter(func(p: int) -> bool:
				return not plan.has(p) and state.neighbours(p).any(func(n: int) -> bool: return plan.has(n) or state.controller_of(n) == me))
			if not next.is_empty():
				next.sort()
				plan.append(pick.call(next))
		SetPlanCommand.new(me, army, plan).apply(state)
	else:
		RunPlanCommand.new(me, army, chance <= 98).apply(state)
