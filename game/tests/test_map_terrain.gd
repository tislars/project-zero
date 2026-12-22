extends GutTest


func test_every_symbol_stands_in_a_province_with_its_terrain() -> void:
	var view: MapView = load("res://view/map_view.tscn").instantiate()
	view.scenario = ""
	add_child_autofree(view)
	var terrain: MapTerrain = view.get_node("Terrain")
	var arrays: Array = terrain.mesh.surface_get_arrays(0)
	var points: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var rows: Array[String] = ["plains", "forest", "hills", "mountains", "city"]
	var ids: Image = (view.get_node("Map") as Sprite2D).texture.get_image()
	var wrong: int = 0
	for i: int in range(0, points.size(), 4):
		var middle := Vector2i(((points[i] + points[i + 2]) / 2.0 + Vector2(0, (points[i + 2].y - points[i].y) * 0.25)).floor())
		var province: int = ProvinceIndex.decode_id(ids.get_pixelv(middle))
		if province == 0 or view._provinces.get_province(province)["terrain"] != rows[roundi(uvs[i].y * rows.size())]:
			wrong += 1
	assert_gt(points.size(), 0)
	assert_eq(wrong, 0)
