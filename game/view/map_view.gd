class_name MapView
extends Node2D
## Shows provinces.png through the ID shader, with a camera to pan and zoom it.

@onready var _map: Sprite2D = $Map
@onready var _camera: MapCamera = $Camera


func _ready() -> void:
	_camera.map_size = _map.texture.get_size()
	_camera.reset_view()
