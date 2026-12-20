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

@onready var _map: Sprite2D = $Map
@onready var _camera: MapCamera = $Camera
@onready var _panel: Control = $Ui/ProvincePanel
@onready var _name: Label = $Ui/ProvincePanel/ProvinceName
@onready var _labels: MapLabels = $Ui/Labels
@onready var _units: MapUnits = $Ui/Units
@onready var _toast: Label = $Ui/Toast
@onready var _clock: GameClock = $Clock
@onready var _hud: Hud = $Ui/Hud
@onready var _debug: Control = $Ui/DebugPanel
@onready var _debug_country: OptionButton = $Ui/DebugPanel/Country


func _ready() -> void:
	_ids = _map.texture.get_image()
	_provinces = ProvinceIndex.load_from(PROVINCES_PATH)
	_load_countries()
	state = GameState.create(_provinces, _tags)
	if not scenario.is_empty():
		Scenario.apply(Scenario.load_from(scenario), state)
	_build_province_lut()
	state.events.connect(_on_events)
	_clock.state = state
	_hud.clock = _clock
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


func _load_countries() -> void:
	var countries: Array = JSON.parse_string(FileAccess.get_file_as_string(COUNTRIES_PATH))
	assert(countries.size() < 255, "country numbers live in one 8-bit channel")
	for i: int in countries.size():
		_tags.append(countries[i]["tag"])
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
	if lut_changed or _units.selected_unit != 0:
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
	if unit != 0:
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
	(_map.material as ShaderMaterial).set_shader_parameter("selected_id", _selected)
	_show_selected()


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.visible = true
	get_tree().create_timer(1.5).timeout.connect(func() -> void: _toast.visible = false)


func _show_selected() -> void:
	if not state.units.has(_units.selected_unit):
		_units.selected_unit = 0
	var unit: int = _units.selected_unit
	_panel.visible = _selected != 0 or unit != 0
	_debug.visible = _selected != 0 and OS.is_debug_build()
	if unit != 0:
		_name.text = _unit_text(unit)
		return
	if not _panel.visible:
		return
	var owner_tag: String = state.owner_of(_selected)
	var controller: String = state.controller_of(_selected)
	_name.text = "%s\n%s" % [_provinces.get_province(_selected)["name"], owner_tag]
	if controller != owner_tag:
		_name.text += " (held by %s)" % controller
	var enemies: Array[String] = _tags.filter(func(tag: String) -> bool: return state.at_war(owner_tag, tag))
	if not enemies.is_empty():
		_name.text += "\nat war with " + ", ".join(enemies)


func _unit_text(unit: int) -> String:
	var data: Dictionary = state.units[unit]
	var text := "Infantry division (%s)\n" % data["owner"]
	if data["route"].is_empty():
		return text + "in %s" % _provinces.get_province(data["province"])["name"]
	var hours: int = state.eta_hours(unit)
	var eta: String = "%d hours" % hours if hours < 24 else "%d days" % ceili(hours / 24.0)
	return text + "marching to %s, %s" % [_provinces.get_province(data["route"].back())["name"], eta]
