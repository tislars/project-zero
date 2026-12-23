class_name MapView
extends Node2D
## Shows provinces.png through the ID shader, coloured by owner and striped where another country is in
## control, with a camera to pan and zoom it. A tap selects a province; tapping it again or the sea
## deselects it. Debug builds get buttons that hand control of the selected province to a country, spawn a division there or declare war on its owner.

## Under artillery that shells a province nobody has scouted (ADR-041).
const NO_SCOUTS := "Half damage: no scouts there"
const FRONT_WIDTH := 5.0
const PROVINCES_PATH := "res://data/provinces.json"
const COUNTRIES_PATH := "res://data/countries.json"

const OWNER_ROW := 0
const CONTROLLER_ROW := 1
const FRONT_ROW := 2
const VEIL_ROW := 3
## The division list scrolls past this many rows.
const STACK_ROWS := 5
## …or this many with an army selected, whose buttons need the room on an 800-pixel-high screen.
const ARMY_STACK_ROWS := 3
const STACK_ROW_HEIGHT := 64.0
const PANEL_GAP := 8.0
## So many fit on a line.
const MOST_ENEMIES := 5

## The starting position for a new game; empty for a blank map (tests).
@export var scenario: String = Scenario.PATH_1939
## Set by Continue before the scene reloads: start from the autosave instead of the scenario.
static var resume := false
## Reloads the scene; tests replace it.
var restart: Callable = func() -> void: get_tree().reload_current_scene()
var quit: Callable = func() -> void: get_tree().quit()
var state: GameState
## One column per province ID, a row each for the owner, the controller and the front: the country's colour,
## and in alpha its number (0 for none), so the shader can tell countries apart for borders and stripes. In the last
## row alpha is 1 where the player sees nothing.
## A change rewrites one texel; provinces.png never changes.
var province_lut: Image
var _lut_texture: ImageTexture
## What the veil on the map shows.
var _sight: Sight
var _country_texels: Dictionary[String, Color] = {}
var _tags: Array[String] = []
var _ids: Image
var _provinces: ProvinceIndex
var _selected: int = 0
## A unit of another country, shown in the panel but not under the player's orders.
var _inspected: int = 0
## The divisions of the tapped counter, listed in the panel to pick from.
var _stack: Array[int] = []
## Taps on the map choose the country the selected army faces, or its own provinces along that border.
var _choosing_front := false
## Taps on the map add targets to the selected army's attack plan, or remove the last one.
var _planning := false
var _stack_buttons: Dictionary[int, Button] = {}
var _capitals: Dictionary[String, int] = {}
var _countries: Array = []
## The clock's speed when the diary or a front page came up; it stands still while you read.
var _speed_before: int = 0
## Notes from the news that wait for a front page.
var _headlines: Array[Dictionary] = []
var _press: Press
var _goals: Goals

@onready var _map: Sprite2D = $Map
@onready var _borders: MapBorders = $Borders
@onready var _camera: MapCamera = $Camera
@onready var _panel: Control = $Ui/ProvincePanel
@onready var _name: Label = $Ui/ProvincePanel/Box/ProvinceName
@onready var _terrain: Label = $Ui/ProvincePanel/Box/Terrain
@onready var _stack_box: Control = $Ui/ProvincePanel/Box/Stack
@onready var _stack_all: Button = $Ui/ProvincePanel/Box/Stack/All
@onready var _stack_scroll: ScrollContainer = $Ui/ProvincePanel/Box/Stack/Scroll
@onready var _stack_list: Control = $Ui/ProvincePanel/Box/Stack/Scroll/List
@onready var _army_menu: MenuButton = $Ui/ProvincePanel/Box/Army
@onready var _front_row: Control = $Ui/ProvincePanel/Box/FrontRow
@onready var _front: Button = $Ui/ProvincePanel/Box/FrontRow/Front
@onready var _end_front: Button = $Ui/ProvincePanel/Box/FrontRow/End
@onready var _front_hint: Label = $Ui/ProvincePanel/Box/FrontHint
@onready var _plan_box: Control = $Ui/ProvincePanel/Box/Plan
@onready var _plan: Button = $Ui/ProvincePanel/Box/Plan/Targets
@onready var _attack: Button = $Ui/ProvincePanel/Box/Plan/Attack
@onready var _army_bar: ArmyBar = $Ui/ArmyBar
@onready var _labels: MapLabels = $Labels
@onready var _units: MapUnits = $Ui/Units
@onready var _odds: MapOdds = $Ui/Odds
@onready var _battle: BattlePanel = $Ui/BattlePanel
@onready var _toast: Label = $Ui/Toast
@onready var _toast_timer: Timer = $Ui/Toast/Timer
@onready var _clock: GameClock = $Clock
@onready var _hud: Hud = $Ui/Hud
@onready var _resources: ResourceBar = $Ui/ResourceBar
@onready var _debug: Control = $Ui/DebugPanel
@onready var _declare_war: Button = $Ui/ProvincePanel/Box/DeclareWar
@onready var _build: Control = $Ui/BuildPanel
@onready var _build_list: Control = $Ui/BuildPanel/Box/List
@onready var _queue: Label = $Ui/BuildPanel/Box/Queue
@onready var _keeps: Label = $Ui/BuildPanel/Box/Keeps
## Unit type -> its build button in the panel.
var _build_buttons: Dictionary[String, Button] = {}
@onready var _start_screen: StartScreen = $Ui/StartScreen
@onready var _news_log: NewsLog = $Ui/NewsLog
@onready var _front_page: FrontPage = $Ui/FrontPage
@onready var _end_screen: EndScreen = $Ui/EndScreen
@onready var _confirm: ConfirmScreen = $Ui/ConfirmScreen
@onready var _debug_country: OptionButton = $Ui/DebugPanel/Country


func _ready() -> void:
	_ids = _map.texture.get_image()
	_provinces = ProvinceIndex.load_from(PROVINCES_PATH)
	_load_countries()
	if resume:
		resume = false
		state = SaveFile.read(_provinces)
	if state == null:
		state = GameState.create(_provinces, _tags)
		if not scenario.is_empty():
			Scenario.apply(Scenario.load_from(scenario), state)
	_build_province_lut()
	state.events.connect(_on_events)
	_clock.state = state
	_hud.clock = _clock
	_resources.state = state
	_toast_timer.timeout.connect(_toast.hide)
	_army_bar.state = state
	_army_bar.tapped.connect(_on_army_tapped)
	_front.toggled.connect(_on_front_toggled)
	_light_up_when_pressed(_front)
	_end_front.pressed.connect(_on_end_front_pressed)
	_plan.toggled.connect(_on_plan_toggled)
	_light_up_when_pressed(_plan)
	_attack.pressed.connect(_on_attack_pressed)
	_army_menu.about_to_popup.connect(_fill_army_menu)
	_army_menu.get_popup().index_pressed.connect(_on_army_menu_pressed)
	_army_menu.get_popup().add_theme_font_size_override("font_size", 28)
	_army_menu.get_popup().add_theme_constant_override("v_separation", 28)
	for tag: String in _tags:
		_debug_country.add_item(tag)
	$Ui/DebugPanel/Give.pressed.connect(_on_give_pressed)
	$Ui/DebugPanel/Spawn.pressed.connect(_on_spawn_pressed)
	$Ui/DebugPanel/War.pressed.connect(_on_war_pressed)
	$Ui/DebugPanel/Season.pressed.connect(_on_season_pressed)
	_show_snow()
	(_map.material as ShaderMaterial).set_shader_parameter("selected_id", 0)
	_camera.map_size = _map.texture.get_size()
	_camera.reset_view()
	_labels.setup(_provinces, _countries)
	_units.state = state
	_units.clock = _clock
	_units.camera = _camera
	var colours: Dictionary[String, Color] = {}
	for tag: String in _tags:
		colours[tag] = Color(_country_texels[tag], 1.0)
	_units.setup(_provinces, colours)
	_odds.state = state
	_odds.camera = _camera
	_odds.setup(_provinces)
	_hud.date_pressed.connect(_on_date_pressed)
	_news_log.picked.connect(_go_to)
	_news_log.closed.connect(func() -> void: _clock.speed = _speed_before)
	_front_page.closed.connect(func() -> void: _clock.speed = _speed_before)
	_press = Press.new(state, _provinces, _countries)
	_goals = Goals.new(state, _provinces, _country_name)
	_battle.state = state
	_battle.place = func(id: int) -> String: return _provinces.get_province(id)["name"]
	_battle.country_name = _country_name
	_battle.duration = _duration
	_battle.resized.connect(_fit_army_bar)
	_battle.retreat.connect(_on_retreat_pressed)
	_battle.reinforce.connect(_on_reinforce_pressed)
	_camera.tapped.connect(_on_tapped)
	_panel.resized.connect(_on_panel_resized, CONNECT_DEFERRED)
	_declare_war.pressed.connect(_on_declare_war_pressed)
	_stack_all.toggled.connect(_on_all_toggled)
	_light_up_when_pressed(_stack_all)
	for unit_type: String in state.unit_types:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 104)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 22)
		button.text = _build_text(unit_type)
		button.pressed.connect(_on_build_pressed.bind(unit_type))
		_build_list.add_child(button)
		_build_buttons[unit_type] = button
	_start_screen.setup(_countries, _saved_text())
	_start_screen.picked.connect(func(tag: String) -> void:
		_on_country_picked(tag)
		if state.objectives.has(tag):
			_on_date_pressed())
	_start_screen.continued.connect(_on_continue_pressed)
	_end_screen.new_game.connect(_on_new_game_pressed)
	_start_screen.visible = not scenario.is_empty() and state.player.is_empty()
	if not state.player.is_empty():
		_camera.focus(MapUnits.map_point(_provinces.get_province(_capitals[state.player])), 1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_go_back()
	elif what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		_save()


func _save() -> void:
	# Not while the end screen is up: the game is over and its save already removed.
	if state != null and not state.player.is_empty() and not _end_screen.visible:
		SaveFile.write(state)


## Android's back button: closes what is on top, one thing at a time, and the game when nothing is open.
func _go_back() -> void:
	if _front_page.visible:
		_front_page.close()
	elif _start_screen.visible or _end_screen.visible:
		quit.call()
	elif _confirm.visible:
		_confirm.visible = false
	elif _news_log.visible:
		_news_log.close()
	elif _army_menu.get_popup().visible:
		_army_menu.get_popup().hide()
	elif _choosing_front or _planning:
		_choosing_front = false
		_planning = false
		_show_selected()
	elif _panel.visible:
		_pick([])
		_selected = 0
		_inspected = 0
		(_map.material as ShaderMaterial).set_shader_parameter("selected_id", 0)
		_show_selected()
	else:
		_save()
		quit.call()


## "Germany, 3 Sep 1939" for the saved game, or empty when there is none.
func _saved_text() -> String:
	var saved: Dictionary = SaveFile.peek()
	if saved.is_empty() or saved["player"] == "":
		return ""
	var date: String = Hud.format_date(int(saved["hour"]))
	return "%s, %s" % [_country_name(saved["player"]), date.substr(0, date.find(","))]


## The game is decided: pause, drop the autosave so Continue can't bring it back, and say how it ended.
func _on_game_over(outcome: String, by_objectives: bool = false) -> void:
	_clock.speed = 0
	SaveFile.remove()
	var date: String = Hud.format_date(state.hour)
	date = date.substr(0, date.find(","))
	if outcome == "lost":
		_end_screen.open("Defeat", "%s capitulated on %s." % [_country_name(state.player), date], false)
		return
	if by_objectives:
		var done: Array = _goals.lines().filter(func(goal: Dictionary) -> bool: return goal["state"] == "done")
		_end_screen.open("Victory", "%s reached its objectives on %s.\n%s" % [_country_name(state.player), date, "\n".join(done.map(func(goal: Dictionary) -> String: return goal["text"]))], true)
		return
	var beaten: Array[String] = []
	for tag: String in _tags:
		if tag != state.player and state.is_defeated(tag) and state.owner_of(state.capitals[tag]) == state.player:
			beaten.append(_country_name(tag))
	var names: String = beaten[0] if beaten.size() == 1 else ", ".join(beaten.slice(0, -1)) + " and " + beaten[-1]
	_end_screen.open("Victory", "%s defeated %s by %s." % [_country_name(state.player), names, date], true)


func _on_new_game_pressed() -> void:
	SaveFile.remove()
	resume = false
	restart.call()


func _on_continue_pressed() -> void:
	resume = true
	restart.call()


func _load_countries() -> void:
	var countries: Array = JSON.parse_string(FileAccess.get_file_as_string(COUNTRIES_PATH))
	_countries = countries
	assert(countries.size() < 255, "country numbers live in one 8-bit channel")
	for i: int in countries.size():
		_tags.append(countries[i]["tag"])
		_capitals[countries[i]["tag"]] = int(countries[i]["capital"])
		_country_texels[countries[i]["tag"]] = Color(Color.html(countries[i]["colour"]), (i + 1) / 255.0)


func _build_province_lut() -> void:
	# shortcut: one column per ID caps IDs at the GPU's max texture width (4096 or more); wrap into more rows past that.
	province_lut = Image.create(_provinces.ids().max() + 1, 4, false, Image.FORMAT_RGBA8)
	for id: int in _provinces.ids():
		province_lut.set_pixel(id, OWNER_ROW, _texel(state.owner_of(id)))
		province_lut.set_pixel(id, CONTROLLER_ROW, _texel(state.controller_of(id)))
	_draw_fronts()
	_lut_texture = ImageTexture.create_from_image(province_lut)
	_borders.setup(_map.texture, _lut_texture)
	(_map.material as ShaderMaterial).set_shader_parameter("province_lut", _lut_texture)
	(_map.material as ShaderMaterial).set_shader_parameter("border_distance", _borders.texture)
	(_map.material as ShaderMaterial).set_shader_parameter("front_width", FRONT_WIDTH * _units.ui_scale)


## Marks the player's provinces along each front: the army's colour, and the number of the country it faces.
## shortcut: a province shows one front, a stretch before a whole border, then the selected army's, then the newest;
## split the row when two armies often share one.
## Where the enemy is across the sea no border shows, so the counters' layer draws a line over the crossing.
func _draw_fronts() -> void:
	for id: int in _provinces.ids():
		province_lut.set_pixel(id, FRONT_ROW, Color.TRANSPARENT)
	var armies: Array = state.armies.keys()
	armies.sort_custom(func(a: int, b: int) -> bool:
		return [int(not state.armies[a]["stretch"].is_empty()), int(a == _units.selected_army), a] < [int(not state.armies[b]["stretch"].is_empty()), int(b == _units.selected_army), b])
	for army: int in armies:
		var data: Dictionary = state.armies[army]
		if not data["front"].is_empty() and data["owner"] == state.player:
			for id: int in Fronts.covered(state, data):
				province_lut.set_pixel(id, FRONT_ROW, Color(ArmyBar.colour(army), _texel(data["front"]).a))
	var sea_fronts: Array[Dictionary] = []
	for id: int in _provinces.ids():
		var front: Color = province_lut.get_pixel(id, FRONT_ROW)
		for crossing: Dictionary in _provinces.get_province(id)["crossings"]:
			if front.a > 0.0 and province_lut.get_pixel(int(crossing["to"]), CONTROLLER_ROW).a == front.a:
				var at := Vector2(crossing["at"][0], crossing["at"][1]) + Vector2(0.5, 0.5)
				sea_fronts.append({"from": id, "to": int(crossing["to"]), "at": at, "colour": Color(front, 1.0)})
	_units.sea_fronts = sea_fronts


## Veils the ground the player doesn't see (#215). GameState makes a new Sight only when something moved.
func _process(_delta: float) -> void:
	_print_front_page()
	_toast_timer.paused = _front_page.visible or _news_log.visible
	var now: Sight = state.sight(state.player)
	if now == _sight:
		return
	_sight = now
	var changed := false
	for id: int in _provinces.ids():
		var veil := Color(0.0, 0.0, 0.0, float(now.level(id) == Sight.NONE))
		if province_lut.get_pixel(id, VEIL_ROW) != veil:
			province_lut.set_pixel(id, VEIL_ROW, veil)
			changed = true
	if changed:
		_lut_texture.update(province_lut)


func _texel(tag: String) -> Color:
	return _country_texels.get(tag, Color.TRANSPARENT)


func _on_events(list: Array[Dictionary]) -> void:
	var lut_changed := false
	var fronts_changed := false
	var messages: Array[String] = []
	var attacked: Array[String] = []
	var lost: Array[String] = []
	for event: Dictionary in list:
		match event["type"]:
			"owner_changed":
				province_lut.set_pixel(event["province"], OWNER_ROW, _texel(state.owner_of(event["province"])))
				_borders.refresh()
				lut_changed = true
			"controller_changed":
				province_lut.set_pixel(event["province"], CONTROLLER_ROW, _texel(state.controller_of(event["province"])))
				lut_changed = true
				fronts_changed = true
			"armies_changed":
				fronts_changed = true
			"front_ended":
				if state.armies.has(event["army"]) and state.armies[event["army"]]["owner"] == state.player:
					messages.append("%s: no border with %s, front ended" % [state.armies[event["army"]]["name"], _country_name(event["enemy"])])
			"stretch_ended":
				if state.armies.has(event["army"]) and state.armies[event["army"]]["owner"] == state.player:
					messages.append("%s: its part of the border is gone, it now holds the whole border" % state.armies[event["army"]]["name"])
			"plan_halted":
				if state.armies.has(event["army"]) and state.armies[event["army"]]["owner"] == state.player:
					messages.append(_halted_text(event))
			"attack_broken_off":
				if state.armies.has(event["army"]) and state.armies[event["army"]]["owner"] == state.player:
					messages.append("%s breaks off at %s, too weak %s" % [state.armies[event["army"]]["name"], _provinces.get_province(event["province"])["name"], "without its guns" if event["without_guns"] else "to go on"])
			"scouts_caught":
				if event["country"] == state.player:
					messages.append(_caught_text(event))
			"cut_off":
				messages.append(_cut_off_text(event))
			"manpower_low", "manpower_out":
				messages.append(_news_text(event))
			"battle_started":
				if state.controller_of(event["province"]) == state.player:
					attacked.append(_provinces.get_province(event["province"])["name"])
			"battle_ended":
				if event["losses"].has(state.player):
					messages.append(_battle_text(event))
			"time_changed":
				if event["hour"] % 24 == 0 and not state.player.is_empty():
					SaveFile.write(state)
				if event["hour"] == state.season_ends - Hud.SEASON_AHEAD_DAYS * 24:
					messages.append("%s in a week\n%s" % [Seasons.at(state.season_ends).capitalize(), _season_text(Seasons.at(state.season_ends))])
				elif event["hour"] == state.season_began:
					_show_snow()
					messages.append("%s\n%s" % [state.season.capitalize(), _season_text(state.season)])
			"game_over":
				_on_game_over(event["outcome"], event.get("by_objectives", false))
			"objective":
				messages.append(_objective_text(event))
			"headline":
				if FrontPage.wanted():
					_headlines.append(event["note"].merged({"story": _press.story(event["note"])}))
				elif event["note"]["type"] == "capital" and event["note"]["country"] == state.player:
					lost.append(_provinces.get_province(event["note"]["province"])["name"])
				elif event["note"]["type"] == "war" and event["note"]["attacker"] != state.player:
					messages.append(_news_text(event["note"]))
			"ground_lost":
				lost.append(_provinces.get_province(event["province"])["name"])
			"country_defeated":
				messages.append("%s capitulates" % _country_name(event["country"]))
	if not lost.is_empty():
		messages.push_front("Lost to the enemy: %s" % ", ".join(lost))
	if not attacked.is_empty():
		messages.push_front("Under attack: %s" % ", ".join(attacked))
	if not messages.is_empty():
		_show_toast("\n".join(messages), 5.0)
	if fronts_changed:
		_draw_fronts()
		lut_changed = true
	if lut_changed or not _stack.is_empty() or not _units.selected_units.is_empty() or _inspected != 0 or _selected != 0:
		if lut_changed:
			_lut_texture.update(province_lut)
		_show_selected()


func _show_snow() -> void:
	(_map.material as ShaderMaterial).set_shader_parameter("snow", float(state.season == Seasons.WINTER))


func _season_text(season: String) -> String:
	if season == Seasons.DRY:
		return "Divisions march at full speed again"
	var slower: Callable = func(unit_type: String) -> int: return roundi((1.0 - Seasons.speed(season, unit_type)) * 100)
	if season == Seasons.MUD:
		return "Tanks and trucks %d%% slower, the rest %d%%" % [slower.call("armour"), slower.call("infantry")]
	return "Everyone %d%% slower, recovery at %d%%, in mountains at %d%%" % [slower.call("infantry"), roundi(Seasons.WINTER_RECOVERY * 100), roundi(Seasons.MOUNTAIN_RECOVERY * 100)]


func _on_season_pressed() -> void:
	SkipSeasonCommand.new().apply(state)


func _on_give_pressed() -> void:
	if _selected != 0 and _debug_country.selected >= 0:
		SetControllerCommand.new(_selected, _tags[_debug_country.selected]).apply(state)


func _on_spawn_pressed() -> void:
	if _selected != 0 and _debug_country.selected >= 0:
		SpawnUnitCommand.new(_tags[_debug_country.selected], _selected).apply(state)


func _on_war_pressed() -> void:
	if _selected != 0 and _debug_country.selected >= 0:
		DeclareWarCommand.new(_tags[_debug_country.selected], state.owner_of(_selected)).apply(state)
		_show_selected()


## The province ID under a screen point; 0 for sea and outside the map.
func province_at(screen_point: Vector2) -> int:
	var world: Vector2 = MapCamera.screen_to_world(screen_point, _camera.position, _camera.zoom.x, get_viewport_rect().size)
	var pixel := Vector2i(world.floor())
	if not Rect2i(Vector2i.ZERO, _ids.get_size()).has_point(pixel):
		return 0
	return ProvinceIndex.decode_id(_ids.get_pixelv(pixel))


## With nothing selected, a tap on your counter selects all its divisions and lists them, and any other tap
## selects the province (or inspects a foreign unit). With divisions selected, a tap sends them to that
## province, whoever stands there; a tap on their own counter or the sea clears the selection. A tap on crossed
## swords or on odds counts as one on their province.
func _on_tapped(screen_point: Vector2) -> void:
	var counter: Dictionary = _units.counter_at(screen_point)
	var id: int = province_at(screen_point)
	if counter.has("size"):  # divisions the player can't make out: a tap on their province
		id = counter["province"]
		counter = {}
	var unit: int = 0 if counter.is_empty() else counter["units"][0]
	if _odds.mark_under(screen_point) != 0:
		counter = {}
		unit = 0
		id = _odds.mark_under(screen_point)
	elif unit == 0 and _odds.battle_under(screen_point) != 0:
		id = _odds.battle_under(screen_point)
	var inspected: int = 0
	if _choosing_front or _planning:
		if unit != 0 and not counter["marching"]:
			id = state.units[unit]["province"]
		if _choosing_front:
			_choose_front(id)
		else:
			_plan_target(id)
		return
	if not _units.selected_units.is_empty():
		if unit != 0 and not (_commands(unit) and counter["marching"]):
			id = state.units[unit]["province"]
		if id == 0 or (unit != 0 and counter["units"].any(_units.selected_units.has)):
			_pick([])
		else:
			_order_selected(id)
		id = 0
	elif unit != 0 and _commands(unit):
		_pick(counter["units"])
		id = 0
	else:
		_pick([])
		if unit != 0:
			inspected = 0 if unit == _inspected else unit
			id = 0
		elif id == _selected:
			id = 0
	_selected = id
	_inspected = inspected
	(_map.material as ShaderMaterial).set_shader_parameter("selected_id", _selected)
	_show_selected()


## Marks the odds on the map for the selected divisions and the selected army's plan, and opens the battle panel for
## the battle they are in or marching to, else the plan's next target, else the battle of the inspected unit or in
## the selected province.
func _show_battle() -> void:
	var picked: Array[int] = _units.selected_units
	var country: String = state.player if state.player != "" or picked.is_empty() else state.units[picked[0]]["owner"]
	var marks: Dictionary = Odds.choices(state, picked)
	var plan: Dictionary = {} if _selected_army() == 0 else Odds.of_plan(state, _selected_army())
	marks.merge(plan, true)
	var province := 0
	for id: int in picked:
		province = state.battle_of(id) if province == 0 else province
	for id: int in picked:
		province = Odds.battle_ahead(state, id) if province == 0 else province
	for id: int in picked:
		province = state.units[id]["shelling"] if province == 0 else province
	if province == 0 and picked.is_empty():
		province = state.battle_of(_inspected) if _inspected != 0 else _selected if state.battle_at(_selected) else 0
	var forecast: Dictionary = {}
	if province != 0:
		forecast = Odds.at(state, province, country)
		if not forecast.is_empty() and not state.battle_at(province):
			marks[province] = forecast
	elif not plan.is_empty():
		province = plan.keys()[0]
		forecast = plan[province]
	_odds.marks = marks
	_battle.visible = not forecast.is_empty() and not forecast["odds"] in ["open", "unknown"]
	if _battle.visible:
		_battle.open(province, forecast, country)
	_fit_army_bar()


func _fit_army_bar() -> void:
	_army_bar.bottom_margin = ArmyBar.BOTTOM_MARGIN if not _battle.visible else _battle.size.y - _battle.offset_bottom + 8.0


func _on_retreat_pressed() -> void:
	RetreatCommand.new(state.player, _battle.province).apply(state)
	_show_selected()


func _on_reinforce_pressed() -> void:
	var sent: Dictionary = ReinforceCommand.choose(state, state.player, _battle.province)
	if ReinforceCommand.new(state.player, _battle.province).apply(state):
		_show_toast("%s on the way to %s" % [BattlePanel.count(sent.size()), _provinces.get_province(_battle.province)["name"]], 3.0)
	_show_selected()


## "Battle of Antwerp won. Lost 0.8 divisions, the enemy 2.0, France 0.3", in whole divisions' worth of strength.
## event: a battle_ended, or a battle in the news, which also says who the enemies were.
func _battle_text(event: Dictionary) -> String:
	var enemies: Array = event.get("enemies", state.enemies_among(event["losses"].keys()))
	var hostile: Callable = func(tag: String) -> bool: return enemies.has(tag)
	var enemy := 0.0
	for tag: String in event["losses"]:
		if hostile.call(tag):
			enemy += event["losses"][tag]
	var attacked: bool = event["attackers"].has(state.player) or not event["attackers"].any(hostile)
	var text: String = "Battle of %s %s. Lost %.1f divisions, the enemy %.1f" % [_provinces.get_province(event["province"])["name"], "won" if event["won"] == attacked else "lost", event["losses"][state.player] / 100.0, enemy / 100.0]
	for tag: String in event["losses"]:
		if tag != state.player and not hostile.call(tag):
			text += ", %s %.1f" % [_country_name(tag), event["losses"][tag] / 100.0]
	return text


func _on_date_pressed() -> void:
	_speed_before = _clock.speed
	_clock.speed = 0
	var lines: Array[Dictionary] = []
	for note: Dictionary in state.news:
		lines.append({"date": Hud.format_day(note["hour"]), "text": _news_text(note), "province": _news_place(note)})
	_news_log.open(lines, _goals.lines())


## Puts the oldest hour with headlines on a front page, once no finger, menu or other sheet is in the way. What the
## player was doing on the map stays as it is under the page.
func _print_front_page() -> void:
	if not _headlines.is_empty() and not FrontPage.wanted():
		_headlines.clear()
	if _headlines.is_empty() or _front_page.visible or _news_log.visible or _confirm.visible or _start_screen.visible \
			or _army_menu.get_popup().visible or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	var hour: int = _headlines[0]["hour"]
	var same_hour: Callable = func(note: Dictionary) -> bool: return note["hour"] == hour
	_speed_before = _clock.speed
	_clock.speed = 0
	_front_page.open("%s, %s" % [_provinces.get_province(_capitals[state.player])["name"], Hud.format_day(hour)], _press.stories(_headlines.filter(same_hour)))
	_headlines = _headlines.filter(func(note: Dictionary) -> bool: return note["hour"] != hour)


func _news_text(note: Dictionary) -> String:
	match note["type"]:
		"battle":
			return _battle_text(note)
		"taken":
			return "%s taken from %s" % [_provinces.get_province(note["province"])["name"], _country_name(note["country"])]
		"lost":
			return "%s lost to %s" % [_provinces.get_province(note["province"])["name"], _country_name(note["country"])]
		"capital":
			return "%s, the capital of %s, falls to %s" % [_provinces.get_province(note["province"])["name"], _country_name(note["country"]), _country_name(note["by"])]
		"cut_off":
			return _cut_off_text(note)
		"objective":
			return _objective_text(note)
		"manpower_low":
			return "Manpower runs out in %d days: you have %d divisions and can keep %d" % [note["days"], note["divisions"], note["keeps"]]
		"manpower_out":
			return "No manpower left, so your army weakens: %d divisions, and you can keep %d" % [note["divisions"], note["keeps"]]
		"scouts_lost":
			return _caught_text({"province": note["province"], "lost": true})
		"war":
			return "%s declares war on %s" % [_country_name(note["attacker"]), _country_name(note["target"])]
		_:
			return "%s capitulates" % _country_name(note["country"])


func _objective_text(event: Dictionary) -> String:
	return "Objective %s: %s" % [event["state"], _goals.text(state.objectives[state.player][event["objective"]])]


## Where the news happened; for a war or a capitulation the capital of the country it befell, for an objective the player's.
func _news_place(note: Dictionary) -> int:
	return note["province"] if note.has("province") else _capitals[note.get("target", note.get("country", state.player))]


func _go_to(province: int) -> void:
	_camera.focus(MapUnits.map_point(_provinces.get_province(province)), maxf(_camera.zoom.x, 1.0))


## The army whose divisions are exactly the selected ones; 0 if there is none.
func _selected_army() -> int:
	var picked: Array[int] = _units.selected_units
	var army: int = 0 if picked.is_empty() else state.army_of(picked[0])
	return army if army != 0 and state.armies[army]["units"] == Array(picked) else 0


## A tap in the army bar selects that army, or clears the selection when it is selected already.
func _on_army_tapped(army: int) -> void:
	_planning = false
	_choosing_front = false
	_pick([] if army == _selected_army() else state.armies[army]["units"])
	_selected = 0
	_inspected = 0
	(_map.material as ShaderMaterial).set_shader_parameter("selected_id", 0)
	_show_selected()


func _on_front_toggled(on: bool) -> void:
	_choosing_front = on
	_planning = false
	_show_selected()


func _on_end_front_pressed() -> void:
	_choosing_front = false
	SetFrontCommand.new(state.armies[_selected_army()]["owner"], _selected_army(), "").apply(state)
	_show_selected()


## Gives the selected army the whole border with the country of the tapped province as its front. One of its own
## provinces, or an ally's next to the enemy, goes into its stretch of that border, or out of it again.
func _choose_front(province: int) -> void:
	var army: int = _selected_army()
	if province == 0 or army == 0:
		return
	var data: Dictionary = state.armies[army]
	var place: String = _provinces.get_province(province)["name"]
	var enemy: String = state.controller_of(province)
	var facing: Callable = func(p: int) -> bool:
		var tag: String = state.controller_of(p)
		return tag == data["front"] if not data["front"].is_empty() else state.at_war(data["owner"], tag)
	var for_an_ally: bool = state.allied(data["owner"], enemy) and state.neighbours(province).any(facing)
	if enemy != data["owner"] and not for_an_ally:
		if enemy != data["front"] and not data["plan"].is_empty():
			_show_toast("End this front first, its attack plan goes with it", 3.0)
		elif not SetFrontCommand.new(data["owner"], army, enemy).apply(state):
			var ally: bool = _provinces.ids().any(func(p: int) -> bool: return Fronts.faces(state, data["owner"], enemy, p))
			_show_toast("No border with %s%s" % [_country_name(enemy), ", tap an ally's province next to it" if ally else ""], 3.0)
		return
	enemy = data["front"]
	if enemy.is_empty():
		var beside: Dictionary = {}
		for other: int in state.neighbours(province):
			if not for_an_ally or facing.call(other):
				beside[state.controller_of(other)] = true
		beside.erase(data["owner"])
		if beside.size() != 1:
			_show_toast("%s isn't on a border" % place if beside.is_empty() else "%s borders several countries, tap one of those first" % place, 3.0)
			return
		enemy = beside.keys()[0]
	var stretch: Array = [] if data["stretch"].is_empty() else Fronts.covered(state, data)
	if stretch.has(province):
		stretch.erase(province)
	elif Fronts.faces(state, data["owner"], enemy, province) and Fronts.reachable(state, data["units"], [province]).is_empty():
		_show_toast("No division of %s can get to %s" % [data["name"], place], 3.0)
		return
	else:
		stretch.append(province)
	if stretch.is_empty():  # before the command, whose own messages matter more
		_show_toast("%s now holds the whole border" % data["name"], 3.0)
	if not SetFrontCommand.new(data["owner"], army, enemy, stretch).apply(state):
		_show_toast("%s isn't on the border with %s" % [place, _country_name(enemy)], 3.0)


## What the selected army's front does, or while choosing one, what to tap.
func _front_text(army: int) -> String:
	if _choosing_front:
		return "Tap a country for the whole border,\nor your own%s provinces for a part" % (" or allied" if state.has_allies(state.armies[army]["owner"]) else "")
	var data: Dictionary = state.armies[army]
	var holds := "A front line holds a border"
	if not data["front"].is_empty():
		var count: int = Fronts.covered(state, data).size()
		holds = "Holds the whole border" if data["stretch"].is_empty() else "Holds %d %s of the border" % [count, "province" if count == 1 else "provinces"]
	return "%s\n%s" % [holds, _waits_text(data)]


## What a running plan waits for.
func _waits_text(army: Dictionary) -> String:
	var waits: Array = army["waits"].filter(func(id: int) -> bool: return state.units.has(id)) if army["attacking"] else []
	var hours: Array = waits.map(state.eta_hours).filter(func(eta: int) -> bool: return eta > 0)
	if not hours.is_empty():
		return "Waits for %d %s, %s" % [hours.size(), "division" if hours.size() == 1 else "divisions", _duration(hours.max())]
	if waits.any(func(id: int) -> bool: return state.shells(id) == army["plan"][0]):
		return "Waits while artillery shells %s" % _provinces.get_province(army["plan"][0])["name"]
	return "Attacks only with a plan"


func _on_plan_toggled(on: bool) -> void:
	_planning = on
	_choosing_front = false
	_show_selected()
	if on:
		_show_toast("Tap provinces in order to attack; tap the last again to undo", 4.0)


## Adds a province to the selected army's plan, or removes it when it is the last target. The sea ends planning.
func _plan_target(province: int) -> void:
	var army: int = _selected_army()
	if province == 0 or army == 0:
		_planning = false
		_show_selected()
		return
	var country: String = state.armies[army]["owner"]
	var plan: Array = state.armies[army]["plan"]
	if not plan.is_empty() and plan.back() == province:
		SetPlanCommand.new(country, army, plan.slice(0, -1)).apply(state)
		return
	# A target taken a moment ago stays in the plan until the army looks again.
	plan = plan.filter(func(p: int) -> bool: return not state.is_behind_front(p, state.armies[army]))
	if not SetPlanCommand.new(country, army, plan + [province]).apply(state):
		_show_toast(_refused_text(army, plan, province), 3.0)


## Why a province can't be the next target.
func _refused_text(army: int, plan: Array, province: int) -> String:
	var place: String = _provinces.get_province(province)["name"]
	var holder: String = state.controller_of(province)
	if holder == state.armies[army]["owner"]:
		return "%s is yours already" % place
	if holder != state.armies[army]["front"]:
		return "%s is held by %s, not %s" % [place, _country_name(holder), _country_name(state.armies[army]["front"])]
	if plan.has(province):
		return "%s is target %d already" % [place, plan.find(province) + 1]
	if state.neighbours(province).any(func(p: int) -> bool: return plan.has(p) or state.is_behind_front(p, state.armies[army])):
		for i: int in plan.size():
			if not state.neighbours(plan[i]).any(func(p: int) -> bool: return plan.find(p) in range(i) or state.is_behind_front(p, state.armies[army])):
				return "%s can't be reached any more, remove target %d first" % [_provinces.get_province(plan[i])["name"], i + 1]
		return "Target %s was taken by another country" % ", ".join(plan.filter(func(p: int) -> bool: return state.controller_of(p) != state.armies[army]["front"]).map(func(p: int) -> String: return _provinces.get_province(p)["name"]))
	return "%s isn't next to your land%s or a target" % [place, ", an ally's" if state.has_allies(state.armies[army]["owner"]) else ""]


func _halted_text(event: Dictionary) -> String:
	var army: String = state.armies[event["army"]]["name"]
	if event["reason"] == "done":
		return "%s: all targets taken" % army
	var place: String = _provinces.get_province(event["province"])["name"]
	return "%s: %s %s, attack stopped" % [army, "can't reach" if event["reason"] == "unreachable" else "too weak to take", place]


## Starts or stops the selected army's plan. Against a country at peace it asks first, then declares war.
func _on_attack_pressed() -> void:
	var army: int = _selected_army()
	var data: Dictionary = state.armies[army]
	_planning = false
	if data["attacking"] or state.at_war(data["owner"], data["front"]):
		RunPlanCommand.new(data["owner"], army, not data["attacking"]).apply(state)
	else:
		var target: String = _provinces.get_province(data["plan"][0])["name"]
		_confirm.open("Declare war on %s?" % _country_name(data["front"]), "%s attacks %s at once." % [data["name"], target], "Declare war", _declare_war_and_attack.bind(army, data["front"]))
	_show_selected()


func _declare_war_and_attack(army: int, enemy: String) -> void:
	# The clock may have run on while the question was open.
	if state.armies.has(army) and state.armies[army]["front"] == enemy and not state.armies[army]["plan"].is_empty():
		_declare_war_on(state.armies[army]["owner"], enemy)
		RunPlanCommand.new(state.armies[army]["owner"], army, true).apply(state)
		_show_selected()


## New army, join each other army, or leave: whatever makes sense for the selected divisions. Each item
## carries the army to give to AssignArmyCommand.
func _fill_army_menu() -> void:
	var menu: PopupMenu = _army_menu.get_popup()
	menu.clear()
	var picked: Array[int] = _units.selected_units
	var country: String = state.units[picked[0]]["owner"]
	_add_army_item("New army", AssignArmyCommand.NEW_ARMY)
	for army: int in state.armies:
		if state.armies[army]["owner"] == country and not picked.all(func(id: int) -> bool: return state.army_of(id) == army):
			_add_army_item("Join %s" % state.armies[army]["name"], army)
	if picked.any(func(id: int) -> bool: return state.army_of(id) != 0):
		_add_army_item("Leave army", AssignArmyCommand.NO_ARMY)


func _add_army_item(text: String, army: int) -> void:
	var menu: PopupMenu = _army_menu.get_popup()
	menu.add_item(text)
	menu.set_item_metadata(menu.item_count - 1, army)


func _on_army_menu_pressed(index: int) -> void:
	var picked: Array[int] = _units.selected_units
	if not picked.is_empty():
		AssignArmyCommand.new(state.units[picked[0]]["owner"], picked, _army_menu.get_popup().get_item_metadata(index)).apply(state)
		_show_selected()


## Selects these divisions and offers them in the list.
func _pick(units: Array) -> void:
	_stack.assign(units)
	_units.selected_units = _stack.duplicate()


func _order_selected(province: int) -> void:
	var total: int = _units.selected_units.size()
	var refused: Array = state.together(func() -> Array:
		return _units.selected_units.filter(func(id: int) -> bool: return not MoveUnitCommand.new(id, province).apply(state)))
	var stuck: int = refused.size()
	var guns: Array = _units.selected_units.filter(state.is_artillery)
	var place: String = _provinces.get_province(province)["name"]
	if guns.any(func(id: int) -> bool: return state.shells(id) == province):
		_show_toast("Artillery shells %s and stays where it is%s" % [place, "\n" + NO_SCOUTS if guns.any(state.shells_blind) else ""], 3.0)
	elif guns.any(func(id: int) -> bool: return state.units[id]["shelling"] == province):
		_show_toast("Artillery moves up to shell %s" % place, 3.0)
	elif stuck > 0 and stuck == guns.size() and state.at_war(state.units[guns[0]]["owner"], state.controller_of(province)) and state.sight(state.player).level(province) != Sight.NONE and not state.enemies_in(state.units[guns[0]]["owner"], province):
		_show_toast("Artillery can't take ground: no enemy to shell in %s" % place, 3.0)
	elif stuck > 0 and refused.all(state.is_scout) and state.at_war(state.units[refused[0]]["owner"], state.controller_of(province)):
		_show_toast("Armoured cars scout one province beyond your land, no further", 3.0)
	elif stuck == total:
		_show_toast("No route")
	elif stuck > 0:
		_show_toast("%d of %d divisions have no route" % [stuck, total], 3.0)


## Whether the player may give this unit orders: their own, or any unit before a country is chosen.
func _commands(unit: int) -> bool:
	return state.player.is_empty() or state.units[unit]["owner"] == state.player


func _on_country_picked(tag: String) -> void:
	state.player = tag
	state.ai_enabled = true
	_start_screen.visible = false
	_resources.refresh()
	_army_bar.refresh()
	_camera.focus(MapUnits.map_point(_provinces.get_province(_capitals[tag])), 1.0)


func _on_declare_war_pressed() -> void:
	_declare_war_on(state.player, state.owner_of(_selected))
	_show_selected()


func _declare_war_on(country: String, target: String) -> void:
	if not DeclareWarCommand.new(country, target).apply(state) and DeclareWarCommand.guests(state, country, target):
		_show_toast("Not while divisions stand on each other's land: first move them out of %s" % _country_name(target), 4.0)


func _show_toast(text: String, seconds: float = 1.5) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_timer.start(seconds)


func _country_name(tag: String) -> String:
	for country: Dictionary in _countries:
		if country["tag"] == tag:
			return country["name"]
	return tag


func _show_selected() -> void:
	var alive: Callable = func(id: int) -> bool: return state.units.has(id)
	_stack = _stack.filter(alive)
	if not _units.selected_units.all(alive):
		_units.selected_units = _units.selected_units.filter(alive)
	var picked: Array[int] = _units.selected_units
	if not state.sight(state.player).sees(_inspected):
		_inspected = 0
	_show_stack()
	_show_battle()
	var unit: int = picked[0] if picked.size() == 1 else _inspected
	_panel.visible = _selected != 0 or unit != 0 or picked.size() > 1 or _stack_box.visible
	_debug.visible = _selected != 0 and OS.is_debug_build()
	_declare_war.visible = false
	_build.visible = false
	_army_menu.visible = not picked.is_empty()
	var army: int = _selected_army()
	_army_bar.selected = army
	if _units.selected_army != army:
		_units.selected_army = army
		_draw_fronts()
		_lut_texture.update(province_lut)
	_choosing_front = _choosing_front and army != 0
	_front_row.visible = army != 0
	_front_hint.visible = army != 0
	_front.set_pressed_no_signal(_choosing_front)
	if army != 0:
		var enemy: String = state.armies[army]["front"]
		_front.text = "Done" if _choosing_front else "Front line" if enemy.is_empty() else "Front: %s" % _country_name(enemy)
		_end_front.visible = not enemy.is_empty()
		_front_hint.text = _front_text(army)
		_attack.text = "Stop attack" if state.armies[army]["attacking"] else "Start attack"
		_attack.visible = not state.armies[army]["plan"].is_empty()
	_plan_box.visible = army != 0 and not state.armies[army]["front"].is_empty()
	_planning = _planning and _plan_box.visible
	_plan.set_pressed_no_signal(_planning)
	_terrain.visible = _selected != 0
	_name.add_theme_font_size_override("font_size", 22 if _stack_box.visible else 28)
	if unit != 0:
		_name.text = _unit_text(unit) if army == 0 else "%s\n%s" % [state.armies[army]["name"], _unit_text(unit)]
		return
	if picked.size() > 1 or _stack_box.visible:
		_name.text = _group_text(picked)
		return
	if not _panel.visible:
		return
	var owner_tag: String = state.owner_of(_selected)
	_declare_war.visible = not state.player.is_empty() and owner_tag != state.player and not state.at_war(state.player, owner_tag)
	var controller: String = state.controller_of(_selected)
	_show_factory()
	# The build buttons need the height, so above them the text takes fewer lines.
	_name.text = ("%s, %s" if _build.visible else "%s\n%s") % [_provinces.get_province(_selected)["name"], owner_tag]
	if controller != owner_tag:
		_name.text += " (held by %s)" % controller
	if state.allied(state.player, controller):
		_name.text += "\nally, your divisions may cross"
	if not state.is_supplied(controller, _selected):
		_name.text += "\ncut off from supplies"
	_name.text += _sight_text(_selected)
	var enemies: Array[String] = _tags.filter(func(tag: String) -> bool: return state.at_war(owner_tag, tag))
	if _build.visible and enemies.size() > MOST_ENEMIES:
		enemies = enemies.slice(0, 3) + (["%d more" % (enemies.size() - 3)] as Array[String])
	if not enemies.is_empty():
		_name.text += "\nat war with " + ", ".join(enemies)
	_terrain.text = _terrain_text(_selected)


## Keeps the build panel right below the province's, and the division list as tall as the screen has room for.
func _on_panel_resized() -> void:
	# Offsets, as setting the position would also fix the height.
	_build.offset_top = _panel.position.y + _panel.size.y + PANEL_GAP
	_build.offset_bottom = _build.offset_top
	_fit_stack()


func _fit_stack() -> void:
	var rest: float = _panel.get_combined_minimum_size().y - _stack_scroll.custom_minimum_size.y
	var rows: int = mini(_stack.size(), STACK_ROWS if _selected_army() == 0 else ARMY_STACK_ROWS)
	_stack_scroll.custom_minimum_size.y = clampf(get_viewport_rect().size.y - 2.0 * _panel.position.y - rest, STACK_ROW_HEIGHT, rows * STACK_ROW_HEIGHT)
	# A panel grows with its text by itself, but only shrinks when told.
	_panel.set_deferred("offset_bottom", _panel.offset_top)


## What the player knows of the divisions in a province that it doesn't see fully.
func _sight_text(province: int) -> String:
	var sight: Sight = state.sight(state.player)
	if sight.level(province) == Sight.NONE:
		return "\nNot visible"
	if sight.size(province) > 0:
		return "\n" + BattlePanel.unknown_text(sight.size(province))
	return "\nNo divisions seen" if sight.level(province) == Sight.ROUGH and sight.divisions(province).is_empty() else ""


## The list to pick divisions from, when the tapped counter holds more than one.
func _show_stack() -> void:
	_stack_box.visible = _stack.size() > 1
	if not _stack_box.visible:
		return
	if _stack_buttons.keys() != _stack:
		_fill_stack_list()
	for id: int in _stack:
		var button: Button = _stack_buttons[id]
		button.text = "%s, %d%%" % [_type_name(state.units[id]["type"]), ceili(state.units[id]["strength"])]
		button.set_pressed_no_signal(_units.selected_units.has(id))
	_fit_stack()
	_stack_all.set_pressed_no_signal(_units.selected_units.size() == _stack.size())


func _fill_stack_list() -> void:
	for button: Button in _stack_buttons.values():
		button.queue_free()
	_stack_buttons.clear()
	for id: int in _stack:
		var button := Button.new()
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(0, STACK_ROW_HEIGHT)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 22)
		button.mouse_filter = Control.MOUSE_FILTER_PASS  # so a drag over the buttons scrolls the list
		button.toggled.connect(_on_division_toggled.bind(id))
		_light_up_when_pressed(button)
		_stack_list.add_child(button)
		_stack_buttons[id] = button


## Picked rows get the colour that marks a selected counter on the map.
func _light_up_when_pressed(button: Button) -> void:
	for colour: String in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(colour, MapUnits.HIGHLIGHT)


func _on_division_toggled(on: bool, unit: int) -> void:
	_units.selected_units = _stack.filter(func(id: int) -> bool: return on if id == unit else _units.selected_units.has(id))
	_show_selected()


func _on_all_toggled(on: bool) -> void:
	_units.selected_units = _stack.filter(func(_id: int) -> bool: return on)
	_show_selected()


## The build panel, for a factory province the player owns and controls.
func _show_factory() -> void:
	var tag: String = state.player
	_build.visible = not tag.is_empty() and state.is_factory(_selected) and state.owner_of(_selected) == tag and state.controller_of(_selected) == tag
	if not _build.visible:
		return
	for unit_type: String in _build_buttons:
		_build_buttons[unit_type].disabled = not state.can_build(tag, _selected, unit_type)
	var on_order: int = _provinces.ids().filter(state.is_factory).reduce(func(sum: int, p: int) -> int: return sum + state.queue(p).filter(func(o: Dictionary) -> bool: return o["owner"] == tag).size(), 0)
	_keeps.text = "You have %d divisions%s and can keep %d" % [state.divisions_of(tag), ", %d on order," % on_order if on_order > 0 else "", state.keeps(tag)]
	var orders: Array = state.queue(_selected)
	if orders.is_empty():
		_queue.text = "Factory: idle"
		return
	var names: Array[String] = []
	for order: Dictionary in orders:
		names.append(_type_name(order["type"]))
	_queue.text = "Building %s, %s left" % [names[0], _duration(orders[0]["hours_left"])]
	if names.size() > 1:
		_queue.text += ", then " + ", ".join(names.slice(1))


## "Forest" and what it leaves of the attack and speed of each unit type the player has.
func _terrain_text(province: int) -> String:
	var lines: Array[String] = [state.terrain_of(province).capitalize() + ("" if state.season == Seasons.DRY else ", %s" % state.season)]
	var mine: Array = state.units.keys().filter(_commands).map(func(id: int) -> String: return state.units[id]["type"])
	for unit_type: String in state.unit_types:
		var attack: float = state.terrain_effect(unit_type, province, "attack")
		var speed: float = state.speed_effect(unit_type, province)
		if mine.has(unit_type) and (attack < 1.0 or speed < 1.0):
			lines.append("%s: attack %d%%, speed %d%%" % [_type_name(unit_type), roundi(attack * 100), roundi(speed * 100)])
	return "\n".join(lines)


func _type_name(unit_type: String) -> String:
	return state.unit_types[unit_type]["name"]


func _build_text(unit_type: String) -> String:
	var data: Dictionary = state.unit_types[unit_type]
	var costs: Array[String] = []
	for resource: String in data["cost"]:
		costs.append("%d %s" % [data["cost"][resource], resource])
	return "%s, %d days\n%s\n%s" % [data["name"], data["build_days"], ", ".join(costs), data["use"]]


func _duration(hours: int) -> String:
	return "%d hours" % hours if hours < 24 else "%d days" % ceili(hours / 24.0)


func _on_build_pressed(unit_type: String) -> void:
	BuildUnitCommand.new(state.player, _selected, unit_type).apply(state)
	_show_selected()


## "3 divisions (NLD), 92% strength" and how many of each type.
func _group_text(ids: Array[int]) -> String:
	if ids.is_empty():
		return "No division picked"
	var strength := 0.0
	var counts: Dictionary = {}
	for id: int in ids:
		strength += state.units[id]["strength"]
		counts[state.units[id]["type"]] = counts.get(state.units[id]["type"], 0) + 1
	var types: Array = counts.keys().map(func(t: String) -> String: return "%d %s" % [counts[t], _type_name(t).to_lower()])
	var text := "%d divisions (%s), %d%% strength\n%s" % [ids.size(), state.units[ids[0]]["owner"], ceili(strength / ids.size()), ", ".join(types)]
	var cut_off: Array = ids.filter(func(id: int) -> bool: return state.units[id]["cut_off"] > 0)
	if not cut_off.is_empty():
		var longest: int = cut_off.reduce(func(a: int, b: int) -> int: return a if state.units[a]["cut_off"] >= state.units[b]["cut_off"] else b)
		text += "\n" + ("" if cut_off.size() == ids.size() else "%d " % cut_off.size()) + _supply_text(longest).strip_edges()
	var shelling: Dictionary = {}
	for id: int in ids:
		if state.shells(id) != 0:
			shelling[state.shells(id)] = _shelling_text(id)
	for line: String in shelling.values():
		text += "\n" + line
	var army: int = _selected_army()
	if army == 0:
		return text
	var away: int = state.armies[army]["detached"].size()
	return "%s\n%s%s" % [state.armies[army]["name"], text, "\n%d away from the front" % away if away > 0 else ""]


func _cut_off_text(event: Dictionary) -> String:
	var text: String = "%s cut off in %s" % [BattlePanel.count(event["divisions"]), _provinces.get_province(event["province"])["name"]]
	if event["more"] == 0:
		return text
	return text + " and %d other %s" % [event["more"], "province" if event["more"] == 1 else "provinces"]


## How long divisions still have supplies, or what the lack of them costs; empty for those that aren't cut off.
func _supply_text(unit: int) -> String:
	var hours: int = state.units[unit]["cut_off"]
	if hours == 0:
		return ""
	if hours < GameState.SUPPLIES_LAST:
		return "cut off, supplies for %s\n" % _duration(GameState.SUPPLIES_LAST - hours)
	var lost: int = roundi((1.0 - state.supply_effect(unit)) * 100.0)
	return "cut off for %s, %s\n" % [_duration(hours), "losing strength" if lost == 0 else "attack -%d%%" % lost]


func _caught_text(event: Dictionary) -> String:
	var place: String = _provinces.get_province(event["province"])["name"]
	if event["lost"]:
		return "Armoured cars caught in %s and lost" % place
	var unit: Dictionary = state.units[event["unit"]]
	var then: String = "staying there"
	if unit["province"] != event["province"]:
		then = "going back to %s" % _provinces.get_province(unit["province"])["name"]
	elif not unit["route"].is_empty():
		then = "driving on to %s" % _provinces.get_province(unit["route"][-1])["name"]
	return "Armoured cars caught in %s, %s with %d%% strength" % [place, then, ceili(unit["strength"])]


## "shelling Antwerp", with ", defenders at 82%" on average when the player sees them all, and whether scouts are missed.
func _shelling_text(unit: int) -> String:
	var blind: String = "\n" + NO_SCOUTS if state.shells_blind(unit) else ""
	var province: int = state.shells(unit)
	var hit: Array = Odds.garrison(state, province, state.units[unit]["owner"])
	if hit.any(func(id: int) -> bool: return id < 0):
		return "shelling %s%s" % [_provinces.get_province(province)["name"], blind]
	var strength: float = hit.reduce(func(sum: float, id: int) -> float: return sum + state.units[id]["strength"], 0.0) / hit.size()
	return "shelling %s, defenders at %d%%%s" % [_provinces.get_province(province)["name"], ceili(strength), blind]


func _unit_text(unit: int) -> String:
	var data: Dictionary = state.units[unit]
	var text := "%s (%s), %d%% strength\n%s" % [_type_name(data["type"]), data["owner"], ceili(data["strength"]), _supply_text(unit)]
	if state.in_battle(unit):
		return text + "in battle at %s" % _provinces.get_province(state.battle_of(unit))["name"]
	if state.shells(unit) != 0:
		return text + _shelling_text(unit)
	if state.scouting(unit) and data["route"].is_empty():
		var chance: float = Odds.caught_in_a_day(state, Odds.garrison(state, data["province"], data["owner"]))
		return text + "scouting %s\n%d%% a day to be caught" % [_provinces.get_province(data["province"])["name"], roundi(chance * 100.0)]
	if data["route"].is_empty():
		var shelled: bool = state.guns_on(data["province"]).any(func(gun: int) -> bool: return state.at_war(data["owner"], state.units[gun]["owner"]))
		return text + "in %s%s" % [_provinces.get_province(data["province"])["name"], ", under artillery fire" if shelled else ""]
	var eta: String = _duration(state.eta_hours(unit))
	text += "to %s in %s" % [_provinces.get_province(data["route"].back())["name"], eta]
	return text if data["shelling"] == 0 else text + "\nto shell %s" % _provinces.get_province(data["shelling"])["name"]
