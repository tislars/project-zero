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


func test_province_lut_holds_each_province_owner_colour() -> void:
	var view: MapView = _view()
	var nld: Color = Color.html(_country("NLD")["colour"])
	assert_true(Color(view.province_lut.get_pixel(_province, 0), 1.0).is_equal_approx(nld))
	assert_eq(view.province_lut.get_pixel(0, 0).a8, 0, "sea has no owner")


func test_owner_change_updates_only_that_texel() -> void:
	var view: MapView = _view()
	var before: Image = view.province_lut.duplicate()
	view.state.set_owner(_province, "DEU")
	var deu: Color = Color.html(_country("DEU")["colour"])
	var texel: Color = view.province_lut.get_pixel(_province, 0)
	assert_true(Color(texel, 1.0).is_equal_approx(Color(deu, 1.0)))
	assert_ne(texel.a8, before.get_pixel(_province, 0).a8, "alpha tells countries apart for the border")
	var changed := 0
	for x: int in before.get_width():
		if before.get_pixel(x, 0) != view.province_lut.get_pixel(x, 0):
			changed += 1
	assert_eq(changed, 1)


func _country(tag: String) -> Dictionary:
	var countries: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json"))
	return countries.filter(func(c: Dictionary) -> bool: return c["tag"] == tag)[0]


func test_selection_reaches_the_shader_and_clears_on_a_second_tap() -> void:
	var view: MapView = _view()
	var camera: MapCamera = view.get_node("Camera")
	var material: ShaderMaterial = view.get_node("Map").material
	var tap: Vector2 = _screen_point(view, _label_point + Vector2(0.5, 0.5))
	assert_eq(material.get_shader_parameter("selected_id"), 0)
	camera.tapped.emit(tap)
	assert_eq(material.get_shader_parameter("selected_id"), _province)
	camera.tapped.emit(tap)
	assert_eq(material.get_shader_parameter("selected_id"), 0)


func test_debug_button_hands_control_and_stripes_the_texel() -> void:
	var view: MapView = _view()
	var camera: MapCamera = view.get_node("Camera")
	camera.tapped.emit(_screen_point(view, _label_point + Vector2(0.5, 0.5)))
	var debug: Control = view.get_node("Ui/DebugPanel")
	assert_true(debug.visible)
	var country: OptionButton = debug.get_node("Country")
	for i: int in country.item_count:
		if country.get_item_text(i) == "DEU":
			country.select(i)
	var before: Image = view.province_lut.duplicate()
	debug.get_node("Give").pressed.emit()
	assert_eq(view.state.controller_of(_province), "DEU")
	assert_eq(view.state.owner_of(_province), "NLD")
	assert_eq(view.province_lut.get_pixel(_province, MapView.CONTROLLER_ROW).a8, _number(view, "DEU"))
	assert_eq(view.province_lut.get_pixel(_province, MapView.OWNER_ROW), before.get_pixel(_province, MapView.OWNER_ROW))
	assert_eq(view.get_node("Ui/ProvincePanel/ProvinceName").text, PROVINCE_NAME + "\nNLD (held by DEU)")


func test_debug_panel_hides_without_a_selection() -> void:
	assert_false(_view().get_node("Ui/DebugPanel").visible)


func _number(view: MapView, tag: String) -> int:
	var countries: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json"))
	return countries.map(func(c: Dictionary) -> String: return c["tag"]).find(tag) + 1


func test_starts_paused_and_the_hud_speeds_up_time() -> void:
	var view: MapView = _view()
	var clock: GameClock = view.get_node("Clock")
	var date: Label = view.get_node("Ui/Hud/Bar/Date")
	assert_eq(clock.speed, 0)
	assert_eq(date.text, "1 Sep 1939, 00:00")
	view.get_node("Ui/Hud/Bar/X5").pressed.emit()
	assert_eq(clock.speed, 5)
	clock._process(1.0)
	assert_eq(date.text, "1 Sep 1939, 02:00")
	view.get_node("Ui/Hud/Bar/Pause").pressed.emit()
	clock._process(1.0)
	assert_eq(date.text, "1 Sep 1939, 02:00")


func test_taps_on_the_hud_stay_off_the_map() -> void:
	var view: MapView = _view()
	assert_eq(view.get_node("Ui/Hud").mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(view.get_node("Ui/Hud/Bar/X1").mouse_filter, Control.MOUSE_FILTER_STOP)


func test_spawn_button_puts_a_division_in_the_selected_province() -> void:
	var view: MapView = _view()
	var id: int = view.state.owner_of(1).is_empty() and 2 or 1
	view._selected = id
	view.get_node("Ui/DebugPanel/Country").select(0)
	view.get_node("Ui/DebugPanel/Spawn").pressed.emit()
	assert_eq(view.state.units.size(), 1)
	assert_eq(view.state.units[1]["province"], id)
