class_name MapView
extends Node2D
## Shows provinces.png through the ID shader, with a camera to pan and zoom it. A tap selects a province;
## tapping it again or the sea deselects it.

const PROVINCES_PATH := "res://data/provinces.json"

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
	_camera.map_size = _map.texture.get_size()
	_camera.reset_view()
	_camera.tapped.connect(_on_tapped)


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
	_panel.visible = _selected != 0
	if _panel.visible:
		_name.text = "%s\n%s" % [province["name"], province["country_1939"]]
