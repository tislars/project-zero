extends GutTest

const KM_PER_HOUR := 40.0 / 24.0  # infantry

const FIXTURE := "res://tests/fixtures/route_graph.json"


func _units(state: GameState) -> MapUnits:
	var units := MapUnits.new()
	units.state = state
	units.ui_scale = 1.0
	add_child_autofree(units)
	units.setup(ProvinceIndex.load_from(FIXTURE), {"NLD": Color.ORANGE, "BEL": Color.YELLOW} as Dictionary[String, Color])
	return units


func _state() -> GameState:
	return GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])


func _point(province: int) -> Vector2:
	return MapUnits.map_point(ProvinceIndex.load_from(FIXTURE).get_province(province))


func test_units_in_one_province_stack_per_owner() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	for i: int in 3:
		SpawnUnitCommand.new("NLD", 1).apply(state)
	SpawnUnitCommand.new("BEL", 1).apply(state)
	var counters: Array[Dictionary] = units.layout(_point(1), 1.0, Vector2(800, 600), 0.0)
	assert_eq(counters.size(), 2)
	assert_eq(counters[0]["units"], [1, 2, 3])
	assert_eq(counters[1]["units"], [4])
	assert_eq(counters[0]["rect"].get_center(), Vector2(400, 300), "stands on the province point")
	assert_false(counters[0]["rect"].intersects(counters[1]["rect"]), "owners side by side")


func test_mixed_owners_in_one_province_keep_one_stack_each() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	SpawnUnitCommand.new("NLD", 1).apply(state)
	SpawnUnitCommand.new("BEL", 1).apply(state)
	SpawnUnitCommand.new("NLD", 1).apply(state)
	var counters: Array[Dictionary] = units.layout(_point(1), 1.0, Vector2(800, 600), 0.0)
	assert_eq(counters.size(), 2)
	assert_eq(counters[0]["units"], [1, 3])
	assert_eq(counters[1]["units"], [2])


func test_a_marching_counter_slides_along_its_leg() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	SpawnUnitCommand.new("NLD", 1).apply(state)
	MoveUnitCommand.new(1, 3).apply(state)
	var from: Vector2 = _point(1)
	var to: Vector2 = _point(3)
	var leg: float = Vector2(100, -10).length()
	for i: int in 10:
		state.tick()
	var at: Vector2 = units.layout(from, 8.0, Vector2(800, 600), 0.5)[0]["map"]  # so close that nothing makes room at the border yet
	assert_almost_eq(at.distance_to(from) / from.distance_to(to), 10.5 * KM_PER_HOUR / leg, 0.001)


func test_counters_off_screen_are_skipped() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	SpawnUnitCommand.new("NLD", 1).apply(state)
	assert_eq(units.layout(_point(1) + Vector2(5000, 0), 1.0, Vector2(800, 600), 0.0).size(), 0)


func test_placing_a_hundred_counters_is_fast() -> void:
	var provinces: ProvinceIndex = ProvinceIndex.load_from("res://data/provinces.json")
	var state := GameState.create(provinces, ["NLD", "FRA"] as Array[String])
	var units := MapUnits.new()
	units.state = state
	add_child_autofree(units)
	units.setup(provinces, {} as Dictionary[String, Color])
	var ids: Array[int] = provinces.ids()
	for i: int in 100:
		SpawnUnitCommand.new("NLD" if i % 2 else "FRA", ids[i * 3]).apply(state)
	for id: int in range(1, 101, 2):
		MoveUnitCommand.new(id, ids[(id * 7) % ids.size()]).apply(state)
	# The fastest of several runs: the code's cost, without the noise of a busy host.
	var best_us := 1 << 30
	for i: int in 30:
		var start: int = Time.get_ticks_usec()
		units.layout(Vector2(2048, 1400), 0.5, Vector2(1280, 800), 0.5)
		best_us = mini(best_us, Time.get_ticks_usec() - start)
	# The budget is 1 ms on an idle gemstone; a busy host slows the reference work just as much.
	var load_factor: float = HostLoad.factor()
	gut.p("100 counters: %.3f ms, host load x%.2f" % [best_us / 1000.0, load_factor])
	assert_lt(best_us / 1000.0, 1.0 * load_factor)


func test_an_attacking_counter_stands_at_the_front_line() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	state.set_owner(3, "BEL")
	state.set_controller(3, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	SpawnUnitCommand.new("NLD", 1).apply(state)
	SpawnUnitCommand.new("BEL", 3).apply(state)
	MoveUnitCommand.new(1, 3).apply(state)
	state.units[1]["progress_km"] = 100.4
	state.tick()
	assert_true(state.in_battle(1))
	var attacker: Dictionary = units.layout(_point(1), 1.5, Vector2(800, 600), 0.5).filter(func(c: Dictionary) -> bool: return c["owner"] == "NLD")[0]
	var gap: float = MapUnits.front_gap(_point(3) - _point(1), 1.5, 1.0)
	assert_almost_eq(attacker["map"].distance_to(_point(3)), gap, 0.01, "just short of the defenders")
	assert_almost_eq((attacker["map"] - _point(3)).angle(), (_point(1) - _point(3)).angle(), 0.001, "on the side it came from")
	assert_eq(state.battle_provinces(), [3] as Array[int])


func test_an_attacker_never_jumps_at_the_enemy_when_it_breaks_off() -> void:
	for zoom: float in [0.3, 1.0, 4.0]:
		var state: GameState = _state()
		var units: MapUnits = _units(state)
		state.set_owner(3, "BEL")
		state.set_controller(3, "BEL")
		DeclareWarCommand.new("NLD", "BEL").apply(state)
		SpawnUnitCommand.new("NLD", 1).apply(state)
		SpawnUnitCommand.new("BEL", 3).apply(state)
		MoveUnitCommand.new(1, 3).apply(state)
		while not state.battle_at(3):
			state.tick()
		var away: Callable = func(fraction: float) -> float:
			var mine: Array = units.layout(_point(1), zoom, Vector2(800, 600), fraction).filter(func(c: Dictionary) -> bool: return c["owner"] == "NLD")
			return mine[0]["map"].distance_to(_point(3))
		var fighting: float = away.call(0.9)
		assert_gte(fighting + 0.01, _point(1).distance_to(_point(3)) / 2.0, "zoom %s: on its own side" % zoom)
		MoveUnitCommand.new(1, 1).apply(state)
		assert_almost_eq(away.call(0.0), fighting, 0.01, "zoom %s: it turns round on the spot" % zoom)
		state.tick()
		assert_gte(away.call(0.0) + 0.01, fighting, "zoom %s" % zoom)


func test_two_divisions_that_attack_each_other_both_show() -> void:
	for zoom: float in [0.3, 1.0, 2.0, 4.0, 8.0]:
		var state: GameState = _state()
		var units: MapUnits = _units(state)
		state.set_owner(3, "BEL")
		state.set_controller(3, "BEL")
		DeclareWarCommand.new("NLD", "BEL").apply(state)
		SpawnUnitCommand.new("NLD", 1).apply(state)
		SpawnUnitCommand.new("BEL", 3).apply(state)
		MoveUnitCommand.new(1, 3).apply(state)
		MoveUnitCommand.new(2, 1).apply(state)
		while not (state.attacking(1) and state.attacking(2)):
			state.tick()
		var middle: Vector2 = (_point(1) + _point(3)) / 2.0
		var both: Array[Dictionary] = units.layout(middle, zoom, Vector2(800, 600), 0.5)
		assert_eq(both.size(), 2)
		if zoom >= 1.0:  # further out even the cities' counters overlap
			assert_false(both[0]["rect"].intersects(both[1]["rect"]), "zoom %s" % zoom)
		assert_lt(both[0]["map"].distance_to(_point(1)), both[1]["map"].distance_to(_point(1)), "zoom %s: each on its own side" % zoom)


func test_a_counter_never_jumps_on_its_way_through_a_battle() -> void:
	for zoom: float in [3.0, 4.0, 8.0]:  # the road here is half as long as most; further out there is no room on it
		var state: GameState = _state()
		var units: MapUnits = _units(state)
		state.set_owner(3, "BEL")
		state.set_controller(3, "BEL")
		DeclareWarCommand.new("NLD", "BEL").apply(state)
		for i: int in 3:
			SpawnUnitCommand.new("NLD", 1).apply(state)
			MoveUnitCommand.new(i + 1, 3).apply(state)
		SpawnUnitCommand.new("BEL", 3).apply(state)
		var last: Vector2 = _point(1)
		var hours := 0
		while state.controller_of(3) == "BEL":
			for fraction: float in [0.0, 0.5, 0.999]:
				var at: Vector2 = units.layout(_point(1), zoom, Vector2(4000, 3000), fraction)[0]["map"]
				assert_lt(at.distance_to(last), 0.75, "zoom %s, hour %d: at most 1.5 times its pace" % [zoom, state.hour])
				last = at
			state.tick()
			hours += 1
		assert_gt(hours, 60, "it marched, fought and marched on")


func test_divisions_attacking_along_one_leg_share_a_counter() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	state.set_owner(3, "BEL")
	state.set_controller(3, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	SpawnUnitCommand.new("NLD", 1).apply(state)
	SpawnUnitCommand.new("NLD", 1).apply(state)
	SpawnUnitCommand.new("BEL", 3).apply(state)
	for id: int in [1, 2]:
		MoveUnitCommand.new(id, 3).apply(state)
		state.units[id]["progress_km"] = 100.4
	state.tick()
	var attackers: Array[Dictionary] = units.layout(_point(1), 1.0, Vector2(800, 600), 0.5).filter(func(c: Dictionary) -> bool: return c["owner"] == "NLD")
	assert_eq(attackers.size(), 1)
	assert_eq(attackers[0]["units"], [1, 2])


func test_a_stack_shows_the_type_with_the_most_attack_power() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	state.add_unit("NLD", 1, "infantry")
	state.add_unit("NLD", 1, "armour")
	assert_eq(units.shown_type([1, 2]), "armour")
	for i: int in 2:
		state.add_unit("NLD", 1, "infantry")
	assert_eq(units.shown_type([1, 2, 3, 4]), "infantry")


func test_a_stack_in_battle_shows_the_type_that_counts_against_the_enemy() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	state.set_owner(3, "BEL")
	state.set_controller(3, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	state.add_unit("BEL", 3, "infantry")
	state.add_unit("BEL", 3, "anti_tank")
	state.add_unit("NLD", 1, "armour")
	assert_eq(units.shown_type([1, 2]), "infantry", "nobody attacks it")
	MoveUnitCommand.new(3, 3).apply(state)
	state.units[3]["progress_km"] = 100.4
	state.tick()
	assert_eq(units.shown_type([1, 2]), "anti_tank")


func test_figures_face_where_they_go_or_fight() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	state.set_owner(3, "BEL")
	state.set_controller(3, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	SpawnUnitCommand.new("NLD", 1).apply(state)
	SpawnUnitCommand.new("BEL", 3).apply(state)
	var attackers: Dictionary[int, Vector2] = {3: _point(1)}
	assert_lt(_point(1).x, _point(3).x)
	assert_false(units.faces_left({"units": [1], "map": _point(1)}, {} as Dictionary[int, Vector2]), "standing")
	MoveUnitCommand.new(1, 3).apply(state)
	assert_false(units.faces_left({"units": [1], "map": _point(1)}, attackers), "to its target")
	assert_true(units.faces_left({"units": [2], "map": _point(3)}, attackers), "to its attacker")
	state.units[1]["route"] = []
	state.units[1]["back_from"] = 3
	state.units[1]["progress_km"] = -10.0
	assert_true(units.faces_left({"units": [1], "map": _point(3)}, attackers), "on its way back")


func test_every_unit_type_has_its_sprites() -> void:
	var cells: Vector2 = MapUnits.ART.get_size() / (MapUnits.CELL * MapUnits.ART_SCALE)
	for cell: String in MapUnits.CELLS:
		assert_true(Rect2(Vector2.ZERO, cells).has_point(MapUnits.CELLS[cell]), cell)
	for type: String in _state().unit_types:
		assert_has(MapUnits.CELLS, type + "_symbol")
		assert_has(MapUnits.FLASH_SIZES, type)
		for country: String in ["DEU", "POL", "FRA", "GBR", "NLD"]:
			var figure: String = MapUnits.figure(country, type)
			var firing: String = figure + "_fire" if MapUnits.CELLS.has(figure + "_fire") else figure
			assert_has(MapUnits.CELLS, figure)
			assert_has(MapUnits.MUZZLES, firing)


func test_every_country_has_miniatures_and_four_have_their_own() -> void:
	var own: Array = ["DEU", "POL", "FRA", "GBR"].map(func(country: String) -> String: return MapUnits.figure(country, "infantry"))
	assert_eq(own, ["DEU_infantry", "POL_infantry", "FRA_infantry", "GBR_infantry"])
	for country: String in _countries():
		assert_has(MapUnits.CELLS, MapUnits.figure(country, "armour"), country)


func test_miniatures_grow_with_the_zoom_and_cards_do_not() -> void:
	assert_eq(MapUnits.size_at(0.3, 1.0), MapUnits.size_at(0.6, 1.0))
	assert_lt(MapUnits.size_at(1.0, 1.0).x, MapUnits.size_at(1.6, 1.0).x)
	assert_eq(MapUnits.size_at(4.0, 1.0), MapUnits.size_at(8.0, 1.0), "up to a limit")
	assert_almost_eq(MapUnits.size_at(2.0, 2.0).x, MapUnits.size_at(1.0, 1.0).x * 2.0, 0.01, "the same on a denser screen")


func test_battles_stand_still_while_paused() -> void:
	var view: MapView = load("res://view/map_view.tscn").instantiate()
	view.scenario = ""
	add_child_autofree(view)
	var units: MapUnits = view.get_node("Ui/Units")
	units._process(0.5)
	assert_eq(units._battle_time, 0.0)
	for speed: int in [1, 5]:
		view._clock.speed = speed
		var before: float = units._battle_time
		units._process(0.5)
		assert_almost_eq(units._battle_time - before, 0.5, 0.001, "the same pace at every game speed")


func test_a_targets_number_leaves_the_counter_and_its_signs_free() -> void:
	var units: MapUnits = _units(_state())
	for zoom: float in [0.3, 1.0, 4.0]:
		var corner: Vector2 = -units.counter_size(zoom) / 2.0  # the scouts' eye stands on it, behind a figure that faces right
		assert_gt(units.target_offset(zoom).distance_to(corner), MapUnits.TARGET_RADIUS + 2.5 + 11.0, "zoom %s" % zoom)


func test_firing_guns_show_on_top_and_face_their_target() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	state.set_owner(3, "BEL")
	state.set_controller(3, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	for type: String in ["armour", "infantry", "artillery"]:
		state.add_unit("NLD", 1, type)
	state.add_unit("BEL", 3, "artillery")
	var none: Dictionary[int, Vector2] = {}
	assert_ne(units.shown_type([1, 2, 3]), "artillery")
	MoveUnitCommand.new(3, 3).apply(state)
	assert_eq(units.shown_type([1, 2, 3]), "artillery")
	assert_false(units.faces_left({"units": [1, 2, 3], "map": _point(1)}, none))
	assert_true(units.faces_left({"units": [4], "map": _point(3)}, none), "it shoots back")
	MoveUnitCommand.new(3, 1).apply(state)
	assert_ne(units.shown_type([1, 2, 3]), "artillery", "until they get another order")
	MoveUnitCommand.new(3, 3).apply(state)
	state._wars.clear()
	state.tick()
	assert_ne(units.shown_type([1, 2, 3]), "artillery", "or an hour changes it")


func test_a_shell_flies_from_the_gun_to_its_target_in_an_arc() -> void:
	var arc: PackedVector2Array = MapUnits.fire_arc(Vector2(10, 50), Vector2(210, 50))
	assert_eq([arc[0], arc[-1]], [Vector2(10, 50), Vector2(210, 50)])
	assert_lt(arc[arc.size() / 2].y, 20.0)


func test_scouts_stand_beside_the_enemy_whose_province_they_are_in() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	state.set_owner(3, "BEL")
	state.set_controller(3, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	state.add_unit("NLD", 3, "armoured_car")
	state.add_unit("BEL", 3)
	var counters: Array[Dictionary] = units.layout(_point(3), 1.0, Vector2(800, 600), 0.0)
	assert_eq(counters.map(func(c: Dictionary) -> Array: return c["units"]), [[2], [1]])
	assert_eq(counters[0]["rect"].get_center(), Vector2(400, 300), "those that hold it stay in the middle")
	assert_false(counters[0]["rect"].intersects(counters[1]["rect"]))


func test_scouts_do_not_stop_at_the_border_like_attackers() -> void:
	var state: GameState = _state()
	var units: MapUnits = _units(state)
	state.set_owner(3, "BEL")
	state.set_controller(3, "BEL")
	DeclareWarCommand.new("NLD", "BEL").apply(state)
	state.add_unit("NLD", 1, "armoured_car")
	state.add_unit("BEL", 3)
	MoveUnitCommand.new(1, 3).apply(state)
	state.units[1]["progress_km"] = 95.0
	var counters: Array[Dictionary] = units.layout(_point(3), 1.0, Vector2(800, 600), 0.0)
	assert_lt((counters[0]["map"] as Vector2).distance_to(_point(3)), MapUnits.size_at(1.0, 1.0).x)


func _countries() -> Array:
	var facts: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json"))
	return facts.map(func(country: Dictionary) -> String: return country["tag"])


func test_counters_a_front_gap_apart_do_not_touch() -> void:
	for zoom: float in [0.4, 1.0, 3.0]:
		var extent: Vector2 = MapUnits.size_at(zoom, 1.0)
		for degrees: int in range(0, 360, 15):
			var way := Vector2.from_angle(deg_to_rad(degrees))
			var other: Vector2 = way * MapUnits.front_gap(way, zoom, 1.0) * zoom
			assert_false(Rect2(-extent / 2.0, extent).intersects(Rect2(other - extent / 2.0, extent)), "zoom %s, %d degrees" % [zoom, degrees])


func test_a_miniature_in_front_covers_and_takes_the_tap_from_the_one_behind() -> void:
	var units: MapUnits = _units(_state())
	var near := {"rect": Rect2(0, 40, 60, 20)}
	var far := {"rect": Rect2(10, 10, 60, 20)}
	assert_eq(units.back_to_front([near, far] as Array[Dictionary], true), [far, near] as Array[Dictionary])
	assert_eq(units.back_to_front([near, far] as Array[Dictionary], false), [near, far] as Array[Dictionary], "cards keep their order")


func _with_camera(units: MapUnits) -> MapUnits:
	units.camera = autofree(MapCamera.new())
	units.clock = autofree(GameClock.new())
	units.clock.state = units.state
	return units


## Two counters close together, the second a little further down the screen.
func _north_and_south(units: MapUnits, state: GameState) -> Array[Dictionary]:
	state.add_unit("NLD", 1)
	state.add_unit("BEL", 3)
	units._points[1] = Vector2(100, 100)
	units._points[3] = Vector2(100, 125)
	units.camera.position = Vector2(100, 110)
	units.camera.zoom = Vector2(1.5, 1.5)
	return units.back_to_front(units.layout(units.camera.position, 1.5, units.size, 0.0), true)


func test_a_tap_takes_the_figure_on_top_and_a_tag_its_own() -> void:
	var state: GameState = _state()
	var units: MapUnits = _with_camera(_units(state))
	units.size = Vector2(800, 600)
	var counters: Array[Dictionary] = _north_and_south(units, state)
	var behind: Dictionary = counters[0]
	var front: Dictionary = counters[1]
	assert_eq([behind["units"], front["units"]], [[1], [2]])
	var behind_base: Rect2 = behind["rect"]
	var head := Vector2(behind_base.get_center().x + 26.0, behind_base.get_center().y + 4.0)
	assert_true(units._figure_rect(front["rect"]).has_point(head) and not units._tag_rect(behind_base).has_point(head))
	assert_eq(units.counter_at(head)["units"], [2], "the head in front, not the base behind it")
	assert_eq(units.counter_at(units._tag_rect(behind_base).get_center())["units"], [1], "its tag lies on top")
	assert_eq(units.counter_at(units._tag_rect(front["rect"]).get_center())["units"], [2])


func test_a_plan_arrow_ends_clear_of_a_miniature() -> void:
	var state: GameState = _state()
	var units: MapUnits = _with_camera(_units(state))
	units.camera.zoom = Vector2(2, 2)
	assert_eq(MapUnits.occupied(state).keys(), [])
	state.add_unit("BEL", 3)
	assert_eq(MapUnits.occupied(state).keys(), [3])
	assert_gt(units.edge(Vector2.UP, true), units.edge(Vector2.UP, false))
	assert_gt(units.edge(Vector2.UP, true), MapUnits.reach_above(2.0, 1.0))
	assert_gt(units.edge(Vector2.DOWN, true), MapUnits.reach_below(2.0, 1.0))
	assert_gt(units.edge(Vector2.RIGHT, true), units.counter_size(2.0).x / 2.0)


func test_a_counter_that_would_jump_glides() -> void:
	var units: MapUnits = _with_camera(_units(_state()))
	var counter: Callable = func(x: float) -> Array[Dictionary]:
		return [{"units": [1], "map": Vector2(x, 0), "rect": Rect2(x * 2.0, 0, 100, 40)}]
	units._glide(counter.call(0.0), 2.0)
	units._last_seen[1] = {"map": Vector2.ZERO}
	var after: Array[Dictionary] = counter.call(20.0)
	units._glide(after, 2.0)
	assert_eq(after[0]["rect"].position, Vector2.ZERO, "still where it was")
	units._last_seen[1] = {"map": Vector2(20, 0)}
	units.camera.zoom = Vector2(2, 2)
	units._process(MapUnits.GLIDE_SECONDS)
	after = counter.call(20.0)
	units._glide(after, 2.0)
	assert_between(after[0]["rect"].position.x, 10.0, 39.0, "on its way")
	units._process(5.0)
	after = counter.call(20.0)
	units._glide(after, 2.0)
	assert_eq(after[0]["rect"].position.x, 40.0, "there")
	after = counter.call(30.0)
	units._last_zoom = 1.0
	units._glide(after, 2.0)
	assert_eq(after[0]["rect"].position.x, 60.0, "zooming moves no counter")
