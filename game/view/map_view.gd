class_name MapView
extends Node2D
## Shows provinces.png through the ID shader, coloured by owner and striped where another country is in
## control, with a camera to pan and zoom it. A tap selects a province; tapping it again or the sea
## deselects it. Debug builds get buttons that hand control of the selected province to a country, spawn a division there or declare war on its owner.

const PROVINCES_PATH := "res://data/provinces.json"
const COUNTRIES_PATH := "res://data/countries.json"

const OWNER_ROW := 0
const CONTROLLER_ROW := 1

## The starting position for a new game; empty for a blank map (tests).
@export var scenario: String = Scenario.PATH_1939
## Set by Continue before the scene reloads: start from the autosave instead of the scenario.
static var resume := false
## Reloads the scene; tests replace it.
var restart: Callable = func() -> void: get_tree().reload_current_scene()
var state: GameState
## One column per province ID, one row for the owner and one for the controller: the country's colour,
## and in alpha its number (0 for none), so the shader can tell countries apart for borders and stripes.
## A change rewrites one texel; provinces.png never changes.
var province_lut: Image
var _lut_texture: ImageTexture
var _country_texels: Dictionary[String, Color] = {}
var _tags: Array[String] = []
var _ids: Image
var _provinces: ProvinceIndex
var _selected: int = 0
## A unit of another country, shown in the panel but not under the player's orders.
var _inspected: int = 0
var _capitals: Dictionary[String, int] = {}
var _countries: Array = []

@onready var _map: Sprite2D = $Map
@onready var _camera: MapCamera = $Camera
@onready var _panel: Control = $Ui/ProvincePanel
@onready var _name: Label = $Ui/ProvincePanel/Box/ProvinceName
@onready var _terrain: Label = $Ui/ProvincePanel/Box/Terrain
@onready var _labels: MapLabels = $Ui/Labels
@onready var _units: MapUnits = $Ui/Units
@onready var _toast: Label = $Ui/Toast
@onready var _clock: GameClock = $Clock
@onready var _hud: Hud = $Ui/Hud
@onready var _resources: ResourceBar = $Ui/ResourceBar
@onready var _debug: Control = $Ui/DebugPanel
@onready var _declare_war: Button = $Ui/ProvincePanel/Box/DeclareWar
@onready var _build: Control = $Ui/ProvincePanel/Box/Build
@onready var _queue: Label = $Ui/ProvincePanel/Box/Build/Queue
## Unit type -> its build button in the panel.
var _build_buttons: Dictionary[String, Button] = {}
@onready var _start_screen: StartScreen = $Ui/StartScreen
@onready var _end_screen: EndScreen = $Ui/EndScreen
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
	for tag: String in _tags:
		_debug_country.add_item(tag)
	$Ui/DebugPanel/Give.pressed.connect(_on_give_pressed)
	$Ui/DebugPanel/Spawn.pressed.connect(_on_spawn_pressed)
	$Ui/DebugPanel/War.pressed.connect(_on_war_pressed)
	(_map.material as ShaderMaterial).set_shader_parameter("selected_id", 0)
	_camera.map_size = _map.texture.get_size()
	_camera.reset_view()
	_labels.camera = _camera
	_labels.setup(_provinces)
	_units.state = state
	_units.clock = _clock
	_units.camera = _camera
	_units.labels = _labels
	var colours: Dictionary[String, Color] = {}
	for tag: String in _tags:
		colours[tag] = Color(_country_texels[tag], 1.0)
	_units.setup(_provinces, colours)
	_camera.tapped.connect(_on_tapped)
	_declare_war.pressed.connect(_on_declare_war_pressed)
	for unit_type: String in state.unit_types:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 72)
		button.add_theme_font_size_override("font_size", 22)
		button.text = _build_text(unit_type)
		button.pressed.connect(_on_build_pressed.bind(unit_type))
		_build.add_child(button)
		_build.move_child(button, _build.get_child_count() - 2)
		_build_buttons[unit_type] = button
	_start_screen.setup(_countries, _saved_text())
	_start_screen.picked.connect(_on_country_picked)
	_start_screen.continued.connect(_on_continue_pressed)
	_end_screen.new_game.connect(_on_new_game_pressed)
	_start_screen.visible = not scenario.is_empty() and state.player.is_empty()
	if not state.player.is_empty():
		_camera.focus(MapUnits.map_point(_provinces.get_province(_capitals[state.player])), 1.0)


func _notification(what: int) -> void:
	# Not while the end screen is up: the game is over and its save already removed.
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST] and state != null and not state.player.is_empty() and not _end_screen.visible:
		SaveFile.write(state)


## "Germany, 3 Sep 1939" for the saved game, or empty when there is none.
func _saved_text() -> String:
	var saved: Dictionary = SaveFile.peek()
	if saved.is_empty() or saved["player"] == "":
		return ""
	var date: String = Hud.format_date(int(saved["hour"]))
	return "%s, %s" % [_country_name(saved["player"]), date.substr(0, date.find(","))]


## The game is decided: pause, drop the autosave so Continue can't bring it back, and say how it ended.
func _on_game_over(outcome: String) -> void:
	_clock.speed = 0
	SaveFile.remove()
	var date: String = Hud.format_date(state.hour)
	date = date.substr(0, date.find(","))
	if outcome == "lost":
		_end_screen.open("Defeat", "%s capitulated on %s." % [_country_name(state.player), date], false)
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
	province_lut = Image.create(_provinces.ids().max() + 1, 2, false, Image.FORMAT_RGBA8)
	for id: int in _provinces.ids():
		province_lut.set_pixel(id, OWNER_ROW, _texel(state.owner_of(id)))
		province_lut.set_pixel(id, CONTROLLER_ROW, _texel(state.controller_of(id)))
	_lut_texture = ImageTexture.create_from_image(province_lut)
	(_map.material as ShaderMaterial).set_shader_parameter("province_lut", _lut_texture)


func _texel(tag: String) -> Color:
	return _country_texels.get(tag, Color.TRANSPARENT)


func _on_events(list: Array[Dictionary]) -> void:
	var lut_changed := false
	for event: Dictionary in list:
		match event["type"]:
			"owner_changed":
				province_lut.set_pixel(event["province"], OWNER_ROW, _texel(state.owner_of(event["province"])))
				lut_changed = true
			"controller_changed":
				province_lut.set_pixel(event["province"], CONTROLLER_ROW, _texel(state.controller_of(event["province"])))
				lut_changed = true
			"time_changed":
				if event["hour"] % 24 == 0 and not state.player.is_empty():
					SaveFile.write(state)
			"game_over":
				_on_game_over(event["outcome"])
			"country_defeated":
				_show_toast("%s capitulates" % _country_name(event["country"]), 3.0)
	if lut_changed or _units.selected_unit != 0 or _inspected != 0 or _selected != 0:
		if lut_changed:
			_lut_texture.update(province_lut)
		_show_selected()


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


## A tap on a counter selects (or deselects) its unit. With a unit selected, a tap on a province orders it
## there and a tap on the sea deselects it. Otherwise a tap selects the province.
func _on_tapped(screen_point: Vector2) -> void:
	var unit: int = _units.counter_at(screen_point)
	var id: int = province_at(screen_point)
	var inspected: int = 0
	if unit != 0 and not _commands(unit) and _units.selected_unit != 0:
		# Your division is selected and you tap an enemy counter: march on that province.
		if not MoveUnitCommand.new(_units.selected_unit, state.units[unit]["province"]).apply(state):
			_show_toast("No route")
		id = 0
	elif unit != 0 and not _commands(unit):
		inspected = 0 if unit == _inspected else unit
		_units.selected_unit = 0
		id = 0
	elif unit != 0:
		_units.selected_unit = 0 if unit == _units.selected_unit else unit
		id = 0
	elif _units.selected_unit != 0:
		if id == 0:
			_units.selected_unit = 0
		elif not MoveUnitCommand.new(_units.selected_unit, id).apply(state):
			_show_toast("No route")
		id = 0
	elif id == _selected:
		id = 0
	_selected = id
	_inspected = inspected
	(_map.material as ShaderMaterial).set_shader_parameter("selected_id", _selected)
	_show_selected()


## Whether the player may give this unit orders: their own, or any unit before a country is chosen.
func _commands(unit: int) -> bool:
	return state.player.is_empty() or state.units[unit]["owner"] == state.player


func _on_country_picked(tag: String) -> void:
	state.player = tag
	state.ai_enabled = true
	_start_screen.visible = false
	_resources.refresh()
	_camera.focus(MapUnits.map_point(_provinces.get_province(_capitals[tag])), 1.0)


func _on_declare_war_pressed() -> void:
	DeclareWarCommand.new(state.player, state.owner_of(_selected)).apply(state)
	_show_selected()


func _show_toast(text: String, seconds: float = 1.5) -> void:
	_toast.text = text
	_toast.visible = true
	get_tree().create_timer(seconds).timeout.connect(func() -> void: _toast.visible = _toast.visible and _toast.text != text)


func _country_name(tag: String) -> String:
	for country: Dictionary in _countries:
		if country["tag"] == tag:
			return country["name"]
	return tag


func _show_selected() -> void:
	if not state.units.has(_units.selected_unit):
		_units.selected_unit = 0
	if not state.units.has(_inspected):
		_inspected = 0
	var unit: int = _units.selected_unit if _units.selected_unit != 0 else _inspected
	_panel.visible = _selected != 0 or unit != 0
	_debug.visible = _selected != 0 and OS.is_debug_build()
	_declare_war.visible = false
	_build.visible = false
	_terrain.visible = _selected != 0 and unit == 0
	if unit != 0:
		_name.text = _unit_text(unit)
		return
	if not _panel.visible:
		return
	var owner_tag: String = state.owner_of(_selected)
	_declare_war.visible = not state.player.is_empty() and owner_tag != state.player and not state.at_war(state.player, owner_tag)
	var controller: String = state.controller_of(_selected)
	_name.text = "%s\n%s" % [_provinces.get_province(_selected)["name"], owner_tag]
	if controller != owner_tag:
		_name.text += " (held by %s)" % controller
	var enemies: Array[String] = _tags.filter(func(tag: String) -> bool: return state.at_war(owner_tag, tag))
	if not enemies.is_empty():
		_name.text += "\nat war with " + ", ".join(enemies)
	_terrain.text = _terrain_text(_selected)
	_show_factory()


## The build panel, for a factory province the player owns and controls.
func _show_factory() -> void:
	var tag: String = state.player
	_build.visible = not tag.is_empty() and state.is_factory(_selected) and state.owner_of(_selected) == tag and state.controller_of(_selected) == tag
	if not _build.visible:
		return
	for unit_type: String in _build_buttons:
		_build_buttons[unit_type].disabled = not state.can_build(tag, _selected, unit_type)
	var orders: Array = state.queue(_selected)
	if orders.is_empty():
		_queue.text = "Factory: idle"
		return
	var names: Array[String] = []
	for order: Dictionary in orders:
		names.append(order["type"].capitalize())
	_queue.text = "Building %s, %s left" % [names[0], _duration(orders[0]["hours_left"])]
	if names.size() > 1:
		_queue.text += "\nthen " + ", ".join(names.slice(1))


## "Forest" and what it leaves of each unit type's attack and speed; plains change nothing.
func _terrain_text(province: int) -> String:
	var lines: Array[String] = [state.terrain_of(province).capitalize()]
	for unit_type: String in state.unit_types:
		var attack: float = state.terrain_effect(unit_type, province, "attack")
		var speed: float = state.terrain_effect(unit_type, province, "speed")
		if attack < 1.0 or speed < 1.0:
			lines.append("%s: attack %d%%, speed %d%%" % [unit_type.capitalize(), roundi(attack * 100), roundi(speed * 100)])
	return "\n".join(lines)


func _build_text(unit_type: String) -> String:
	var data: Dictionary = state.unit_types[unit_type]
	var costs: Array[String] = []
	for resource: String in data["cost"]:
		costs.append("%d %s" % [data["cost"][resource], resource])
	return "Build %s\n%s, %d days" % [unit_type, ", ".join(costs), data["build_days"]]


func _duration(hours: int) -> String:
	return "%d hours" % hours if hours < 24 else "%d days" % ceili(hours / 24.0)


func _on_build_pressed(unit_type: String) -> void:
	BuildUnitCommand.new(state.player, _selected, unit_type).apply(state)
	_show_selected()


func _unit_text(unit: int) -> String:
	var data: Dictionary = state.units[unit]
	var text := "%s division (%s), %d%% strength\n" % [data["type"].capitalize(), data["owner"], ceili(data["strength"])]
	if state.in_battle(unit):
		var front: int = data["route"][0] if state.attacking(unit) else data["province"]
		return text + "in battle at %s" % _provinces.get_province(front)["name"]
	if data["route"].is_empty():
		return text + "in %s" % _provinces.get_province(data["province"])["name"]
	var eta: String = _duration(state.eta_hours(unit))
	return text + "marching to %s, %s" % [_provinces.get_province(data["route"].back())["name"], eta]
