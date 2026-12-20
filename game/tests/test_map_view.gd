extends GutTest

const PROVINCE_NAME := "Drenthe"
var _province: int
var _label_point: Vector2


func before_all() -> void:
	var index := ProvinceIndex.load_from("res://data/provinces.json")
	for id: int in index.ids():
		if index.get_province(id)["name"] == PROVINCE_NAME:
			_province = id
			var centroid: Array = index.get_province(id)["centroid"]
			_label_point = Vector2(centroid[0], centroid[1])



func test_the_test_province_exists() -> void:
	assert_ne(_province, 0, "%s is not in provinces.json; pick another province" % PROVINCE_NAME)


func _view() -> MapView:
	return add_child_autofree(load("res://view/map_view.tscn").instantiate())


func _screen_point(view: MapView, world: Vector2) -> Vector2:
	var camera: MapCamera = view.get_node("Camera")
	return (world - camera.position) * camera.zoom.x + view.get_viewport_rect().size / 2.0


func test_screen_point_resolves_to_the_province_at_several_zooms() -> void:
	var view: MapView = _view()
	var camera: MapCamera = view.get_node("Camera")
	var pixel_centre: Vector2 = _label_point + Vector2(0.5, 0.5)
	for zoom: float in [MapCamera.min_zoom(view.get_viewport_rect().size, camera.map_size), 1.0, 2.5, MapCamera.MAX_ZOOM]:
		camera._apply(_label_point + Vector2(150, -90), zoom)
		assert_eq(view.province_at(_screen_point(view, pixel_centre)), _province, "zoom %s" % zoom)


func test_sea_and_off_map_resolve_to_zero() -> void:
	var view: MapView = _view()
	assert_eq(view.province_at(_screen_point(view, Vector2(200, 200))), 0)
	assert_eq(view.province_at(Vector2(-50, -50)), 0)


func test_tap_shows_name_and_country_and_sea_hides_it() -> void:
	var view: MapView = _view()
	var camera: MapCamera = view.get_node("Camera")
	var panel: Control = view.get_node("Ui/ProvincePanel")
	assert_false(panel.visible)
	camera.tapped.emit(_screen_point(view, _label_point + Vector2(0.5, 0.5)))
	assert_true(panel.visible)
	assert_eq(view.get_node("Ui/ProvincePanel/ProvinceName").text, PROVINCE_NAME + "\nNLD")
	camera.tapped.emit(_screen_point(view, Vector2(200, 200)))
	assert_false(panel.visible)


func test_tapping_the_selected_province_again_deselects_it() -> void:
	var view: MapView = _view()
	var camera: MapCamera = view.get_node("Camera")
	var panel: Control = view.get_node("Ui/ProvincePanel")
	var tap: Vector2 = _screen_point(view, _label_point + Vector2(0.5, 0.5))
	camera.tapped.emit(tap)
	camera.tapped.emit(tap)
	assert_false(panel.visible)
	camera.tapped.emit(tap)
	assert_true(panel.visible)
