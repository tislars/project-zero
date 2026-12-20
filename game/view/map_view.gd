class_name MapView
extends Node2D
## Shows provinces.png through the ID shader.

@onready var _map: Sprite2D = $Map


func _ready() -> void:
	_fit_to_viewport()


# shortcut: scales the whole map into the window; replace with the M1-11 camera.
func _fit_to_viewport() -> void:
	var view: Vector2 = get_viewport_rect().size
	var map: Vector2 = _map.texture.get_size()
	var fit: float = minf(view.x / map.x, view.y / map.y)
	scale = Vector2(fit, fit)
	position = (view - map * fit) / 2.0
