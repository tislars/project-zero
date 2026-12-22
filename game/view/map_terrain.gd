class_name MapTerrain
extends MeshInstance2D
## Trees, hills, mountains, houses and fields drawn on the map. tools/terrain_art.py draws them and picks their
## places; here they become one mesh, so all of them cost one draw call.

const PLACES_PATH := "res://data/terrain_art.json"
const CELL := 128.0  # atlas pixels per symbol, as in tools/terrain_art.py
const MAX_SIZE := 255.0  # the size travels to the shader in an 8-bit vertex colour


func _ready() -> void:
	mesh = _build(JSON.parse_string(FileAccess.get_file_as_string(PLACES_PATH)))
	# Android reports about 160 dpi per density step, as for the labels.
	(material as ShaderMaterial).set_shader_parameter("ui_scale", maxf(1.0, DisplayServer.screen_get_dpi() / 160.0))


## places: [atlas cell, x of the middle, y of the foot, size] per symbol, in drawing order.
func _build(places: Array) -> ArrayMesh:
	var columns: int = roundi(texture.get_width() / CELL)
	var cell := Vector2(CELL, CELL) / texture.get_size()
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	for place: Array in places:
		var index: int = int(place[0])
		var size: float = place[3]
		var corner := Vector2(place[1] - size / 2.0, place[2] - size)
		var uv := Vector2(index % columns, index / columns) * cell
		var first: int = points.size()
		for step: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			points.append(corner + step * size)
			uvs.append(uv + step * cell)
			colours.append(Color(size / MAX_SIZE, 0.0, 0.0))
		for i: int in [0, 1, 2, 0, 2, 3]:
			indices.append(first + i)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result
