extends GutTest

const VIEW := Vector2(1280, 800)


func _labels() -> MapLabels:
	var view: MapView = add_child_autofree(load("res://view/map_view.tscn").instantiate())
	var labels: MapLabels = view.get_node("Ui/Labels")
	labels.ui_scale = 1.0
	return labels


func _kinds(placed: Array[Dictionary]) -> Dictionary:
	var kinds := {}
	for label: Dictionary in placed:
		kinds[label["kind"]] = true
	return kinds


func test_zoomed_out_shows_only_capitals() -> void:
	var labels: MapLabels = _labels()
	var camera: MapCamera = labels.camera
	var placed: Array[Dictionary] = labels.place(camera.position, MapCamera.min_zoom(VIEW, camera.map_size), VIEW)
	assert_eq(_kinds(placed).keys(), [MapLabels.Kind.CAPITAL])
	assert_true(placed.any(func(l: Dictionary) -> bool: return l["text"] == "Paris"))


func test_zoomed_in_shows_cities_and_province_names() -> void:
	var labels: MapLabels = _labels()
	var placed: Array[Dictionary] = labels.place(labels.camera.map_size / 2.0, 2.0, VIEW)
	var kinds: Dictionary = _kinds(placed)
	assert_true(kinds.has(MapLabels.Kind.CITY))
	assert_true(kinds.has(MapLabels.Kind.NAME))


func test_placed_labels_never_overlap_and_stay_on_screen() -> void:
	var labels: MapLabels = _labels()
	for zoom: float in [0.3, 0.6, 1.2, 2.5, MapCamera.MAX_ZOOM]:
		var placed: Array[Dictionary] = labels.place(labels.camera.map_size * Vector2(0.55, 0.45), zoom, VIEW)
		for i: int in placed.size():
			assert_true(Rect2(Vector2.ZERO, VIEW).encloses(placed[i]["rect"]))
			for j: int in range(i + 1, placed.size()):
				assert_false(placed[i]["rect"].intersects(placed[j]["rect"]), "zoom %s: %s / %s" % [zoom, placed[i]["text"], placed[j]["text"]])
