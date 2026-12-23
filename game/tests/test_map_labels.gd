extends GutTest

var _provinces: ProvinceIndex
var _countries: Array


func before_all() -> void:
	_provinces = ProvinceIndex.load_from(MapView.PROVINCES_PATH)
	_countries = JSON.parse_string(FileAccess.get_file_as_string(MapView.COUNTRIES_PATH))


func _view() -> MapView:
	return add_child_autofree(load("res://view/map_view.tscn").instantiate())


func test_every_name_has_a_place_and_is_not_upside_down() -> void:
	var labels: Array = _provinces.ids().map(func(id: int) -> Dictionary: return _provinces.get_province(id)["label"])
	labels.append_array(_countries.map(func(country: Dictionary) -> Dictionary: return country["label"]))
	assert_eq(labels.size(), _provinces.ids().size() + _countries.size())
	assert_true(labels.all(func(l: Dictionary) -> bool: return absf(l["angle"]) < 90.0 and l["size"] >= 10.0))


func test_letters_as_wide_as_the_game_draws_them_stay_in_their_province() -> void:
	var ids: Image = _view().get_node("Map").texture.get_image()
	var outside: Array[String] = []
	for id: int in _provinces.ids():
		var province: Dictionary = _provinces.get_province(id)
		var label: Dictionary = province["label"]
		if label["size"] <= 10.0:
			continue  # too small a province for the smallest size
		var font_size: int = int(label["size"])
		var width: float = MapLabels.FONT.get_string_size(province["name"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var at := Vector2(label["at"][0], label["at"][1])
		var along: Vector2 = Vector2.RIGHT.rotated(deg_to_rad(label["angle"]))
		for point: Vector2 in [at, at + along * width, at + along.orthogonal() * font_size * 0.6, at + along * width + along.orthogonal() * font_size * 0.6]:
			var pixel: Color = ids.get_pixelv(Vector2i(point))
			if pixel.r8 + pixel.g8 * 256 != id:
				outside.append(province["name"])
				break
	assert_eq(outside, [] as Array[String])


func test_the_font_stays_sharp_and_has_every_letter() -> void:
	assert_true(MapLabels.FONT.multichannel_signed_distance_field)
	for id: int in _provinces.ids():
		for letter: String in _provinces.get_province(id)["name"]:
			assert_true(MapLabels.FONT.has_char(letter.unicode_at(0)), letter)


func test_panning_and_zooming_do_not_draw_the_names_again() -> void:
	var view: MapView = _view()
	var camera: MapCamera = view.get_node("Camera")
	await wait_process_frames(3)
	watch_signals(view.get_node("Labels"))
	watch_signals(view.get_node("Ui/Units"))
	for i: int in 5:
		camera.focus(Vector2(1800 + i * 40, 1700), 0.5 + i * 0.3)
		await wait_process_frames(1)
	assert_signal_emitted(view.get_node("Ui/Units"), "draw")
	assert_signal_not_emitted(view.get_node("Labels"), "draw")


func test_the_smallest_names_show_at_the_largest_zoom_on_any_screen() -> void:
	for dpi: int in [72, 160, 280, 480, 640]:
		assert_gte(10.0 * MapCamera.MAX_ZOOM / MapLabels.text_scale(dpi, 10.0), MapLabels.PROVINCE_SIZES.y - 0.001)
	assert_eq(MapLabels.text_scale(160, 10.0), 1.0)


## The sizes that the shader gets, as it reads them from the 8-bit colour channel: of the countries or the provinces.
func _sent_sizes(countries: bool) -> Dictionary[int, bool]:
	var labels: MapLabels = _view().get_node("Labels")
	var sent: Dictionary[int, bool] = {}
	for colour: Color in labels.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]:
		if (colour.g > 0.5) == countries:
			sent[roundi(colour.r * MapLabels.MAX_SIZE)] = true
	return sent


func test_large_country_names_show_on_every_screen_when_zoomed_out() -> void:
	var map: Vector2 = _view().get_node("Map").texture.get_size()
	var large: Array = _sent_sizes(true).keys().filter(func(size: int) -> bool: return size > 51)
	assert_eq(large.size(), _countries.filter(func(c: Dictionary) -> bool: return c["label"]["size"] > 51).size(), "each its own size")
	large.sort()
	for screen: Array in [[1280, 728, 160], [1920, 1200, 320], [1280, 800, 213], [1024, 600, 160], [2560, 1600, 320]]:
		var zoom: float = MapCamera.min_zoom(Vector2(screen[0], screen[1]), map) / MapLabels.text_scale(screen[2], 10.0)
		assert_gt(large[-5] * zoom, MapLabels.COUNTRY_SIZES.y, "Poland, Italy, France, Germany and Spain at %s" % [screen])


func test_the_shader_gets_every_province_name_at_its_own_size() -> void:
	var sent: Dictionary[int, bool] = _sent_sizes(false)
	var sizes: Dictionary[int, bool] = {}
	for id: int in _provinces.ids():
		sizes[int(_provinces.get_province(id)["label"]["size"])] = true
	var expected: Array = sizes.keys()
	var got: Array = sent.keys()
	expected.sort()
	got.sort()
	assert_eq(got, expected)
