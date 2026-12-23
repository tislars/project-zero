extends GutTest

const PROVINCE_NAME := "Drenthe"
var _province: int
var _label_point: Vector2



func before_each() -> void:
	SaveFile.path = "user://test_autosave.json"
	SaveFile.remove()
	FrontPage.settings_path = "user://test_settings.cfg"
	DirAccess.remove_absolute(FrontPage.settings_path)
	MapView.resume = false


func after_each() -> void:
	SaveFile.remove()

func before_all() -> void:
	var index := ProvinceIndex.load_from("res://data/provinces.json")
	for id: int in index.ids():
		if index.get_province(id)["name"] == PROVINCE_NAME:
			_province = id
			var centroid: Array = index.get_province(id)["centroid"]
			_label_point = Vector2(centroid[0], centroid[1])



func test_the_test_province_exists() -> void:
	assert_ne(_province, 0, "%s is not in provinces.json; pick another province" % PROVINCE_NAME)


func _view(scenario: String = "") -> MapView:
	var view: MapView = load("res://view/map_view.tscn").instantiate()
	view.scenario = scenario
	return add_child_autofree(view)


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
	assert_eq(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, PROVINCE_NAME + "\nNLD")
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


func test_the_border_wash_is_drawn_again_only_when_land_changes_owner() -> void:
	var view: MapView = _view()
	var last: SubViewport = view.get_node("Borders").get_child(0)
	last.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.state.set_controller(_province, "DEU")
	assert_eq(last.render_target_update_mode, SubViewport.UPDATE_DISABLED, "occupied land keeps its border")
	view.state.set_owner(_province, "DEU")
	assert_eq(last.render_target_update_mode, SubViewport.UPDATE_ONCE)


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
	assert_eq(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, PROVINCE_NAME + "\nNLD (held by DEU)")


func test_debug_panel_hides_without_a_selection() -> void:
	assert_false(_view().get_node("Ui/DebugPanel").visible)


func _number(view: MapView, tag: String) -> int:
	var countries: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json"))
	return countries.map(func(c: Dictionary) -> String: return c["tag"]).find(tag) + 1


func test_starts_paused_and_the_hud_speeds_up_time() -> void:
	var view: MapView = _view()
	var clock: GameClock = view.get_node("Clock")
	var date: Button = view.get_node("Ui/Hud/Bar/Date")
	assert_eq(clock.speed, 0)
	assert_eq(date.text, "1 Sep 1939, 00:00\nDry until 1 Oct")
	view.get_node("Ui/Hud/Bar/X5").pressed.emit()
	assert_eq(clock.speed, 5)
	clock._process(1.0)
	assert_eq(date.text, "1 Sep 1939, 02:00\nDry until 1 Oct")
	view.get_node("Ui/Hud/Bar/Pause").pressed.emit()
	clock._process(1.0)
	assert_eq(date.text, "1 Sep 1939, 02:00\nDry until 1 Oct")


func test_taps_on_the_hud_stay_off_the_map() -> void:
	var view: MapView = _view()
	assert_eq(view.get_node("Ui/Hud").mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(view.get_node("Ui/Hud/Bar/X1").mouse_filter, Control.MOUSE_FILTER_STOP)


func test_spawn_button_puts_a_division_in_the_selected_province() -> void:
	var view: MapView = _view()
	var id: int = _province
	view._selected = id
	view.get_node("Ui/DebugPanel/Country").select(0)
	view.get_node("Ui/DebugPanel/Spawn").pressed.emit()
	assert_eq(view.state.units.size(), 1)
	assert_eq(view.state.units[1]["province"], id)


func _city(view: MapView, name: String) -> int:
	for id: int in view._provinces.ids():
		var city: Variant = view._provinces.get_province(id)["city"]
		if city is Dictionary and city["name"] == name:
			return id
	return 0


func _province_point(view: MapView, id: int) -> Vector2:
	return _screen_point(view, MapUnits.map_point(view._provinces.get_province(id)))


func _counter_point(view: MapView) -> Vector2:
	var units: MapUnits = view.get_node("Ui/Units")
	var camera: MapCamera = view.get_node("Camera")
	return units.layout(camera.position, camera.zoom.x, units.size, 0.0)[0]["rect"].get_center()


func _view_with_division(city: String) -> MapView:
	var view: MapView = _view()
	var camera: MapCamera = view.get_node("Camera")
	camera._apply(Vector2(1800, 1420), 0.8)
	SpawnUnitCommand.new("NLD", _city(view, city)).apply(view.state)
	DeclareWarCommand.new("NLD", "BEL").apply(view.state)
	DeclareWarCommand.new("NLD", "FRA").apply(view.state)
	return view


func test_tapping_a_counter_selects_the_unit_over_the_province() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	var units: MapUnits = view.get_node("Ui/Units")
	view._on_tapped(_counter_point(view))
	assert_eq(units.selected_units, [1] as Array[int])
	assert_eq(view._selected, 0, "the province under the counter stays unselected")
	assert_eq(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "Infantry (NLD), 100% strength\nin Amsterdam")
	view._on_tapped(_counter_point(view))
	assert_eq(units.selected_units, [] as Array[int], "a second tap deselects")


func test_with_a_unit_selected_a_tap_on_a_province_orders_the_move() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	var units: MapUnits = view.get_node("Ui/Units")
	var paris: int = _city(view, "Paris")
	view._on_tapped(_counter_point(view))
	view._on_tapped(_province_point(view, paris))
	assert_eq(view.state.units[1]["route"].back(), paris)
	assert_eq(units.selected_units, [1] as Array[int], "the unit stays selected")
	var days: int = ceili(view.state.eta_hours(1) / 24.0)
	assert_eq(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "Infantry (NLD), 100%% strength\nto Paris in %d days" % days)


func test_a_province_without_a_route_shows_no_route() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	view._on_tapped(_counter_point(view))
	view._on_tapped(_province_point(view, _city(view, "Dublin")))
	assert_eq(view.state.units[1]["route"], [])
	assert_true(view.get_node("Ui/Toast").visible)
	assert_eq(view.get_node("Ui/Toast").text, "No route")


func test_route_line_starts_at_the_unit_and_shrinks_as_it_walks() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	var units: MapUnits = view.get_node("Ui/Units")
	var paris: int = _city(view, "Paris")
	MoveUnitCommand.new(1, paris).apply(view.state)
	var points: PackedVector2Array = units.route_points(1, 0.0)
	assert_eq(points[0], MapUnits.map_point(view._provinces.get_province(_city(view, "Amsterdam"))))
	assert_eq(points[points.size() - 1], MapUnits.map_point(view._provinces.get_province(paris)))
	assert_eq(points.size(), view.state.units[1]["route"].size() + 1)
	for i: int in 48:
		view.state.tick()
	var later: PackedVector2Array = units.route_points(1, 0.0)
	assert_lt(later.size(), points.size(), "provinces passed drop off the line")
	assert_eq(units.route_points(1, 0.0)[0], units.unit_point(1, 0.0), "it starts where the counter is")


func test_a_new_game_starts_from_the_1939_scenario() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	assert_true(view.state.at_war("DEU", "POL"))
	assert_gt(view.state.units.size(), 40)


func test_debug_war_button_declares_war_on_the_selected_owner() -> void:
	var view: MapView = _view()
	view._selected = _province
	var country: OptionButton = view.get_node("Ui/DebugPanel/Country")
	country.select(view._tags.find("DEU"))
	view.get_node("Ui/DebugPanel/War").pressed.emit()
	assert_true(view.state.at_war("DEU", "NLD"))
	assert_string_contains(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "at war with DEU")


func test_a_new_game_asks_for_a_country_and_a_blank_map_does_not() -> void:
	assert_false(_view().get_node("Ui/StartScreen").visible)
	var view: MapView = _view(Scenario.PATH_1939)
	assert_true(view.get_node("Ui/StartScreen").visible)
	assert_eq(view.get_node("Ui/StartScreen/Panel/Box/List").get_child_count(), view._tags.size())


func test_picking_a_country_makes_it_the_player_and_opens_on_its_capital() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view.get_node("Ui/StartScreen").picked.emit("DEU")
	assert_eq(view.state.player, "DEU")
	assert_false(view.get_node("Ui/StartScreen").visible)
	var camera: MapCamera = view.get_node("Camera")
	var berlin: Vector2 = MapUnits.map_point(view._provinces.get_province(view._capitals["DEU"]))
	assert_lt(camera.position.distance_to(berlin), 1.0)
	assert_eq(view.get_node("Clock").speed, 0, "starts paused")


func test_a_foreign_unit_shows_its_owner_but_takes_no_orders() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	view.state.fog = false
	view.state.player = "DEU"
	var units: MapUnits = view.get_node("Ui/Units")
	view._on_tapped(_counter_point(view))
	assert_eq(units.selected_units, [] as Array[int])
	assert_eq(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "Infantry (NLD), 100% strength\nin Amsterdam")
	view._on_tapped(_province_point(view, _city(view, "Paris")))
	assert_eq(view.state.units[1]["route"], [], "no order")


func test_your_own_unit_is_selectable() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	view.state.player = "NLD"
	view._on_tapped(_counter_point(view))
	assert_eq(view.get_node("Ui/Units").selected_units, [1] as Array[int])


func test_declare_war_button_on_a_foreign_province() -> void:
	var view: MapView = _view()
	view.state.player = "DEU"
	var button: Button = view.get_node("Ui/ProvincePanel/Box/DeclareWar")
	view._on_tapped(_screen_point(view, _label_point + Vector2(0.5, 0.5)))
	assert_true(button.visible, "Drenthe is Dutch and at peace")
	button.pressed.emit()
	assert_true(view.state.at_war("DEU", "NLD"))
	assert_false(button.visible, "already at war")
	view.state.player = "NLD"
	view._show_selected()
	assert_false(button.visible, "not on your own ground")


func test_with_your_unit_selected_a_tap_on_an_enemy_counter_marches_on_its_province() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	view.state.fog = false
	view.state.player = "NLD"
	var antwerp: int = _city(view, "Antwerp")
	SpawnUnitCommand.new("BEL", antwerp).apply(view.state)
	view._on_tapped(_counter_point(view))
	var units: MapUnits = view.get_node("Ui/Units")
	var camera: MapCamera = view.get_node("Camera")
	camera.focus(MapUnits.map_point(view._provinces.get_province(antwerp)), 0.8)
	var enemy: Dictionary = units.layout(camera.position, camera.zoom.x, units.size, 0.0).filter(func(c: Dictionary) -> bool: return c["owner"] == "BEL")[0]
	view._on_tapped(enemy["rect"].get_center())
	assert_eq(view.state.units[1]["route"].back(), antwerp)
	assert_eq(units.selected_units, [1] as Array[int], "your division stays selected")


func test_an_inspected_unit_stays_up_to_date() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	view.state.fog = false
	view.state.player = "DEU"
	view._on_tapped(_counter_point(view))
	MoveUnitCommand.new(1, _city(view, "Paris")).apply(view.state)
	assert_string_contains(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "to Paris in")


func test_the_panel_shows_strength_and_the_battle() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	var antwerp: int = _city(view, "Antwerp")
	SpawnUnitCommand.new("BEL", antwerp).apply(view.state)
	MoveUnitCommand.new(1, antwerp).apply(view.state)
	for i: int in 24 * 10:
		view.state.tick()
		if view.state.in_battle(1):
			break
	view.state.tick()
	view._units.selected_units = [1] as Array[int]
	view._show_selected()
	var text: String = view.get_node("Ui/ProvincePanel/Box/ProvinceName").text
	assert_true(text.begins_with("Infantry (NLD), "), text)
	assert_string_ends_with(text, "in battle at Antwerp")
	assert_false(text.contains("100%"), "it has taken losses")


func test_a_capitulation_shows_a_message() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	for id: int in view._provinces.ids():
		if view.state.owner_of(id) == "NLD":
			view.state.set_controller(id, "BEL")
	assert_eq(view.get_node("Ui/Toast").text, "Netherlands capitulates")
	assert_true(view.get_node("Ui/Toast").visible)


func test_a_destroyed_counter_fades_out() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	await wait_frames(2)
	view.state.units.erase(1)
	view.state.events.emit([{"type": "unit_destroyed", "unit": 1}] as Array[Dictionary])
	assert_true(view._units._fading.has(1))
	await wait_seconds(MapUnits.FADE_SECONDS + 0.2)
	assert_false(view._units._fading.has(1))


func test_the_resource_bar_shows_the_players_stock_and_income() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	var bar: ResourceBar = view.get_node("Ui/ResourceBar")
	assert_false(bar.visible, "no country chosen yet")
	view._on_country_picked("DEU")
	assert_true(bar.visible)
	var income: Dictionary = view.state.net_income("DEU")
	assert_eq(income["manpower"], view.state.daily_income("DEU")["manpower"] - 14.0, "after upkeep")
	assert_eq(bar.get_node("Text").text, ResourceBar.format({"manpower": 200.0, "steel": 100.0, "oil": 70.0}, income, []))
	assert_string_starts_with(bar.get_node("Text").text, "Manpower 200 (+")
	for i: int in 24:
		view.state.tick()
	assert_string_starts_with(bar.get_node("Text").text, "Manpower %d (+" % floori(view.state.stockpile("DEU")["manpower"]))
	assert_almost_eq(view.state.stockpile("DEU")["manpower"], 200.0 + income["manpower"], 2.0, "weakened divisions cost less")


func test_resource_bar_format() -> void:
	assert_eq(ResourceBar.format({"manpower": 54.9, "steel": 9.0, "oil": 5.0}, {"manpower": 53.6, "steel": 9.0, "oil": 5.0}, []), "Manpower 54 (+54)    Steel 9 (+9)    Oil 5 (+5)")
	assert_eq(ResourceBar.format({"manpower": 54.9, "steel": 90.0, "oil": 5.0}, {"manpower": -3.4, "steel": 9.0, "oil": 0.0}, ["steel"]), "Manpower 54 (-3)    Steel 90 (full)    Oil 5 (+0)")


func test_the_resource_bar_says_when_a_stock_is_full() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("NLD")
	view.state.stockpiles["NLD"]["steel"] = 150.0
	view.state.tick()
	view.get_node("Ui/ResourceBar").refresh()
	assert_string_contains(view.get_node("Ui/ResourceBar/Text").text, "Steel 150 (full)")


func test_the_player_is_told_that_manpower_runs_out() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("NLD")
	view._clock.speed = 0
	for i: int in 10:
		view.state.add_unit("NLD", _city(view, "Amsterdam"))
	view.state.stockpiles["NLD"]["manpower"] = 24.0
	view.state.hour = 23
	view.state.tick()
	var low := "Manpower runs out in 6 days: you have 12 divisions and can keep 8"
	assert_eq(view._toast.text, low)
	view.state.stockpiles["NLD"]["manpower"] = 1.0
	view.state.hour = 47
	view.state.tick()
	var out := "No manpower left, so your army weakens: 12 divisions, and you can keep 8"
	assert_eq(view._toast.text, out)
	assert_eq(view.state.news.map(view._news_text), [low, out])
	assert_eq(view.state.news.map(view._news_place), [_city(view, "Amsterdam"), _city(view, "Amsterdam")])


func _germany_at(city: String) -> MapView:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	view._on_tapped(_province_point(view, _city(view, city)))
	return view


func test_tapping_your_factory_opens_the_build_panel() -> void:
	var view: MapView = _germany_at("Essen")
	var build: Control = view.get_node("Ui/BuildPanel")
	assert_true(build.visible)
	assert_eq(view.get_node("Ui/BuildPanel/Box/Queue").text, "Factory: idle")
	assert_eq(view.get_node("Ui/BuildPanel/Box/Keeps").text, "You have 14 divisions and can keep 56")
	assert_eq(view._build_buttons["armour"].text, "Armour, 6 days\n15 manpower, 45 steel, 30 oil\nBreaks through open ground")
	assert_false(view._build_buttons["armour"].disabled)


func test_the_build_button_queues_and_pays() -> void:
	var view: MapView = _germany_at("Essen")
	view._build_buttons["armour"].pressed.emit()
	view._build_buttons["infantry"].pressed.emit()
	assert_eq(view.state.stockpile("DEU")["steel"], 40.0)
	assert_eq(view.get_node("Ui/BuildPanel/Box/Queue").text, "Building Armour, 6 days left, then Infantry")
	assert_eq(view.get_node("Ui/BuildPanel/Box/Keeps").text, "You have 14 divisions, 2 on order, and can keep 56")


func test_the_build_button_is_greyed_out_when_you_cannot_afford_it() -> void:
	var view: MapView = _germany_at("Essen")
	view.state.stockpiles["DEU"]["oil"] = 5.0
	view._show_selected()
	assert_true(view._build_buttons["armour"].disabled)
	assert_false(view._build_buttons["infantry"].disabled)


func test_every_type_has_a_build_button_in_two_columns() -> void:
	var view: MapView = _germany_at("Essen")
	assert_eq(view._build_buttons.keys(), view.state.unit_types.keys())
	assert_eq(view._build_buttons["anti_tank"].text, "Anti-tank, 3 days\n20 manpower, 20 steel\nStops tanks, weak in attack")
	assert_eq(view._build_buttons["motorised"].text, "Motorised, 4 days\n30 manpower, 20 steel, 10 oil\nInfantry that gets there first")
	view._build_buttons["anti_tank"].pressed.emit()
	await wait_process_frames(2)
	assert_eq(view._queue.text, "Building Anti-tank, 3 days left")
	assert_eq((view._build_list as GridContainer).columns, 2)
	for button: Button in view._build_buttons.values():
		assert_gte(button.size.y, 104.0, "48 dp on the tablet")
	assert_lte(view._panel.get_global_rect().end.y, 776.0, "on the screen at 1280x800")
	assert_lte(view._panel.get_global_rect().end.x, 1280.0 - 24.0)


func test_the_panels_name_the_new_types() -> void:
	var view: MapView = _view_with_battle()
	view.state.units[1]["type"] = "anti_tank"
	view._show_battle()
	view._battle.open(_city(view, "Antwerp"), Odds.at(view.state, _city(view, "Antwerp"), "NLD"), "NLD")
	assert_string_contains(view._battle._attackers.text, "1 anti-tank, ")
	assert_string_contains(view._battle._why.text, "towed guns -")
	view._pick([1, 3])
	view._show_selected()
	assert_string_ends_with(view._name.text, "1 anti-tank, 1 infantry")
	assert_string_starts_with(view._stack_buttons[1].text, "Anti-tank, ")


func test_no_build_panel_on_a_foreign_or_non_factory_province() -> void:
	var view: MapView = _germany_at("Paris")
	assert_false(view.get_node("Ui/BuildPanel").visible)


func test_picking_a_country_hands_the_others_to_the_ai() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	assert_false(view.state.ai_enabled)
	view._on_country_picked("DEU")
	assert_true(view.state.ai_enabled)


func test_the_game_saves_itself_at_midnight() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	for i: int in 24:
		view.state.tick()
	assert_eq(SaveFile.peek(), {}, "no save before a country is picked")
	view._on_country_picked("DEU")
	for i: int in 24:
		view.state.tick()
	assert_eq(int(SaveFile.peek()["hour"]), 48)


func test_the_start_screen_offers_continue_with_a_save() -> void:
	assert_false(_view(Scenario.PATH_1939).get_node("Ui/StartScreen/Panel/Box/Continue").visible, "no save")
	var first: MapView = _view(Scenario.PATH_1939)
	first._on_country_picked("DEU")
	for i: int in 72:
		first.state.tick()
	var view: MapView = _view(Scenario.PATH_1939)
	var resume: Button = view.get_node("Ui/StartScreen/Panel/Box/Continue")
	assert_true(resume.visible)
	assert_eq(resume.text, "Continue: Germany, 4 Sep 1939")
	var restarted := [false]
	view.restart = func() -> void: restarted[0] = true
	resume.pressed.emit()
	assert_true(MapView.resume)
	assert_true(restarted[0])


func test_continue_picks_up_the_saved_game() -> void:
	var first: MapView = _view(Scenario.PATH_1939)
	first._on_country_picked("DEU")
	for i: int in 48:
		first.state.tick()
	MapView.resume = true
	var view: MapView = _view(Scenario.PATH_1939)
	assert_false(MapView.resume, "used once")
	assert_eq(view.state.hour, 48)
	assert_eq(view.state.to_json(), first.state.to_json(), "exactly the game that was saved")
	assert_false(view.get_node("Ui/StartScreen").visible)
	assert_eq(view.get_node("Clock").speed, 0, "paused")
	assert_true(view.get_node("Ui/ResourceBar").visible)


func _netherlands_falls(view: MapView) -> void:
	for id: int in view._provinces.ids():
		if view.state.owner_of(id) == "NLD":
			view.state.set_controller(id, "DEU")


func test_victory_shows_the_end_screen_and_drops_the_save() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	for tag: String in ["POL", "GBR", "FRA"]:
		view.state._wars.erase(GameState._war_key("DEU", tag))
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	SaveFile.write(view.state)
	view.get_node("Clock").speed = 3
	_netherlands_falls(view)
	var screen: EndScreen = view.get_node("Ui/EndScreen")
	assert_true(screen.visible)
	assert_eq(screen.get_node("Panel/Box/Title").text, "Victory")
	assert_eq(screen.get_node("Panel/Box/Detail").text, "Germany defeated Netherlands by 1 Sep 1939.")
	assert_true(screen.get_node("Panel/Box/KeepPlaying").visible)
	assert_eq(view.get_node("Clock").speed, 0)
	assert_eq(SaveFile.peek(), {})
	screen.get_node("Panel/Box/KeepPlaying").pressed.emit()
	assert_false(screen.visible)


func test_defeat_offers_only_a_new_game() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("NLD")
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	var restarted := [false]
	view.restart = func() -> void: restarted[0] = true
	_netherlands_falls(view)
	var screen: EndScreen = view.get_node("Ui/EndScreen")
	assert_eq(screen.get_node("Panel/Box/Title").text, "Defeat")
	assert_eq(screen.get_node("Panel/Box/Detail").text, "Netherlands capitulated on 1 Sep 1939.")
	assert_false(screen.get_node("Panel/Box/KeepPlaying").visible)
	screen.get_node("Panel/Box/NewGame").pressed.emit()
	assert_true(restarted[0])
	assert_false(MapView.resume)


func test_leaving_the_app_on_the_end_screen_does_not_save_the_finished_game() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("NLD")
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	view.restart = func() -> void: pass
	_netherlands_falls(view)
	view._notification(MainLoop.NOTIFICATION_APPLICATION_PAUSED)
	assert_eq(SaveFile.peek(), {})
	view._on_country_picked("DEU")
	view.get_node("Ui/EndScreen").visible = false
	view._notification(MainLoop.NOTIFICATION_APPLICATION_PAUSED)
	assert_false(SaveFile.peek().is_empty(), "after Keep playing, leaving the app saves again")


func test_the_province_panel_names_the_terrain_and_its_effect() -> void:
	var view: MapView = _view()
	view._selected = _province
	view._show_selected()
	var terrain: Label = view.get_node("Ui/ProvincePanel/Box/Terrain")
	assert_true(terrain.visible)
	assert_eq(terrain.text, "Plains")
	view.state.player = "NLD"
	view.state.add_unit("NLD", _province, "anti_tank")
	view.state.add_unit("NLD", _province, "motorised")
	view.state.add_unit("BEL", _province, "armour")
	view._show_selected()
	assert_eq(terrain.text, "Plains\nAnti-tank: attack 40%, speed 100%", "the guns don't assault, wherever they are")
	view._provinces.get_province(_province)["terrain"] = "forest"
	view._show_selected()
	assert_eq(terrain.text, "Forest\nMotorised: attack 80%, speed 50%\nAnti-tank: attack 32%, speed 80%", "only the types you have")
	view._selected = 0
	view._units.selected_units = [1] as Array[int]
	view._show_selected()
	assert_false(terrain.visible, "a division's panel shows no terrain")


## Three Dutch divisions in Amsterdam, selected with one tap.
func _view_with_stack() -> MapView:
	var view: MapView = _view_with_division("Amsterdam")
	view.state.player = "NLD"
	for unit_type: String in ["infantry", "armour"]:
		SpawnUnitCommand.new("NLD", _city(view, "Amsterdam"), unit_type).apply(view.state)
	view._on_tapped(_counter_point(view))
	return view


func test_tapping_a_stack_selects_it_and_lists_its_divisions() -> void:
	var view: MapView = _view_with_stack()
	assert_eq(view._units.selected_units, [1, 2, 3] as Array[int])
	assert_true(view.get_node("Ui/ProvincePanel/Box/Stack").visible)
	assert_eq(view._stack_buttons[3].text, "Armour, 100%")
	assert_true(view._stack_buttons.values().all(func(b: Button) -> bool: return b.button_pressed and b.custom_minimum_size.y >= 64.0))
	assert_eq(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "3 divisions (NLD), 100% strength\n2 infantry, 1 armour")


func test_picking_one_division_from_the_list() -> void:
	var view: MapView = _view_with_stack()
	var all: Button = view.get_node("Ui/ProvincePanel/Box/Stack/All")
	all.button_pressed = false
	assert_eq(view._units.selected_units, [] as Array[int])
	assert_eq(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "No division picked")
	view._stack_buttons[2].button_pressed = true
	assert_eq(view._units.selected_units, [2] as Array[int])
	view._on_tapped(_province_point(view, _city(view, "Paris")))
	assert_eq(view.state.units[2]["route"].back(), _city(view, "Paris"))
	assert_eq(view.state.units[1]["route"], [], "not picked, so it stays")
	all.button_pressed = true
	assert_eq(view._units.selected_units.size(), 3)


func test_one_tap_orders_the_whole_selection() -> void:
	var view: MapView = _view_with_stack()
	var paris: int = _city(view, "Paris")
	view._on_tapped(_province_point(view, paris))
	for id: int in [1, 2, 3]:
		assert_eq(view.state.units[id]["route"].back(), paris)
	assert_eq(view._units.selected_units.size(), 3, "still selected")


func test_divisions_without_a_route_stay_put_and_a_message_says_so() -> void:
	var view: MapView = _view_with_stack()
	var dublin: int = _city(view, "Dublin")
	view.state.units[3]["province"] = dublin
	view.state.set_controller(dublin, "NLD")
	view._order_selected(dublin)
	assert_eq(view.get_node("Ui/Toast").text, "2 of 3 divisions have no route")
	assert_eq(view.state.units[1]["route"], [])


func test_a_tap_on_your_own_other_counter_sends_the_selection_there() -> void:
	var view: MapView = _view_with_stack()
	var arnhem: int = _city(view, "Arnhem")
	SpawnUnitCommand.new("NLD", arnhem).apply(view.state)
	var camera: MapCamera = view.get_node("Camera")
	camera.focus(MapUnits.map_point(view._provinces.get_province(arnhem)), 0.8)
	var there: Dictionary = view._units.layout(camera.position, camera.zoom.x, view._units.size, 0.0).filter(func(c: Dictionary) -> bool: return c["units"] == [4])[0]
	view._on_tapped(there["rect"].get_center())
	assert_eq(view.state.units[1]["route"].back(), arnhem)
	assert_eq(view._units.selected_units, [1, 2, 3] as Array[int])


func test_a_destroyed_division_drops_out_of_the_selection() -> void:
	var view: MapView = _view_with_stack()
	view.state._damage(2, 200.0)
	assert_eq(view._units.selected_units, [1, 3] as Array[int])
	assert_eq(view._stack_buttons.keys(), [1, 3])
	view.state._damage(1, 200.0)
	assert_eq(view._units.selected_units, [3] as Array[int])
	assert_string_starts_with(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "Armour (NLD)")


func test_a_tap_on_the_sea_clears_the_selection() -> void:
	var view: MapView = _view_with_stack()
	view._on_tapped(_screen_point(view, Vector2(1300, 1000)))
	assert_eq(view.province_at(_screen_point(view, Vector2(1300, 1000))), 0, "sea")
	assert_eq(view._units.selected_units, [] as Array[int])
	assert_false(view.get_node("Ui/ProvincePanel").visible)


func test_a_group_on_the_march_stays_one_counter() -> void:
	var view: MapView = _view_with_stack()
	view._on_tapped(_province_point(view, _city(view, "Paris")))
	var camera: MapCamera = view.get_node("Camera")
	assert_eq(view._units.layout(camera.position, camera.zoom.x, view._units.size, 0.0).size(), 1, "ordered, but not on the way yet")
	for i: int in 6:
		view.state.tick()
	var groups: Array = view._units.layout(camera.position, camera.zoom.x, view._units.size, 0.0).map(func(c: Dictionary) -> Array: return c["units"])
	assert_eq(groups, [[1, 2], [3]], "the armour is faster and pulls ahead")


## Presses the item with this text in the army menu, as a tap would.
func _choose_army(view: MapView, text: String) -> void:
	var menu: MenuButton = view.get_node("Ui/ProvincePanel/Box/Army")
	assert_true(menu.visible)
	menu.about_to_popup.emit()
	var items: Array = range(menu.get_popup().item_count).map(menu.get_popup().get_item_text)
	assert_has(items, text)
	menu.get_popup().index_pressed.emit(items.find(text))


func test_the_selected_divisions_form_an_army_that_shows_in_the_bar() -> void:
	var view: MapView = _view_with_stack()
	var bar: ArmyBar = view.get_node("Ui/ArmyBar")
	assert_false(bar.visible)
	_choose_army(view, "New army")
	assert_eq(view.state.armies[1]["units"], [1, 2, 3])
	assert_true(bar.visible)
	assert_eq(bar._buttons[1].text, "1st Army (3)")
	assert_true(bar._buttons[1].button_pressed, "it is selected")
	assert_gte(bar._buttons[1].custom_minimum_size.y, 64.0)
	assert_string_starts_with(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "1st Army\n3 divisions")


func test_an_army_is_selected_from_the_bar_and_marches_with_one_tap() -> void:
	var view: MapView = _view_with_stack()
	_choose_army(view, "New army")
	var bar: ArmyBar = view.get_node("Ui/ArmyBar")
	bar._buttons[1].pressed.emit()
	assert_eq(view._units.selected_units, [] as Array[int], "a tap on the selected army lets go of it")
	view.state.units[3]["province"] = _city(view, "Arnhem")
	bar._buttons[1].pressed.emit()
	assert_eq(view._units.selected_units, [1, 2, 3] as Array[int], "wherever its divisions are")
	view._on_tapped(_province_point(view, _city(view, "Paris")))
	for id: int in [1, 2, 3]:
		assert_eq(view.state.units[id]["route"].back(), _city(view, "Paris"))


func test_divisions_join_and_leave_an_army() -> void:
	var view: MapView = _view_with_stack()
	_choose_army(view, "New army")
	view._units.selected_units = [3] as Array[int]
	view._show_selected()
	_choose_army(view, "Leave army")
	assert_eq(view.state.armies[1]["units"], [1, 2])
	_choose_army(view, "Join 1st Army")
	assert_eq(view.state.armies[1]["units"], [1, 2, 3])


func test_the_bar_shows_only_your_armies() -> void:
	var view: MapView = _view_with_stack()
	SpawnUnitCommand.new("BEL", _city(view, "Antwerp")).apply(view.state)
	AssignArmyCommand.new("BEL", [4]).apply(view.state)
	assert_false(view.get_node("Ui/ArmyBar").visible)


## The Dutch stack as an army, selected, with its front chosen by a tap on Antwerp.
func _view_with_front() -> MapView:
	var view: MapView = _view_with_stack()
	_choose_army(view, "New army")
	var button: Button = view.get_node("Ui/ProvincePanel/Box/FrontRow/Front")
	assert_true(button.visible)
	assert_eq(button.text, "Front line")
	button.button_pressed = true
	var camera: MapCamera = view.get_node("Camera")
	camera.focus(MapUnits.map_point(view._provinces.get_province(_city(view, "Antwerp"))), 0.8)
	view._on_tapped(_province_point(view, _city(view, "Antwerp")))
	button.button_pressed = false
	return view


func test_a_front_is_given_with_a_button_and_a_tap_on_the_neighbour() -> void:
	var view: MapView = _view_with_front()
	var button: Button = view.get_node("Ui/ProvincePanel/Box/FrontRow/Front")
	assert_eq(view.state.armies[1]["front"], "BEL")
	assert_eq(button.text, "Front: Belgium")
	assert_eq(view._selected_army(), 1, "still selected")


func test_the_front_is_drawn_on_the_players_border_provinces() -> void:
	var view: MapView = _view_with_front()
	var brabant: int = _city(view, "Eindhoven")
	var texel: Color = view.province_lut.get_pixel(brabant, MapView.FRONT_ROW)
	assert_eq(texel.to_html(false), ArmyBar.colour(1).to_html(false))
	assert_almost_eq(texel.a, view._texel("BEL").a, 0.001)
	assert_eq(view.province_lut.get_pixel(_city(view, "Amsterdam"), MapView.FRONT_ROW).a, 0.0, "not on the border")
	view._end_front.pressed.emit()
	assert_eq(view.state.armies[1]["front"], "")
	assert_false(view._end_front.visible, "nothing left to end")
	assert_eq(view.province_lut.get_pixel(brabant, MapView.FRONT_ROW).a, 0.0)


func test_a_front_across_the_sea_is_a_line_over_the_crossing_until_the_far_side_changes_hands() -> void:
	var view: MapView = _view()
	view.state.player = "GBR"
	var kent: int = _city(view, "Dover")
	var calais: int = _city(view, "Calais")
	AssignArmyCommand.new("GBR", [view.state.add_unit("GBR", kent)]).apply(view.state)
	SetFrontCommand.new("GBR", 1, "BEL").apply(view.state)
	assert_eq(view._units.sea_fronts, [] as Array[Dictionary])
	assert_true(SetFrontCommand.new("GBR", 1, "FRA").apply(view.state))
	assert_eq(view._units.sea_fronts.size(), 1)
	var front: Dictionary = view._units.sea_fronts[0]
	assert_eq(front["colour"].to_html(), ArmyBar.colour(1).to_html())
	assert_eq([front["from"], front["to"]], [kent, calais])
	assert_eq(ProvinceIndex.decode_id(view._ids.get_pixelv(front["at"])), 0, "over the water")
	for zoom: float in [0.3, 3.0]:
		view._camera.focus(front["at"], zoom)
		var line: PackedVector2Array = view._units.sea_front_line(front)
		assert_almost_eq((line[0] + line[1]) / 2.0, view._units._on_screen(front["at"]), Vector2.ONE * 0.1)
		assert_gt(line[0].distance_to(line[1]), 2.0 * MapUnits.COUNTER_SIZE.x * view._units.ui_scale, "shows past a counter")
	SetControllerCommand.new(calais, "BEL").apply(view.state)
	assert_eq(view._units.sea_fronts, [] as Array[Dictionary])


## A tap with a finger, through the whole input chain.
func _touch(at: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = at
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await wait_process_frames(2)


func test_taking_out_the_last_province_says_the_army_holds_the_whole_border() -> void:
	var view: MapView = _view_with_front()
	var brabant: int = _city(view, "Eindhoven")
	var holland: int = _city(view, "The Hague")
	for province: int in [brabant, holland, brabant]:
		view._choose_front(province)
		assert_false(view._toast.visible, "a part of the border is left")
	view._choose_front(holland)
	assert_eq(view.state.armies[1]["stretch"], [])
	assert_true(view._toast.visible)
	assert_eq(view._toast.text, "1st Army now holds the whole border")


func test_a_plan_that_stops_on_the_same_tap_keeps_its_message() -> void:
	var view: MapView = _view_with_front()
	var brabant: int = _city(view, "Eindhoven")
	var antwerp: int = _city(view, "Antwerp")
	DeclareWarCommand.new("NLD", "BEL").apply(view.state)
	view._choose_front(brabant)
	view.state.set_plan(1, [antwerp])
	view.state.run_plan(1, true)
	assert_true(view.state.armies[1]["attacking"])
	for i: int in 12:
		view.state.add_unit("BEL", antwerp)
	view._choose_front(brabant)
	assert_eq(view.state.armies[1]["stretch"], [])
	assert_false(view.state.armies[1]["attacking"])
	assert_eq(view._toast.text, "1st Army: too weak to take Antwerp, attack stopped")


func test_touches_choose_a_stretch_until_done_and_end_the_front() -> void:
	# A headless window is 100 pixels wide, which leaves the buttons outside.
	var window_size: Vector2i = get_window().size
	get_window().size = Vector2i(1280, 800)
	var view: MapView = _view_with_front()
	var brabant: int = _city(view, "Eindhoven")
	var holland: int = _city(view, "The Hague")
	var army: Dictionary = view.state.armies[1]
	watch_signals(view._camera)
	var press: Callable = func(button: Button) -> void: await _touch(button.get_global_rect().get_center())
	await wait_process_frames(2)
	await press.call(view._front)
	assert_true(view._choosing_front)
	assert_eq(view._front.text, "Done")
	assert_string_contains(view._front_hint.text, "Tap a country")
	await _touch(_province_point(view, brabant))
	assert_eq(army["stretch"], [brabant])
	await _touch(_province_point(view, holland))
	assert_eq(army["stretch"], [brabant, holland])
	await _touch(_province_point(view, brabant))
	assert_eq(army["stretch"], [holland], "a second tap takes it out")
	await _touch(_province_point(view, _city(view, "Antwerp")))
	assert_eq(army["stretch"], [], "the whole border")
	await _touch(_province_point(view, holland))
	await press.call(view._front)
	assert_false(view._choosing_front)
	assert_eq(view._front.text, "Front: Belgium")
	assert_eq(view._front_hint.text, "Holds 1 province of the border\nAttacks only with a plan")
	assert_eq(army["stretch"], [holland])
	assert_gte(view._end_front.size.y, 64.0)
	await press.call(view._end_front)
	assert_eq(army["front"], "")
	assert_eq(view._selected_army(), 1, "still selected")
	assert_signal_emit_count(view._camera, "tapped", 5, "the buttons' taps stay off the map")
	get_window().size = window_size


func test_a_tap_on_another_country_does_not_drop_an_attack_plan() -> void:
	var view: MapView = _view_with_front()
	var antwerp: int = _city(view, "Antwerp")
	SetPlanCommand.new(view.state.player, 1, [antwerp]).apply(view.state)
	view._front.button_pressed = true
	view._choose_front(_city(view, "Düsseldorf"))
	assert_eq([view.state.armies[1]["front"], view.state.armies[1]["plan"]], ["BEL", [antwerp]])


func test_an_own_province_picks_the_only_neighbour_there() -> void:
	var view: MapView = _view_with_front()
	view._end_front.pressed.emit()
	view._front.button_pressed = true
	_tap_city(view, "Amsterdam")
	assert_eq(view._toast.text, "%s isn't on a border" % view._provinces.get_province(_city(view, "Amsterdam"))["name"])
	_tap_city(view, "Arnhem")
	assert_string_ends_with(view._toast.text, "borders several countries, tap one of those first")
	assert_eq(view.state.armies[1]["front"], "")
	_tap_city(view, "Eindhoven")
	assert_eq(view.state.armies[1]["front"], "BEL")
	assert_eq(view.state.armies[1]["stretch"], [_city(view, "Eindhoven")])
	_tap_city(view, "Amsterdam")
	assert_string_ends_with(view._toast.text, "isn't on the border with Belgium")
	assert_true(view._choosing_front)


func test_each_stretch_shows_in_its_armys_colour_over_a_whole_front() -> void:
	var view: MapView = _view_with_front()
	var brabant: int = _city(view, "Eindhoven")
	var holland: int = _city(view, "The Hague")
	AssignArmyCommand.new("NLD", [view.state.add_unit("NLD", brabant)]).apply(view.state)
	SetFrontCommand.new("NLD", 1, "BEL", [brabant]).apply(view.state)
	SetFrontCommand.new("NLD", 2, "BEL").apply(view.state)
	var shown: Callable = func(p: int) -> String: return view.province_lut.get_pixel(p, MapView.FRONT_ROW).to_html(false)
	assert_eq([shown.call(brabant), shown.call(holland)], [1, 2].map(func(a: int) -> String: return ArmyBar.colour(a).to_html(false)))
	SetFrontCommand.new("NLD", 2, "BEL", [brabant]).apply(view.state)
	assert_eq(shown.call(brabant), ArmyBar.colour(1).to_html(false), "the selected army's shows")
	view._on_army_tapped(2)
	assert_eq(shown.call(brabant), ArmyBar.colour(2).to_html(false))


func test_a_message_says_when_a_stretch_is_gone() -> void:
	var view: MapView = _view_with_front()
	view.state.end_stretch(1)
	assert_eq(view._toast.text, "1st Army: its part of the border is gone, it now holds the whole border")


func test_a_country_without_a_border_is_refused_with_a_message() -> void:
	var view: MapView = _view_with_front()
	view._choosing_front = true
	view._choose_front(_city(view, "Madrid"))
	assert_eq(view.get_node("Ui/Toast").text, "No border with Spain")
	assert_eq(view.state.armies[1]["front"], "BEL")


func test_a_tap_on_the_panel_or_its_list_never_reaches_the_map() -> void:
	var view: MapView = _view_with_stack()
	assert_eq(view.get_node("Ui/ProvincePanel").mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(view._stack_scroll.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(view.get_node("Ui/ArmyBar").mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_eq(view._stack_scroll.scroll_deadzone, int(MapCamera.TAP_SLOP), "a finger that moves a little still taps")


## The Dutch army facing Belgium, with taps now adding targets.
func _view_with_planning() -> MapView:
	var view: MapView = _view_with_front()
	assert_true(view._plan.is_visible_in_tree())
	assert_false(view._attack.visible, "no plan yet")
	view._plan.button_pressed = true
	return view


func _tap_city(view: MapView, name: String) -> void:
	view._on_tapped(_province_point(view, _city(view, name)))


func test_taps_while_planning_add_targets_and_remove_the_last() -> void:
	var view: MapView = _view_with_planning()
	var routes: Array = view.state.units.values().map(func(u: Dictionary) -> Array: return u["route"].duplicate())
	var antwerp: int = _city(view, "Antwerp")
	var brussels: int = _city(view, "Brussels")
	_tap_city(view, "Antwerp")
	_tap_city(view, "Brussels")
	assert_eq(view.state.armies[1]["plan"], [antwerp, brussels])
	assert_eq(view._units.plan_origins(1)[1], antwerp, "the second arrow starts at the first target")
	assert_eq(view.state.controller_of(view._units.plan_origins(1)[0]), "NLD")
	assert_true(view._attack.visible)
	_tap_city(view, "Brussels")
	assert_eq(view.state.armies[1]["plan"], [antwerp])
	assert_eq(view.state.units.values().map(func(u: Dictionary) -> Array: return u["route"]), routes, "no division moved")
	assert_eq(view._selected_army(), 1)
	view._on_tapped(_screen_point(view, Vector2(1300, 1000)))
	assert_false(view._plan.button_pressed, "the sea ends planning")
	assert_eq(view._selected_army(), 1, "and keeps the army")


func test_a_waiting_plan_says_what_it_waits_for() -> void:
	var view: MapView = _view_with_planning()
	var state: GameState = view.state
	_tap_city(view, "Antwerp")
	var ids: Array = state.armies[1]["units"]
	var here: int = state.units[ids[0]]["province"]
	var text: Callable = func(attacking: bool, waits: Array) -> String:
		state.armies[1]["attacking"] = attacking
		state.armies[1]["waits"] = waits
		view._show_selected()
		return view._front_hint.text.get_slice("\n", 1)
	assert_eq(text.call(false, [ids[0]]), "Attacks only with a plan")
	state.units[ids[0]]["route"] = [state.neighbours(here)[0]]
	assert_eq(text.call(false, [ids[0]]), "Attacks only with a plan", "stopped")
	assert_eq(text.call(true, []), "Attacks only with a plan", "it doesn't wait")
	assert_eq(text.call(true, [ids[0]]), "Waits for 1 division, %s" % view._duration(state.eta_hours(ids[0])))
	assert_eq(text.call(true, [ids[0], 999]), "Waits for 1 division, %s" % view._duration(state.eta_hours(ids[0])), "the other is gone")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	state.add_unit("BEL", state.armies[1]["plan"][0])
	var guns: int = state.add_unit("NLD", view._units.plan_origins(1)[0], "artillery")
	assert_eq(text.call(true, [guns]), "Attacks only with a plan")
	state.units[guns]["shelling"] = state.armies[1]["plan"][0]
	assert_eq(text.call(true, [guns]), "Waits while artillery shells Antwerp")


func test_a_target_lost_again_is_number_one_on_the_map() -> void:
	var view: MapView = _view_with_planning()
	var antwerp: int = _city(view, "Antwerp")
	var brussels: int = _city(view, "Brussels")
	_tap_city(view, "Antwerp")
	_tap_city(view, "Brussels")
	view.state.set_controller(antwerp, "NLD")
	view.state.update_plan(1)
	assert_eq(view.state.armies[1]["plan"], [brussels])
	assert_eq(view._units.plan_origins(1), [antwerp])
	view.state.set_controller(antwerp, "BEL")
	view.state.update_plan(1)
	assert_eq(view.state.armies[1]["plan"], [antwerp, brussels])
	assert_eq(view.state.controller_of(view._units.plan_origins(1)[0]), "NLD")
	assert_eq(view._units.plan_origins(1)[1], antwerp)


func test_a_refused_target_says_why() -> void:
	var view: MapView = _view_with_planning()
	var said: Array = []
	for name: String in ["Eindhoven", "Paris", "Brussels", "Antwerp", "Brussels", "Antwerp"]:
		view._toast.text = ""
		_tap_city(view, name)
		said.append(view._toast.text)
	assert_eq(said, ["North Brabant is yours already", "Paris is held by France, not Belgium",
		"Brussels isn't next to your land or a target", "", "", "Antwerp is target 1 already"])


func test_a_taken_target_does_not_stand_in_the_way_of_a_new_one() -> void:
	var view: MapView = _view_with_planning()
	_tap_city(view, "Antwerp")
	view.state.set_controller(_city(view, "Antwerp"), "NLD")
	_tap_city(view, "Brussels")
	assert_eq(view.state.armies[1]["plan"], [_city(view, "Brussels")])


func test_starting_in_peace_asks_first_and_then_declares_war() -> void:
	var view: MapView = _view_with_planning()
	view.state._wars.clear()
	_tap_city(view, "Antwerp")
	view._attack.pressed.emit()
	assert_true(view._confirm.visible)
	assert_false(view.state.at_war("NLD", "BEL"))
	assert_false(view._plan.button_pressed, "planning is over")
	var buttons: Node = view._confirm.get_node("Panel/Box/Buttons")
	for button: Button in buttons.get_children():
		assert_gte(button.custom_minimum_size.y, 72.0)
	buttons.get_node("Cancel").pressed.emit()
	assert_false(view._confirm.visible)
	assert_false(view.state.at_war("NLD", "BEL"))
	view._attack.pressed.emit()
	buttons.get_node("Yes").pressed.emit()
	assert_true(view.state.at_war("NLD", "BEL"))
	assert_true(view.state.armies[1]["attacking"])
	assert_eq(view._attack.text, "Stop attack")
	view._attack.pressed.emit()
	assert_false(view.state.armies[1]["attacking"])
	assert_eq(view.state.armies[1]["plan"], [_city(view, "Antwerp")], "the plan stays")
	view._attack.pressed.emit()
	assert_false(view._confirm.visible, "at war already")
	assert_true(view.state.armies[1]["attacking"])


func test_a_halted_plan_says_why() -> void:
	var view: MapView = _view_with_planning()
	_tap_city(view, "Antwerp")
	var antwerp: int = _city(view, "Antwerp")
	var said: Array = []
	for reason: String in ["done", "unreachable", "too_weak"]:
		view.state.halt_plan(1, reason, 0 if reason == "done" else antwerp)
		said.append(view._toast.text)
	assert_eq(said, ["1st Army: all targets taken", "1st Army: can't reach Antwerp, attack stopped", "1st Army: too weak to take Antwerp, attack stopped"])


func test_an_army_that_breaks_off_says_so() -> void:
	var view: MapView = _view_with_planning()
	view.state.report_broken_off(1, _city(view, "Antwerp"))
	assert_eq(view._toast.text, "1st Army breaks off at Antwerp, too weak to go on")
	view.state.report_broken_off(1, _city(view, "Antwerp"), true)
	assert_eq(view._toast.text, "1st Army breaks off at Antwerp, too weak without its guns")


func test_the_panel_of_a_big_army_fits_the_screen() -> void:
	var view: MapView = _view_with_front()
	var ids: Array = range(12).map(func(_i: int) -> int: return view.state.add_unit("NLD", _city(view, "Amsterdam")))
	AssignArmyCommand.new("NLD", ids, 1).apply(view.state)
	view._pick(view.state.armies[1]["units"])
	SetPlanCommand.new("NLD", 1, [_city(view, "Antwerp")]).apply(view.state)
	view.state.armies[1]["detached"] = [1]  # adds a line
	view._show_selected()
	await wait_process_frames(2)
	assert_true(view._attack.is_visible_in_tree())
	assert_lte(view._panel.get_rect().end.y, 800.0)
	view._front.button_pressed = true
	await wait_process_frames(2)
	assert_lte(view._panel.get_rect().end.y, 800.0, "with the text for choosing a front")


func test_an_army_keeps_its_button_when_it_changes() -> void:
	var view: MapView = _view_with_stack()
	_choose_army(view, "New army")
	var bar: ArmyBar = view.get_node("Ui/ArmyBar")
	var button: Button = bar._buttons[1]
	view.state._damage(3, 200.0)
	assert_same(bar._buttons[1], button)
	assert_eq(button.text, "1st Army (2)")
	view.state._damage(2, 200.0)
	assert_eq(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "1st Army\nInfantry (NLD), 100% strength\nin Amsterdam")


func test_tapping_an_army_ends_choosing_a_front() -> void:
	var view: MapView = _view_with_front()
	view._front.button_pressed = true
	assert_true(view._choosing_front)
	view._on_army_tapped(1)
	view._on_army_tapped(1)
	assert_eq(view._selected_army(), 1)
	assert_false(view._choosing_front)


## Dutch divisions in Amsterdam attack the Belgian one in Antwerp, from the border.
func _view_with_battle(attackers: int = 2) -> MapView:
	var view: MapView = _view_with_division("Amsterdam")
	view.state.player = "NLD"
	var antwerp: int = _city(view, "Antwerp")
	var base: int = view.state.neighbours(antwerp).filter(func(p: int) -> bool: return view.state.controller_of(p) == "NLD")[0]
	SpawnUnitCommand.new("BEL", antwerp).apply(view.state)
	for i: int in attackers - 1:
		SpawnUnitCommand.new("NLD", base).apply(view.state)
	for id: int in view.state.units:
		if view.state.units[id]["owner"] == "NLD":
			view.state.units[id]["province"] = base
			view.state.set_route(id, PackedInt32Array([base, antwerp]))
			view.state.units[id]["progress_km"] = view.state.distance_km(base, antwerp)
	view.state.tick()
	view._camera.focus(MapUnits.map_point(view._provinces.get_province(antwerp)), 1.5)
	return view


func test_the_battle_panel_shows_what_a_plan_adds() -> void:
	var view: MapView = _view_with_battle()
	var antwerp: int = _city(view, "Antwerp")
	for id: int in [1, 3]:
		view.state.units[id]["by_plan"] = true
	view._battle.open(antwerp, Odds.at(view.state, antwerp, "NLD"), "NLD")
	assert_string_contains(view._battle._why.text, "planned +50%")
	assert_lte(view._battle.size.x, 480.0, "stays narrow")


func test_the_panels_say_who_is_cut_off_and_what_it_costs() -> void:
	var view: MapView = _view_with_battle()
	var antwerp: int = _city(view, "Antwerp")
	view.state.units[1]["cut_off"] = 12
	assert_string_contains(view._unit_text(1), "cut off, supplies for 2 days\n")
	assert_string_contains(view._group_text([1, 3] as Array[int]), "\n1 cut off, supplies for 2 days")
	view.state.units[1]["cut_off"] = GameState.SUPPLIES_LAST
	assert_string_contains(view._unit_text(1), "cut off for 2 days, losing strength\n")
	for id: int in view.state.units:
		view.state.units[id]["cut_off"] = GameState.SUPPLIES_LAST + 4 * 24
	assert_string_contains(view._unit_text(1), "cut off for 6 days, attack -20%\n")
	view._battle.open(antwerp, Odds.at(view.state, antwerp, "NLD"), "NLD")
	assert_string_contains(view._battle._why.text, "cut off -20%")
	assert_string_ends_with(view._battle._why.text, "Defenders cut off: they hit 20% less hard")
	assert_lte(view._battle.size.x, 480.0, "stays narrow")


func test_a_message_and_the_diary_say_which_divisions_are_cut_off() -> void:
	var view: MapView = _view_with_battle()
	var event: Dictionary = {"type": "cut_off", "province": _city(view, "Antwerp"), "divisions": 2, "more": 0}
	view._on_events([event] as Array[Dictionary])
	assert_eq(view._toast.text, "2 divisions cut off in Antwerp")
	assert_eq(view._news_text(event), "2 divisions cut off in Antwerp")
	assert_eq(view._news_text(event.merged({"more": 1}, true)), "2 divisions cut off in Antwerp and 1 other province")
	assert_eq(view._news_text(event.merged({"more": 7}, true)), "2 divisions cut off in Antwerp and 7 other provinces")


func test_a_tap_on_the_swords_opens_the_battle_panel_and_a_second_closes_it() -> void:
	var view: MapView = _view_with_battle()
	var swords: Vector2 = _province_point(view, _city(view, "Antwerp")) - Vector2(0, MapUnits.COUNTER_SIZE.y * 1.3 * view._units.ui_scale)
	view._on_tapped(swords)
	assert_true(view._battle.visible)
	assert_eq(view._battle._title.text, "Battle for Antwerp")
	assert_eq(view._battle._odds.text, "Good odds")
	assert_string_starts_with(view._battle._attackers.text, "Netherlands attacks\n2 infantry, ")
	assert_string_starts_with(view._battle._defenders.text, "Belgium defends\n1 infantry, ")
	assert_string_contains(view._battle._why.text, "Dug in: defence +25%")
	assert_false(view._battle._why.text.contains("planned"))
	assert_string_contains(view._battle._outcome.text, "you win in ")
	assert_true(view._battle._retreat.is_visible_in_tree())
	assert_false(view._battle._retreat.disabled)
	assert_true(view._battle._reinforce.disabled, "nobody to send")
	assert_eq(view._battle._reinforce.text, "Reinforce\nno idle divisions")
	view._on_tapped(swords)
	assert_false(view._battle.visible)


func test_divisions_in_battle_can_be_selected_and_ordered_with_the_panel_open() -> void:
	var view: MapView = _view_with_battle()
	var counter: Dictionary = view._units.layout(view._camera.position, view._camera.zoom.x, view._units.size, 0.0).filter(func(c: Dictionary) -> bool: return c["owner"] == "NLD")[0]
	view._on_tapped(counter["rect"].get_center())
	assert_eq(view._units.selected_units.size(), 2)
	assert_true(view._battle.visible)
	_tap_city(view, "Amsterdam")
	assert_eq(view.state.units[1]["route"].back(), _city(view, "Amsterdam"))
	assert_false(view._battle.visible, "they left the battle")


func test_the_defender_sees_the_odds_from_its_own_side() -> void:
	var view: MapView = _view_with_battle()
	view.state.player = "BEL"
	view._selected = _city(view, "Antwerp")
	view._show_selected()
	assert_eq(view._battle._odds.text, "Poor odds")
	assert_string_contains(view._battle._outcome.text, "you lose in ")


func test_retreat_and_reinforce_from_the_panel() -> void:
	var view: MapView = _view_with_battle()
	var antwerp: int = _city(view, "Antwerp")
	SpawnUnitCommand.new("NLD", _city(view, "Amsterdam")).apply(view.state)
	view._selected = antwerp
	view._show_selected()
	assert_string_starts_with(view._battle._reinforce.text, "Reinforce\n1 division, ")
	watch_signals(view._battle)
	view._battle._reinforce.pressed.emit()
	assert_signal_not_emitted(view._battle, "visibility_changed", "a refresh doesn't let go of a button under a finger")
	assert_eq(view._toast.text, "1 division on the way to Antwerp")
	assert_eq(view.state.units.values().back()["route"].back(), antwerp)
	assert_string_contains(view._battle._attackers.text, "\n+1 in ")
	view._battle._retreat.pressed.emit()
	assert_false(view.state.battle_at(antwerp))
	assert_false(view._battle.visible)
	assert_string_starts_with(view._toast.text, "Battle of Antwerp lost. Lost 0.")


func test_a_message_says_who_won_and_the_cost() -> void:
	var view: MapView = _view_with_battle(3)
	for i: int in 24 * 3:
		view.state.tick()
		if not view.state.battle_at(_city(view, "Antwerp")):
			break
	assert_string_starts_with(view._toast.text, "Battle of Antwerp won. Lost 0.")
	assert_string_ends_with(view._toast.text, "divisions, the enemy 1.0")


func test_messages_of_the_same_hour_all_show() -> void:
	var view: MapView = _view_with_battle()
	view._on_events([{"type": "country_defeated", "country": "BEL"}, {"type": "country_defeated", "country": "FRA"}] as Array[Dictionary])
	assert_eq(view._toast.text, "Belgium capitulates\nFrance capitulates")


func test_selected_divisions_see_the_odds_next_door_and_on_the_march() -> void:
	var view: MapView = _view_with_battle(1)
	var antwerp: int = _city(view, "Antwerp")
	var base: int = view.state.units[1]["province"]
	RetreatCommand.new("NLD", antwerp).apply(view.state)
	SpawnUnitCommand.new("NLD", base).apply(view.state)
	view._pick([3])
	view._show_selected()
	assert_eq(view._odds.marks[antwerp]["odds"], "poor")
	assert_false(view._battle.visible, "nothing is under way")
	assert_eq(view._odds.place(antwerp)["text"], ["Poor odds, estimate", "1 against a few, %s" % view.state.terrain_of(antwerp)] as Array[String])
	_tap_city(view, "Antwerp")
	assert_eq(view._battle._title.text, "Attack on Antwerp")
	assert_eq(view._battle._odds.text, "Poor odds, estimate")
	assert_false(view._battle._buttons.visible, "no battle yet")


func test_a_plan_shows_the_odds_at_its_targets() -> void:
	var view: MapView = _view_with_planning()
	SpawnUnitCommand.new("BEL", _city(view, "Antwerp")).apply(view.state)
	_tap_city(view, "Antwerp")
	assert_true(view._odds.marks.has(_city(view, "Antwerp")))
	assert_eq(view._battle._title.text, "Attack on Antwerp")


func test_the_battle_panel_fits_and_keeps_taps_off_the_map() -> void:
	var view: MapView = _view_with_battle()
	SpawnUnitCommand.new("NLD", view.state.units[1]["province"], "armour").apply(view.state)
	SpawnUnitCommand.new("BEL", _city(view, "Antwerp"), "armour").apply(view.state)
	view.state.tick()
	view._selected = _city(view, "Antwerp")
	view._show_selected()
	view._battle.reinforce.emit()
	await wait_process_frames(2)
	assert_gte(-view._battle.offset_bottom, 100.0, "clear of a message of two lines and the debug buttons")
	# The panel hangs from the bottom right corner, which is not at 1280x800 in a headless run.
	var corner: Vector2 = Vector2(1280, 800) - view.get_viewport_rect().size
	var rect := Rect2(view._battle.get_global_rect().position + corner, view._battle.size)
	assert_gte(rect.position.x, view._panel.get_global_rect().end.x)
	assert_gt(rect.position.y, view.get_node("Ui/ResourceBar").get_global_rect().end.y)
	assert_lte(rect.end.x, 1280.0)
	assert_gte(view.get_node("Ui/ArmyBar").bottom_margin, 800.0 - rect.position.y, "the armies stay clear of it")
	assert_eq(view._battle.mouse_filter, Control.MOUSE_FILTER_STOP)
	for button: Button in [view._battle._retreat, view._battle._reinforce]:
		assert_gte(button.size.y, 64.0)


func test_a_figure_can_be_tapped_on_its_head_too() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	var units: MapUnits = view.get_node("Ui/Units")
	var head: Vector2 = Vector2(0, -MapUnits.COUNTER_SIZE.y * 1.1 * units.ui_scale)
	var camera: MapCamera = view.get_node("Camera")
	var middle: Vector2 = MapUnits.map_point(view._provinces.get_province(_city(view, "Amsterdam")))
	camera.focus(middle, 2.0)
	assert_true(units.shows_figures(camera.zoom.x))
	assert_eq(units.counter_at(_screen_point(view, middle) + head).get("units", []), [1])
	camera.focus(middle, 0.4)
	assert_false(units.shows_figures(camera.zoom.x))
	assert_true(units.counter_at(_screen_point(view, middle) + head).is_empty(), "nothing rises above the plate")


func test_a_tap_on_an_odds_mark_is_one_on_its_province() -> void:
	var view: MapView = _view_with_battle(1)
	var antwerp: int = _city(view, "Antwerp")
	RetreatCommand.new("NLD", antwerp).apply(view.state)
	SpawnUnitCommand.new("NLD", view.state.units[1]["province"]).apply(view.state)
	view._pick([3])
	view._show_selected()
	view._camera.focus(view._camera.position, 0.5)
	var mark: Vector2 = view._odds.place(antwerp)["box"].get_center()
	assert_ne(view.province_at(mark), antwerp, "it lies over another province")
	view._on_tapped(mark)
	assert_eq(view.state.units[3]["route"].back(), antwerp)


func test_an_order_to_many_divisions_refreshes_once() -> void:
	var view: MapView = _view_with_stack()
	watch_signals(view.state)
	view._order_selected(_city(view, "Paris"))
	assert_signal_emit_count(view.state, "events", 1)


func test_a_battle_opens_with_a_tap_zoomed_in_and_out() -> void:
	var view: MapView = _view_with_battle()
	var antwerp: int = _city(view, "Antwerp")
	for zoom: float in [0.5, 2.0]:
		view._camera.focus(view._camera.position, zoom)
		for up: float in [0.0, 1.0, 2.0]:  # the counter, the figure's head or the swords, the smoke
			view._pick([])
			view._selected = 0
			view._inspected = 0
			view._on_tapped(_province_point(view, antwerp) - Vector2(0, up * MapUnits.COUNTER_SIZE.y * view._units.ui_scale))
			assert_true(view._battle.visible, "zoom %s, %s up" % [zoom, up])


func test_a_march_to_an_enemy_in_an_own_province_has_no_odds() -> void:
	var view: MapView = _view_with_division("Amsterdam")
	var arnhem: int = _city(view, "Arnhem")
	SpawnUnitCommand.new("BEL", arnhem).apply(view.state)
	view._pick([1])
	view._order_selected(arnhem)
	view._show_selected()
	assert_false(view._odds.marks.has(arnhem))
	assert_false(view._battle.visible)


func test_the_front_line_is_as_wide_on_a_dense_screen() -> void:
	var view: MapView = _view()
	assert_eq(view._map.material.get_shader_parameter("front_width"), MapView.FRONT_WIDTH * view._units.ui_scale)


func test_a_repeated_message_stays_up_for_its_full_time() -> void:
	var view: MapView = _view_with_battle()
	view._show_toast("No route", 0.2)
	await wait_seconds(0.12)
	view._show_toast("No route", 0.4)
	await wait_seconds(0.2)
	assert_true(view._toast.visible, "the first timer is up, the second isn't")
	await wait_seconds(0.4)
	assert_false(view._toast.visible)


## Dutch artillery and infantry next to the Belgian division in Antwerp.
func _view_with_guns() -> MapView:
	var view: MapView = _view_with_battle(1)
	RetreatCommand.new("NLD", _city(view, "Antwerp")).apply(view.state)
	var base: int = view.state.units[1]["province"]
	view.state.units[1]["progress_km"] = 0.0
	view.state.add_unit("NLD", base, "artillery")
	return view


func test_a_tap_makes_the_guns_shell_and_says_they_stay() -> void:
	var view: MapView = _view_with_guns()
	view.state.fog = false
	var antwerp: int = _city(view, "Antwerp")
	view._pick([3])
	view._show_selected()
	assert_eq(view._odds.place(antwerp)["text"], ["Shell", "Down to 70%, half damage: no scouts"] as Array[String])
	_tap_city(view, "Antwerp")
	assert_eq(view._toast.text, "Artillery shells Antwerp and stays where it is\nHalf damage: no scouts there")
	view.state.units[2]["strength"] = 81.5
	view._show_selected()
	assert_eq(view._name.text, "Artillery (NLD), 100% strength\nshelling Antwerp, defenders at 82%\nHalf damage: no scouts there")
	assert_false(view._battle.visible, "no battle")
	view.state.tick()
	view._pick([1, 3])
	view._show_selected()
	assert_string_contains(view._name.text, "shelling Antwerp, defenders at ")


func test_the_battle_panel_and_the_mark_count_the_guns() -> void:
	var view: MapView = _view_with_guns()
	var antwerp: int = _city(view, "Antwerp")
	view._pick([1, 3])
	view._show_selected()
	assert_eq(view._odds.place(antwerp)["text"][1], "1 + 1 artillery against a few, %s" % view.state.terrain_of(antwerp))
	_tap_city(view, "Antwerp")
	assert_true(view._battle.visible)
	assert_string_contains(view._battle._attackers.text, "1 artillery next door")
	view._pick([3])
	view._show_selected()
	assert_true(view._battle.visible, "also with only the guns selected")


func test_guns_that_have_to_march_first_or_have_no_enemy_say_so() -> void:
	var view: MapView = _view_with_guns()
	view.state.units[3]["province"] = _city(view, "Amsterdam")
	view._pick([3])
	_tap_city(view, "Antwerp")
	assert_eq(view._toast.text, "Artillery moves up to shell Antwerp")
	assert_true(view._name.text.ends_with("\nto shell Antwerp"))
	view.state.units[3]["province"] = view.state.units[1]["province"]
	view.state.set_route(3, PackedInt32Array([view.state.units[1]["province"]]))
	view.state.units.erase(2)
	view.state.units[3]["route"] = []
	_tap_city(view, "Antwerp")
	assert_eq(view._toast.text, "Artillery can't take ground: no enemy to shell in Antwerp")


func test_a_shelled_division_says_so() -> void:
	var view: MapView = _view_with_guns()
	view.state.fog = false
	MoveUnitCommand.new(3, _city(view, "Antwerp")).apply(view.state)
	view._pick([])
	view._inspected = 2
	view._show_selected()
	assert_true(view._name.text.ends_with("in Antwerp, under artillery fire"))


func test_guns_that_cannot_get_there_have_no_route() -> void:
	var view: MapView = _view_with_guns()
	view.state.units[3]["province"] = _city(view, "Amsterdam")
	for province: int in view.state.neighbours(_city(view, "Antwerp")):
		if view.state.controller_of(province) == "NLD":
			view.state.set_controller(province, "BEL")
	view._pick([3])
	_tap_city(view, "Antwerp")
	assert_eq(view._toast.text, "No route", "there is an enemy to shell")


func test_a_british_army_crosses_france_and_attacks_germany_by_taps() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("GBR")
	var mine: Array = view.state.units.keys().filter(func(id: int) -> bool: return view.state.units[id]["owner"] == "GBR")
	AssignArmyCommand.new("GBR", mine).apply(view.state)
	view._on_army_tapped(1)
	view._front.button_pressed = true
	assert_string_contains(view._front_hint.text, "own or allied provinces")
	_tap_city(view, "Düsseldorf")
	assert_eq(view._toast.text, "No border with Germany, tap an ally's province next to it")
	_tap_city(view, "Strasbourg")
	var alsace: int = _city(view, "Strasbourg")
	assert_eq([view.state.armies[1]["front"], view.state.armies[1]["stretch"]], ["DEU", [alsace]])
	assert_gt(view.province_lut.get_pixel(alsace, MapView.FRONT_ROW).a, 0.0)
	_tap_city(view, "Poznań")
	assert_string_starts_with(view._toast.text, "No division of 1st Army can get to")
	assert_eq(view.state.armies[1]["stretch"], [alsace])
	view._front.button_pressed = false
	view._plan.button_pressed = true
	_tap_city(view, "Karlsruhe")
	assert_eq(view.state.armies[1]["plan"], [_city(view, "Karlsruhe")])
	view._attack.pressed.emit()
	assert_true(view.state.armies[1]["attacking"])


func test_no_war_on_an_ally_while_divisions_are_there() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("GBR")
	var guest: int = view.state.add_unit("GBR", _city(view, "Paris"))
	view._selected = _city(view, "Paris")
	view._show_selected()
	assert_string_contains(view._name.text, "ally, your divisions may cross")
	view._on_declare_war_pressed()
	assert_string_starts_with(view._toast.text, "Not while divisions stand on each other's land")
	assert_false(view.state.at_war("GBR", "FRA"))
	view.state.units[guest]["province"] = _city(view, "London")
	view._on_declare_war_pressed()
	assert_true(view.state.at_war("GBR", "FRA"))


func test_a_battle_with_an_ally_names_both() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("GBR")
	var state: GameState = view.state
	var alsace: int = _city(view, "Strasbourg")
	var target: int = _city(view, "Karlsruhe")
	for country: String in ["FRA", "GBR", "GBR"]:
		var id: int = state.add_unit(country, alsace)
		state.set_route(id, PackedInt32Array([alsace, target]))
		state.units[id]["progress_km"] = state.border_km(alsace, target)
	state._update_battles()
	view._selected = target
	view._show_selected()
	assert_string_starts_with(view._battle._attackers.text, "France and United Kingdom attack\n")
	view._camera.focus(MapUnits.map_point(view._provinces.get_province(alsace)), 3.0)
	var there: Array = view._units.layout(view._camera.position, 3.0, view._units.size, 0.0).filter(func(c: Dictionary) -> bool: return c["marching"])
	assert_eq(there.size(), 2)
	assert_false(there[0]["rect"].intersects(there[1]["rect"]), "neither covers the other")
	var event := {"type": "battle_ended", "province": target, "attackers": ["FRA", "GBR"], "won": true, "losses": {"FRA": 40.0, "GBR": 80.0, "DEU": 200.0}}
	assert_eq(view._battle_text(event), "Battle of Karlsruhe won. Lost 0.8 divisions, the enemy 2.0, France 0.4")
	event["attackers"] = ["DEU"]
	assert_string_starts_with(view._battle_text(event), "Battle of Karlsruhe lost.")


## The Netherlands with a division in Amsterdam, Belgian ones in Antwerp, and French ones in Paris.
func _view_with_hidden_enemies(antwerp: int, unit_type: String = "infantry") -> MapView:
	var view: MapView = _view_with_division("Amsterdam")
	view.state.player = "NLD"
	for i: int in antwerp:
		SpawnUnitCommand.new("BEL", _city(view, "Antwerp"), unit_type).apply(view.state)
	SpawnUnitCommand.new("FRA", _city(view, "Paris")).apply(view.state)
	view._camera.focus(MapUnits.map_point(view._provinces.get_province(_city(view, "Antwerp"))), 0.8)
	return view


func _counters(view: MapView) -> Array:
	return view._units.layout(view._camera.position, view._camera.zoom.x, view._units.size, 0.0)


func test_enemies_next_door_are_one_grey_counter_and_those_further_away_none() -> void:
	var view: MapView = _view_with_hidden_enemies(3, "armour")
	var others: Array = _counters(view).filter(func(c: Dictionary) -> bool: return c["owner"] != "NLD")
	assert_eq(others.size(), 1)
	assert_eq([others[0]["units"], others[0]["size"], others[0]["province"]], [[], 5, _city(view, "Antwerp")])
	view._on_tapped(others[0]["rect"].get_center())
	var panel: Label = view.get_node("Ui/ProvincePanel/Box/ProvinceName")
	assert_string_contains(panel.text, "Antwerp")
	assert_string_contains(panel.text, "Several divisions, type unknown")
	_tap_city(view, "Paris")
	assert_string_contains(panel.text, "Not visible")


func test_an_empty_province_next_door_says_so() -> void:
	var view: MapView = _view_with_hidden_enemies(0)
	_tap_city(view, "Antwerp")
	assert_string_contains(view.get_node("Ui/ProvincePanel/Box/ProvinceName").text, "No divisions seen")


func test_the_odds_say_that_they_are_an_estimate() -> void:
	var view: MapView = _view_with_hidden_enemies(1, "armour")
	var antwerp: int = _city(view, "Antwerp")
	var base: int = view.state.neighbours(antwerp).filter(func(p: int) -> bool: return view.state.controller_of(p) == "NLD")[0]
	for i: int in 6:
		SpawnUnitCommand.new("NLD", base).apply(view.state)
	view._units.selected_units = view.state.units.keys().filter(func(id: int) -> bool: return view.state.units[id]["province"] == base)
	view._show_selected()
	assert_eq(view._odds.place(antwerp)["text"][0], "Good odds, estimate")
	MoveUnitCommand.new(view._units.selected_units[0], antwerp).apply(view.state)
	view._show_selected()
	assert_string_contains(view._battle._odds.text, "estimate")
	assert_eq(view._battle._defenders.text, "Belgium defends\nA few divisions, type unknown")


func test_divisions_fade_out_of_sight_and_the_grey_counter_in() -> void:
	var view: MapView = _view_with_hidden_enemies(2)
	var antwerp: int = _city(view, "Antwerp")
	view.state.set_controller(antwerp, "NLD")
	await wait_frames(3)
	view._units._appearing.clear()
	view.state.set_controller(antwerp, "BEL")
	await wait_frames(3)
	assert_true(view._units._fading.has(2))
	assert_true(view._units._appearing.has(-antwerp))
	await wait_seconds(MapUnits.FADE_SECONDS + 0.2)
	assert_true(view._units._fading.is_empty())
	assert_true(view._units._appearing.is_empty())
	view.state.set_controller(antwerp, "NLD")
	await wait_frames(3)
	assert_true(view._units._fading.has(-antwerp))
	assert_true(view._units._appearing.has(2))


func test_picking_a_country_doesnt_show_what_it_hides() -> void:
	var view: MapView = _view_with_hidden_enemies(2)
	view.state.player = ""
	await wait_frames(3)
	assert_true(view._units._last_seen.has(2), "the start screen shows every division")
	view.state.player = "NLD"
	await wait_frames(3)
	assert_true(view._units._fading.is_empty())


func test_ground_out_of_sight_lies_under_a_veil() -> void:
	var view: MapView = _view_with_hidden_enemies(1)
	var veiled: Callable = func(city: String) -> bool: return view.province_lut.get_pixel(_city(view, city), MapView.VEIL_ROW).a8 == 255
	view.state.player = ""
	await wait_process_frames(2)
	assert_false(veiled.call("Paris"), "the start screen shows everything")
	view.state.player = "NLD"
	await wait_process_frames(2)
	assert_eq(["Amsterdam", "Antwerp", "Paris"].map(veiled), [false, false, true], "own, next door, further away")
	view.state.set_controller(_city(view, "Paris"), "NLD")
	await wait_process_frames(2)
	assert_false(veiled.call("Paris"))
	view.state.set_controller(_city(view, "Paris"), "FRA")
	await wait_process_frames(2)
	assert_true(veiled.call("Paris"))


func test_an_inspected_division_that_goes_out_of_sight_is_let_go() -> void:
	var view: MapView = _view_with_hidden_enemies(1)
	view.state.player = ""
	view._inspected = 2
	view._show_selected()
	assert_true(view.get_node("Ui/ProvincePanel").visible)
	view.state.player = "NLD"
	view._show_selected()
	assert_false(view.get_node("Ui/ProvincePanel").visible)


func test_shelling_ground_you_dont_see_tells_no_strength() -> void:
	var view: MapView = _view_with_hidden_enemies(1)
	var antwerp: int = _city(view, "Antwerp")
	var base: int = view.state.neighbours(antwerp).filter(func(p: int) -> bool: return view.state.controller_of(p) == "NLD")[0]
	SpawnUnitCommand.new("NLD", base, "artillery").apply(view.state)
	var gun: int = view.state.next_unit_id - 1
	MoveUnitCommand.new(gun, antwerp).apply(view.state)
	assert_string_ends_with(view._unit_text(gun), "shelling Antwerp\nHalf damage: no scouts there")


## Dutch armoured cars next to the Belgian division in Antwerp; returns them as unit 3.
func _view_with_scouts() -> MapView:
	var view: MapView = _view_with_guns()
	view.state.units[3]["type"] = "armoured_car"
	view._pick([3])
	view._show_selected()
	return view


func test_the_mark_tells_how_soon_scouts_would_be_caught() -> void:
	var view: MapView = _view_with_scouts()
	var antwerp: int = _city(view, "Antwerp")
	assert_eq(view._odds.place(antwerp)["text"], ["Scout, estimate", "Caught: 59% a day"] as Array[String])
	assert_false(view._battle.visible)
	view.state.fog = false
	view.state._sights.clear()
	view._show_selected()
	assert_eq(view._odds.place(antwerp)["text"], ["Scout", "Caught: 34% a day"] as Array[String])
	view.state.units[2]["province"] = _city(view, "Brussels")
	view.state._sights.clear()
	view._show_selected()
	assert_eq(view._odds.place(antwerp)["text"], ["Scout", "No enemies there"] as Array[String])


func test_a_tap_sends_scouts_in_and_the_panel_says_what_they_do() -> void:
	var view: MapView = _view_with_scouts()
	var antwerp: int = _city(view, "Antwerp")
	_tap_city(view, "Antwerp")
	assert_eq(view.state.units[3]["route"], [antwerp])
	assert_false(view._battle.visible, "no battle is ahead of them")
	view.state.units[3]["back_from"] = view.state.units[3]["province"]
	view.state.units[3]["province"] = antwerp
	view.state.units[3]["route"] = []
	view.state._sights.clear()
	assert_eq(view._unit_text(3), "Armoured cars (NLD), 100% strength\nscouting Antwerp\n34% a day to be caught")


func test_scouts_sent_too_far_say_why_they_stay() -> void:
	var view: MapView = _view_with_scouts()
	_tap_city(view, "Brussels")
	assert_eq(view.state.units[3]["route"], [])
	assert_eq(view._toast.text, "Armoured cars scout one province beyond your land, no further")


func test_an_attack_on_your_own_province_is_in_the_news() -> void:
	var view: MapView = _view_with_scouts()
	var home: int = view.state.units[3]["province"]
	var names: Callable = func(p: int) -> String: return view._provinces.get_province(p)["name"]
	view._show_toast("")
	view._on_events([{"type": "battle_started", "province": _city(view, "Antwerp")}] as Array[Dictionary])
	assert_eq(view._toast.text, "", "not your own attacks")
	view._on_events([{"type": "battle_started", "province": home}] as Array[Dictionary])
	assert_eq(view._toast.text, "Under attack: %s" % names.call(home))
	view.state.set_controller(home, "BEL")
	assert_eq(view._toast.text, "Lost to the enemy: %s" % names.call(home))
	view._show_toast("")
	view.state.set_controller(home, "NLD")
	assert_eq(view._toast.text, "", "taken back")


func test_caught_scouts_are_in_the_news() -> void:
	var view: MapView = _view_with_scouts()
	view.state.units[3]["strength"] = 60.0
	var event: Dictionary = {"type": "scouts_caught", "unit": 3, "country": "NLD", "province": _city(view, "Antwerp"), "lost": false}
	view._on_events([event] as Array[Dictionary])
	var home: String = view._provinces.get_province(view.state.units[3]["province"])["name"]
	assert_eq(view._toast.text, "Armoured cars caught in Antwerp, going back to %s with 60%% strength" % home)
	view._on_events([event.merged({"lost": true}, true)] as Array[Dictionary])
	assert_eq(view._toast.text, "Armoured cars caught in Antwerp and lost")
	view._show_toast("")
	view._on_events([event.merged({"country": "BEL"}, true)] as Array[Dictionary])
	assert_eq(view._toast.text, "", "not those of others")


func test_caught_scouts_without_a_way_back_stay_or_drive_on() -> void:
	var view: MapView = _view_with_scouts()
	var antwerp: int = _city(view, "Antwerp")
	var home: int = view.state.units[3]["province"]
	view.state.units[3].merge({"strength": 60.0, "province": antwerp}, true)
	var event: Dictionary = {"type": "scouts_caught", "unit": 3, "country": "NLD", "province": antwerp, "lost": false}
	view._on_events([event] as Array[Dictionary])
	assert_eq(view._toast.text, "Armoured cars caught in Antwerp, staying there with 60% strength")
	view.state.units[3]["route"] = [_city(view, "Brussels"), home]
	view._on_events([event] as Array[Dictionary])
	assert_eq(view._toast.text, "Armoured cars caught in Antwerp, driving on to %s with 60%% strength" % view._provinces.get_province(home)["name"])


func test_the_shells_are_at_full_strength_with_scouts_there() -> void:
	var view: MapView = _view_with_guns()
	var antwerp: int = _city(view, "Antwerp")
	view.state.add_unit("NLD", antwerp, "armoured_car")
	view._pick([3])
	view._show_selected()
	assert_eq(view._odds.place(antwerp)["text"], ["Shell", "Guns stay, down to 70%"] as Array[String])
	_tap_city(view, "Antwerp")
	assert_eq(view._toast.text, "Artillery shells Antwerp and stays where it is")
	assert_string_ends_with(view._unit_text(3), "shelling Antwerp, defenders at 98%")


func test_the_diary_lists_the_news_by_day_and_goes_to_the_place() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	var diary: NewsLog = view.get_node("Ui/NewsLog")
	var button: Button = view.get_node("Ui/Hud/Bar/Date")
	var rows: Callable = func() -> Array: return diary._list.get_children().map(func(row: Control) -> String: return row.text)
	button.pressed.emit()
	assert_true(diary.visible)
	assert_true(diary.get_node("Paper/Box/Empty").visible)
	diary.close()
	view.state.set_controller(_city(view, "Poznań"), "DEU")
	view.state.hour = 24
	view.state._note_battle({"province": _city(view, "Warsaw"), "attackers": ["DEU"], "won": true, "losses": {"DEU": 40.0, "POL": 200.0}})
	DeclareWarCommand.new("DEU", "BEL").apply(view.state)
	view._clock.speed = 3
	button.pressed.emit()
	assert_eq(view._clock.speed, 0, "time stands still while you read")
	assert_false(diary.get_node("Paper/Box/Empty").visible)
	var names: Callable = func(city: String) -> String: return view._provinces.get_province(_city(view, city))["name"]
	assert_eq(rows.call(), [
		"2 Sep 1939", "Battle of %s won. Lost 0.4 divisions, the enemy 2.0" % names.call("Warsaw"), "Germany declares war on Belgium",
		"1 Sep 1939", "%s taken from Poland" % names.call("Poznań"),
	])
	diary._list.get_child(1).pressed.emit()
	assert_false(diary.visible)
	assert_eq(view._clock.speed, 3)
	assert_almost_eq(view._camera.position, MapUnits.map_point(view._provinces.get_province(_city(view, "Warsaw"))), Vector2.ONE)


func test_a_tap_beside_the_diary_closes_it_and_stays_off_the_map() -> void:
	var window_size: Vector2i = get_window().size
	get_window().size = Vector2i(1280, 800)
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	await wait_process_frames(2)
	view._on_date_pressed()
	await _touch(Vector2(30, 300))
	assert_false(view._news_log.visible)
	assert_eq(view._selected, 0)
	get_window().size = window_size


func test_the_names_on_the_map_survive_the_letters_of_the_diary() -> void:
	MapLabels.FONT.render_range(0, Vector2i(MapLabels.FONT.msdf_size, 0), 0x20, 0x17f)
	assert_gt(MapLabels.FONT.get_texture_count(0, Vector2i(MapLabels.FONT.msdf_size, 0)), 1)
	assert_not_null(_view()._labels.texture)

## Germany at war with Poland, France and the United Kingdom, at speed 3.
func _view_with_news() -> MapView:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	view._clock.speed = 3
	return view


func _page_text(view: MapView, part: String) -> String:
	return view._front_page.get_node("Paper/Box/" + part).text


func test_a_war_makes_the_front_page_and_stops_the_clock_until_a_tap() -> void:
	var window_size: Vector2i = get_window().size
	get_window().size = Vector2i(1280, 800)
	var view: MapView = _view_with_news()
	view.state.hour = 50
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	await wait_process_frames(2)
	assert_true(view._front_page.visible)
	assert_eq(view._clock.speed, 0)
	assert_eq(_page_text(view, "Dateline"), "Berlin, 3 Sep 1939")
	assert_eq(_page_text(view, "Headline"), "Germany declares war on the Netherlands")
	assert_eq(_page_text(view, "Story/Text"), "Our divisions may now cross the border.\n\nThe Netherlands is on the side of France, the United Kingdom and Poland.")
	assert_false(view._front_page.get_node("Paper/Box/Others").visible)
	await _touch(Vector2(30, 300))
	assert_true(view._front_page.visible, "a tap that was on its way")
	await wait_seconds(0.6)
	await _touch(Vector2(30, 300))
	assert_false(view._front_page.visible)
	assert_eq(view._clock.speed, 3)
	assert_eq(view._selected, 0, "the map got none of the tap")
	get_window().size = window_size


func test_news_of_one_hour_shares_a_page_with_your_own_first() -> void:
	var view: MapView = _view_with_news()
	DeclareWarCommand.new("DEU", "BEL").apply(view.state)
	view.state.set_controller(_city(view, "Brussels"), "DEU")
	DeclareWarCommand.new("ITA", "DEU").apply(view.state)
	view.state.hour = 9
	DeclareWarCommand.new("ITA", "CHE").apply(view.state)
	await wait_process_frames(2)
	assert_eq(_page_text(view, "Headline"), "Italy declares war on Germany")
	assert_string_starts_with(_page_text(view, "Story/Text"), "Italy is now our enemy, and its divisions may cross our border.")
	assert_eq(_page_text(view, "Others"), "Brussels falls to Germany\nGermany declares war on Belgium")
	view._front_page.visible = false
	view._front_page.closed.emit()
	await wait_process_frames(2)
	assert_eq(_page_text(view, "Headline"), "Italy declares war on Switzerland", "the next hour gets its own page")
	assert_eq(view._speed_before, 3)


func test_a_page_waits_for_the_diary_and_keeps_what_you_were_doing() -> void:
	var view: MapView = _view_with_news()
	var units: Array[int] = []
	units.assign(view.state.units.keys().filter(func(id: int) -> bool: return view.state.units[id]["owner"] == "DEU").slice(0, 2))
	AssignArmyCommand.new("DEU", units).apply(view.state)
	SetFrontCommand.new("DEU", 1, "POL").apply(view.state)
	view._pick(units)
	view._on_plan_toggled(true)
	view._on_date_pressed()
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	await wait_process_frames(2)
	assert_false(view._front_page.visible, "you are reading")
	view._news_log.close()
	await wait_process_frames(2)
	assert_true(view._front_page.visible)
	assert_eq(view._units.selected_units, units)
	assert_true(view._planning)


func test_a_capital_you_take_is_in_your_hands() -> void:
	var view: MapView = _view_with_news()
	view.state.set_controller(_city(view, "Warsaw"), "DEU")
	await wait_process_frames(2)
	assert_eq(_page_text(view, "Headline"), "Warsaw falls to Germany")
	assert_string_starts_with(_page_text(view, "Story/Text"), "The capital of Poland is in the hands of Germany.")


func test_a_page_that_had_to_wait_tells_how_it_was_then() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("NLD")
	view._on_date_pressed()
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	await wait_process_frames(2)
	_netherlands_falls(view)
	await wait_process_frames(2)
	var war: Array = view._headlines.filter(func(note: Dictionary) -> bool: return note["type"] == "war")
	assert_eq(view._press.stories(war)[0]["lines"][1], "The Netherlands is on the side of France, the United Kingdom and Poland.")


func test_turning_front_pages_off_also_drops_the_one_that_waits() -> void:
	var view: MapView = _view_with_news()
	view._on_date_pressed()
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	await wait_process_frames(2)
	assert_eq(view._headlines.size(), 1)
	view._news_log.get_node("Paper/Box/Head/FrontPages").pressed.emit()
	view._news_log.close()
	await wait_process_frames(2)
	assert_false(view._front_page.visible)
	assert_eq(view._clock.speed, 3)


func test_front_pages_can_be_turned_off_for_good() -> void:
	var view: MapView = _view_with_news()
	view._on_date_pressed()
	var switch: Button = view._news_log.get_node("Paper/Box/Head/FrontPages")
	assert_eq(switch.text, "Front pages: on")
	switch.pressed.emit()
	assert_eq(switch.text, "Front pages: off")
	view._news_log.close()
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	await wait_process_frames(2)
	assert_false(view._front_page.visible)
	assert_eq(view._clock.speed, 3)
	assert_eq(view.state.news.size(), 1, "it is still in the diary")
	assert_false(FrontPage.wanted(), "also for the next game")


func test_what_the_computer_takes_is_told_once_and_stays_in_the_diary() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("POL")
	view._clock.speed = 0
	await wait_process_frames(2)
	assert_false(view._front_page.visible, "the wars of 1939 were on already")
	var warsaw: int = _city(view, "Warsaw")
	view.state.set_controller(_city(view, "Gdynia"), "DEU")
	assert_eq(view._toast.text, "Lost to the enemy: Gdynia")
	view._show_toast("")
	view.state.set_controller(warsaw, "DEU")
	await wait_process_frames(2)
	assert_eq(view._toast.text, "", "the front page tells it")
	assert_eq(_page_text(view, "Headline"), "Warsaw falls to Germany")
	assert_false(view._front_page.get_node("Paper/Box/Others").visible)
	assert_eq(view.state.news.map(view._news_text), ["Gdynia lost to Germany", "Warsaw, the capital of Poland, falls to Germany"])


## Germany declares war on two neutral countries in one hour.
func _germany_turns_west(view: MapView) -> void:
	view._on_country_picked("NLD")
	view.state.together(func() -> void:
		for target: String in ["BEL", "NLD"]:
			DeclareWarCommand.new("DEU", target).apply(view.state))


func test_two_wars_on_one_day_share_a_front_page() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	_germany_turns_west(view)
	await wait_process_frames(2)
	assert_eq(_page_text(view, "Headline"), "Germany declares war on the Netherlands")
	assert_eq(_page_text(view, "Others"), "Germany declares war on Belgium")
	assert_eq(view._headlines.size(), 0)


func test_without_front_pages_a_declaration_of_war_is_a_message() -> void:
	var path: String = FrontPage.settings_path
	FrontPage.settings_path = "user://test_settings_war.cfg"
	FrontPage.set_wanted(false)
	var view: MapView = _view(Scenario.PATH_1939)
	_germany_turns_west(view)
	assert_eq(view._toast.text, "Germany declares war on Belgium\nGermany declares war on Netherlands")
	view._show_toast("")
	DeclareWarCommand.new("NLD", "ITA").apply(view.state)
	assert_eq(view._toast.text, "", "the player knows")
	DirAccess.remove_absolute(FrontPage.settings_path)
	FrontPage.settings_path = path


func test_without_front_pages_the_fall_of_your_capital_is_a_message() -> void:
	var path: String = FrontPage.settings_path
	FrontPage.settings_path = "user://test_settings_capital.cfg"
	FrontPage.set_wanted(false)
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("POL")
	view.state.set_controller(_city(view, "Warsaw"), "DEU")
	assert_eq(view._toast.text, "Lost to the enemy: Warsaw")
	DirAccess.remove_absolute(FrontPage.settings_path)
	FrontPage.settings_path = path


func test_your_own_capitulation_is_on_the_front_page_over_the_end_screen() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("NLD")
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	_netherlands_falls(view)
	await wait_process_frames(2)
	assert_true(view._front_page.visible)
	assert_true(view.get_node("Ui/EndScreen").visible)
	assert_eq(_page_text(view, "Headline"), "The Netherlands capitulates")
	assert_eq(_page_text(view, "Others"), "Amsterdam falls to Germany\nGermany declares war on the Netherlands")
	assert_eq(view._speed_before, 0)



func test_the_top_bar_keeps_its_width_whatever_the_date() -> void:
	var view: MapView = _view()
	var date: Button = view.get_node("Ui/Hud/Bar/Date")
	var widest := 0.0
	for day: int in 366:
		view.state.hour = day * 24 + 20
		view.get_node("Ui/Hud")._show_date()
		widest = maxf(widest, date.get_minimum_size().x)
		assert_lte(date.get_minimum_size().y, 64.0)
	assert_between(widest, 200.0, date.custom_minimum_size.x)


func test_an_ally_that_gave_up_is_not_counted_with_the_enemy_in_the_battle_message() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("GBR")
	for id: int in view._provinces.ids():
		if view.state.owner_of(id) == "FRA":
			view.state.set_controller(id, "DEU")
	assert_true(view.state.is_defeated("FRA"))
	view._on_events([{"type": "battle_ended", "province": _city(view, "Karlsruhe"), "attackers": ["GBR"], "won": true, "losses": {"FRA": 40.0, "GBR": 80.0, "DEU": 200.0}}] as Array[Dictionary])
	assert_string_ends_with(view._toast.text, "won. Lost 0.8 divisions, the enemy 2.0, France 0.4")


func test_no_panel_runs_under_the_bar_or_off_the_screen(size: Vector2i = use_parameters([Vector2i(1280, 800), Vector2i(2560, 1600)])) -> void:
	var before: Vector2i = get_window().size
	get_window().size = size
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	var state: GameState = view.state
	for tag: String in ["NLD", "BEL", "LUX", "DNK", "CHE"]:
		DeclareWarCommand.new("DEU", tag).apply(state)
	view._headlines.clear()
	var home: int = _city(view, "Opole")
	var target: int = _city(view, "Katowice")
	var mine: Array[int] = []
	for unit_type: String in state.unit_types:
		mine.append(state.add_unit("DEU", home, unit_type))
		mine.append(state.add_unit("DEU", home, unit_type))
		for tag: String in ["POL", "FRA", "GBR"]:
			state.add_unit(tag, target, unit_type)

	state.stockpiles["DEU"] = {"manpower": 9999.0, "steel": 9999.0, "oil": 9999.0}
	for id: int in view._provinces.ids():
		if not state.is_factory(id) or state.owner_of(id) != "DEU":
			continue
		for unit_type: String in state.unit_types:
			BuildUnitCommand.new("DEU", id, unit_type).apply(state)
		view._selected = id
		view._show_selected()
		await wait_process_frames(2)
		assert_true(view._build.visible)
		_assert_clear_of_the_bars(view, view._provinces.get_province(id)["name"])

	AssignArmyCommand.new("DEU", mine).apply(state)
	SetFrontCommand.new("DEU", 1, "POL").apply(state)
	SetPlanCommand.new("DEU", 1, [target]).apply(state)
	state.armies[1]["detached"] = [mine[0]]
	view._selected = 0
	view._pick(mine)
	view._show_selected()
	await wait_process_frames(3)
	assert_true(view._attack.is_visible_in_tree())
	_assert_clear_of_the_bars(view, "army")

	for id: int in mine:
		if not state.unit_types[state.units[id]["type"]]["name"] in ["Artillery", "Armoured cars"]:
			state.set_route(id, PackedInt32Array([home, target]))
			state.units[id]["progress_km"] = state.border_km(home, target)
	state._update_battles()
	view._pick([] as Array[int])
	view._selected = target
	view._show_selected()
	await wait_process_frames(3)
	assert_true(view._battle._buttons.is_visible_in_tree())
	assert_string_starts_with(view._battle._defenders.text, "Poland and 2 allies defend\n")
	assert_eq(view._battle._defenders.text.contains("others"), size.y == 800, "all types where there is room")
	_assert_clear_of_the_bars(view, "battle")
	get_window().size = before


func _assert_clear_of_the_bars(view: MapView, what: String) -> void:
	var screen: Rect2 = view.get_viewport_rect()
	for panel: Control in [view._panel, view._build, view._battle]:
		if not panel.is_visible_in_tree():
			continue
		var rect: Rect2 = panel.get_global_rect()
		assert_true(screen.encloses(rect), "%s: %s at %s on the screen" % [what, panel.name, rect])
		for bar: String in ["Ui/Hud", "Ui/ResourceBar"]:
			assert_false(rect.intersects(view.get_node(bar).get_global_rect()), "%s: %s at %s, %s" % [what, panel.name, rect, bar])


func test_back_closes_one_thing_at_a_time_and_then_saves_and_quits() -> void:
	assert_false(ProjectSettings.get_setting("application/config/quit_on_go_back"), "Godot would quit by itself")
	var view: MapView = _view_with_stack()
	var quits := [0]
	view.quit = func() -> void: quits[0] += 1
	var back: Callable = func() -> void: view._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	DeclareWarCommand.new("NLD", "BEL").apply(view.state)
	view._headlines.clear()
	_choose_army(view, "New army")
	SetFrontCommand.new("NLD", 1, "BEL").apply(view.state)
	view._pick(view.state.armies[1]["units"])
	view._show_selected()
	view._plan.button_pressed = true
	assert_true(view._planning)
	view._clock.speed = 2
	view._on_date_pressed()
	view._confirm.open("Sure?", "", "Yes", func() -> void: fail_test("back is not yes"))

	back.call()
	assert_false(view._confirm.visible)
	assert_true(view._news_log.visible)
	back.call()
	assert_false(view._news_log.visible)
	assert_eq(view._clock.speed, 2, "the time runs on")
	assert_true(view._planning)
	view._army_menu.show_popup()
	back.call()
	assert_false(view._army_menu.get_popup().visible)
	assert_true(view._planning)
	back.call()
	assert_false(view._planning)
	assert_true(view._panel.visible)
	back.call()
	assert_false(view._panel.visible)
	assert_eq(view._units.selected_units, [] as Array[int])
	view._selected = _city(view, "Antwerp")
	view._show_selected()
	back.call()
	assert_false(view._panel.visible)
	assert_eq(quits[0], 0)
	assert_eq(SaveFile.peek(), {})

	back.call()
	assert_eq(quits[0], 1)
	assert_false(SaveFile.peek().is_empty(), "saved")


func test_back_closes_a_front_page() -> void:
	var view: MapView = _view_with_news()
	view.quit = func() -> void: fail_test("the page closes first")
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	await wait_process_frames(2)
	assert_true(view._front_page.visible)
	view._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	assert_false(view._front_page.visible)


func test_back_quits_on_the_start_and_end_screens_without_a_save() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	var quits := [0]
	view.quit = func() -> void: quits[0] += 1
	view._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	assert_eq(quits[0], 1)
	view._on_country_picked("NLD")
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	_netherlands_falls(view)
	view._headlines.clear()
	assert_true(view._end_screen.visible)
	view._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	assert_eq(quits[0], 2)
	assert_eq(SaveFile.peek(), {})


func test_a_message_waits_while_the_diary_or_a_front_page_is_open() -> void:
	var view: MapView = _view_with_news()
	view._show_toast("Still here", 0.3)
	view._on_date_pressed()
	await wait_seconds(0.5)
	assert_true(view._toast.visible, "behind the diary")
	DeclareWarCommand.new("DEU", "NLD").apply(view.state)
	view._news_log.close()
	await wait_seconds(0.5)
	assert_true(view._front_page.visible)
	assert_true(view._toast.visible, "behind the page")
	view._front_page.visible = false
	view._front_page.closed.emit()
	await wait_seconds(0.5)
	assert_false(view._toast.visible)


func test_an_army_whose_guns_open_fire_keeps_its_panel_on_the_screen() -> void:
	var before: Vector2i = get_window().size
	get_window().size = Vector2i(1280, 800)
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	var state: GameState = view.state
	var home: int = _city(view, "Opole")
	var target: int = _city(view, "Katowice")
	var mine: Array[int] = []
	for unit_type: String in state.unit_types:
		mine.append(state.add_unit("DEU", home, unit_type))
		mine.append(state.add_unit("DEU", home, unit_type))
	state.add_unit("POL", target, "infantry")
	AssignArmyCommand.new("DEU", mine).apply(state)
	SetFrontCommand.new("DEU", 1, "POL").apply(state)
	SetPlanCommand.new("DEU", 1, [target]).apply(state)
	state.armies[1]["detached"] = [mine[0]]
	view._pick(mine)
	view._show_selected()
	await wait_process_frames(4)
	assert_gte(view._stack_scroll.size.y, 2.5 * MapView.STACK_ROW_HEIGHT, "room for the divisions")
	var quiet: float = view._panel.size.y
	var guns: Array = mine.filter(func(id: int) -> bool: return state.units[id]["type"] == "artillery")
	for id: int in guns:
		state.units[id]["shelling"] = target
	view._show_selected()
	await wait_process_frames(4)
	assert_string_contains(view._name.text, "shelling Katowice")
	assert_eq(view._panel.size.y, view._panel.get_combined_minimum_size().y, "no empty strip")
	_assert_clear_of_the_bars(view, "shelling")
	for id: int in guns:
		state.units[id]["shelling"] = 0
	view._show_selected()
	await wait_process_frames(4)
	assert_eq(view._panel.size.y, quiet)
	get_window().size = before


func test_the_battle_panel_shrinks_with_its_text() -> void:
	var before: Vector2i = get_window().size
	get_window().size = Vector2i(1280, 800)
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	var state: GameState = view.state
	var mine: Array[int] = []
	for unit_type: String in state.unit_types:
		mine.append(state.add_unit("DEU", _city(view, "Opole"), unit_type))
	AssignArmyCommand.new("DEU", mine).apply(state)
	SetFrontCommand.new("DEU", 1, "POL").apply(state)
	SetPlanCommand.new("DEU", 1, [_city(view, "Katowice")]).apply(state)
	view._pick(mine)
	view._show_selected()
	await wait_process_frames(4)
	var tall: float = view._battle.size.y
	RunPlanCommand.new("DEU", 1, true).apply(state)
	for i: int in 12:
		state.tick()
		await wait_process_frames(4)
		if view._battle.visible:
			assert_eq(view._battle.size.y, view._battle.get_combined_minimum_size().y, "no empty strip at hour %d" % i)
	assert_true(view._battle.visible)
	assert_lt(view._battle.size.y, tall)
	get_window().size = before


func test_the_season_is_shown_and_announced_a_week_ahead() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	var date: Button = view.get_node("Ui/Hud/Bar/Date")
	var snow: Callable = func(layer: String) -> float: return view.get_node(layer).material.get_shader_parameter("snow")
	view.state.hour = 83 * 24 - 1
	view.state.tick()
	assert_eq(date.text, "23 Nov 1939, 00:00\nMud until 1 Dec")
	assert_false(view._toast.text.contains("Winter"))
	view.state.hour = 84 * 24 - 1
	view.state.tick()
	assert_eq(date.text, "24 Nov 1939, 00:00\nWinter in 7 days")
	assert_string_contains(view._toast.text, "Winter in a week\nEveryone 25% slower, recovery at 50%, in mountains at 25%")
	view.state.hour = 91 * 24 - 1
	view._hud._show_date()
	assert_eq(date.text, "30 Nov 1939, 23:00\nWinter in 1 day")
	assert_eq(snow.call("Map"), 0.0)
	view.state.tick()
	assert_eq(date.text, "1 Dec 1939, 00:00\nWinter until 1 Mar")
	assert_string_contains(view._toast.text, "Winter\nEveryone")
	assert_eq(snow.call("Map"), 1.0)
	SkipSeasonCommand.new().apply(view.state)
	assert_eq(date.text, "1 Mar 1940, 00:00\nMud until 1 May")
	assert_eq(view._toast.text, "Mud\nTanks and trucks 20% slower, the rest 10%")
	assert_eq(snow.call("Map"), 0.0)


func test_the_province_panel_counts_the_season_in_the_speeds() -> void:
	var view: MapView = _germany_at("Essen")
	view.state.hour = 30 * 24
	var text: String = view._terrain_text(_city(view, "Poznań"))
	assert_string_contains(text, ", mud")
	assert_string_contains(text, "speed 80%")


func test_a_saved_winter_game_opens_with_snow() -> void:
	var first: MapView = _view(Scenario.PATH_1939)
	first._on_country_picked("DEU")
	first.state.hour = 100 * 24
	SaveFile.write(first.state)
	MapView.resume = true
	var view: MapView = _view(Scenario.PATH_1939)
	assert_eq(view.get_node("Map").material.get_shader_parameter("snow"), 1.0)


func test_choosing_a_country_shows_its_objectives_first() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._start_screen.picked.emit("DEU")
	var log: NewsLog = view.get_node("Ui/NewsLog")
	assert_true(log.visible)
	assert_true(log._goals.visible)
	assert_eq(log._goals.get_node("Title").text, "Objectives: 2 of these 3 win the game")
	assert_eq(log._goals.get_node("List").get_children().map(func(l: Label) -> String: return l.text),
		["Take Warsaw", "Open", "Take Paris", "Open", "Hold the seven German steel provinces on 1 Sep 1940", "7 of 7 held"])
	log.close()
	var denmark: MapView = _view(Scenario.PATH_1939)
	denmark._start_screen.picked.emit("DNK")
	assert_false(denmark.get_node("Ui/NewsLog").visible, "nothing to read")
	denmark._on_date_pressed()
	assert_false(denmark.get_node("Ui/NewsLog/Paper/Box/Goals").visible)


func test_every_objective_has_words_and_fits_the_paper() -> void:
	var expected: Dictionary = {
		"FRA": ["Hold Paris on 1 Sep 1940", "Take Saarbrücken", "Have no more than 5 provinces in enemy hands on 1 Sep 1940"],
		"GBR": ["Keep France independent until 1 Sep 1940", "Take Hamburg, Bremen or Emden", "Keep Belgium independent until 1 Sep 1940"],
		"POL": ["Hold Warsaw on 31 Oct 1939", "Hold at least 10 provinces on 1 Jan 1940", "Take Kaliningrad"],
		"NLD": ["Be independent on 1 Sep 1940", "Hold Amsterdam and The Hague on 1 Sep 1940", "Take a province from a country that attacked you"],
		"BEL": ["Be independent on 1 Sep 1940", "Hold Brussels and Antwerp on 1 Sep 1940", "Take a province from a country that attacked you"],
		"ITA": ["Take Alpes-Maritimes", "Hold at least 60 provinces on 1 Sep 1940", "Have no province in enemy hands on 1 Sep 1940"],
	}
	var view: MapView = _view(Scenario.PATH_1939)
	for tag: String in expected:
		view.state.player = tag
		view._on_date_pressed()
		assert_eq(view._goals.lines().map(func(goal: Dictionary) -> String: return goal["text"]), expected[tag])
		await wait_process_frames(2)
		assert_lte(view.get_node("Ui/NewsLog/Paper").size.x, 760.0)
		view._news_log.close()


func test_an_objective_reached_is_news_and_the_second_wins() -> void:
	var view: MapView = _view(Scenario.PATH_1939)
	view._on_country_picked("DEU")
	view.state.ai_enabled = false
	view.state.set_controller(_city(view, "Warsaw"), "DEU")
	view.state.tick()
	assert_string_contains(view._toast.text, "Objective done: Take Warsaw")
	assert_false(view._end_screen.visible)
	assert_true(view.state.news.map(view._news_text).has("Objective done: Take Warsaw"))
	assert_eq(view._news_place(view.state.news.back()), _city(view, "Berlin"))
	view.state.set_controller(_city(view, "Paris"), "DEU")
	view.state.tick()
	assert_true(view._end_screen.visible)
	assert_eq(view._end_screen.get_node("Panel/Box/Title").text, "Victory")
	assert_eq(view._end_screen.get_node("Panel/Box/Detail").text, "Germany reached its objectives on 1 Sep 1939.\nTake Warsaw\nTake Paris")
	assert_true(view._end_screen.get_node("Panel/Box/KeepPlaying").visible)
	view._end_screen.get_node("Panel/Box/KeepPlaying").pressed.emit()
	view.state.tick()
	assert_false(view._end_screen.visible)
