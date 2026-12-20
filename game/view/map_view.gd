class_name MapView
extends Node2D
## Shows provinces.png through the ID shader, coloured by owner, with a camera to pan and zoom it. A tap
## selects a province; tapping it again or the sea deselects it.

const PROVINCES_PATH := "res://data/provinces.json"
const COUNTRIES_PATH := "res://data/countries.json"

var state: WorldState
## One texel per province ID: the owner's colour, and in alpha the owner's number (0 for none), so the
## shader can draw a thick border where owners differ. A change rewrites one texel; provinces.png never changes.
var owner_lut: Image
var _owner_texture: ImageTexture
var _owner_texels: Dictionary[String, Color] = {}
var _ids: Image
var _provinces: ProvinceIndex
var _selected: int = 0

@onready var _map: Sprite2D = $Map
@onready var _camera: MapCamera = $Camera
@onready var _panel: Control = $Ui/ProvincePanel
@onready var _name: Label = $Ui/ProvincePanel/ProvinceName


func _ready() -> void:
	_ids = _map.texture.get_image()
	_provinces = ProvinceIndex.load_from(PROVINCES_PATH)
	state = WorldState.from_provinces(_provinces)
	_build_owner_lut()
	state.owner_changed.connect(_on_owner_changed)
	(_map.material as ShaderMaterial).set_shader_parameter("selected_id", 0)
	_camera.map_size = _map.texture.get_size()
	_camera.reset_view()
	_camera.tapped.connect(_on_tapped)


func _build_owner_lut() -> void:
	var countries: Array = JSON.parse_string(FileAccess.get_file_as_string(COUNTRIES_PATH))
	assert(countries.size() < 255, "owner numbers live in one 8-bit channel")
	for i: int in countries.size():
		_owner_texels[countries[i]["tag"]] = Color(Color.html(countries[i]["colour"]), (i + 1) / 255.0)
	# shortcut: a 1-row texture caps IDs at the GPU's max texture width (4096 or more); use 2D rows past that.
	owner_lut = Image.create(_provinces.ids().max() + 1, 1, false, Image.FORMAT_RGBA8)
	for id: int in _provinces.ids():
		owner_lut.set_pixel(id, 0, _owner_texels.get(state.owner_of(id), Color.TRANSPARENT))
	_owner_texture = ImageTexture.create_from_image(owner_lut)
	(_map.material as ShaderMaterial).set_shader_parameter("owner_lut", _owner_texture)


func _on_owner_changed(province: int) -> void:
	owner_lut.set_pixel(province, 0, _owner_texels.get(state.owner_of(province), Color.TRANSPARENT))
	_owner_texture.update(owner_lut)


## The province ID under a screen point; 0 for sea and outside the map.
func province_at(screen_point: Vector2) -> int:
	var world: Vector2 = MapCamera.screen_to_world(screen_point, _camera.position, _camera.zoom.x, get_viewport_rect().size)
	var pixel := Vector2i(world.floor())
	if not Rect2i(Vector2i.ZERO, _ids.get_size()).has_point(pixel):
		return 0
	return ProvinceIndex.decode_id(_ids.get_pixelv(pixel))


func _on_tapped(screen_point: Vector2) -> void:
	var id: int = province_at(screen_point)
	var province: Dictionary = _provinces.get_province(id) if id != _selected else {}
	_selected = province.get("id", 0)
	(_map.material as ShaderMaterial).set_shader_parameter("selected_id", _selected)
	_panel.visible = _selected != 0
	if _panel.visible:
		_name.text = "%s\n%s" % [province["name"], province["country_1939"]]
