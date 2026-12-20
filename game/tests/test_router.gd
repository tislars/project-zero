extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"


func _router() -> Router:
	return Router.new(ProvinceIndex.load_from(FIXTURE))


func test_takes_the_shortest_route() -> void:
	assert_eq(_router().route(1, 4), PackedInt32Array([1, 3, 4]))


func test_route_to_itself_is_just_that_province() -> void:
	assert_eq(_router().route(2, 2), PackedInt32Array([2]))


func test_no_route_or_unknown_province_gives_empty() -> void:
	var router: Router = _router()
	assert_eq(router.route(1, 5), PackedInt32Array())
	assert_eq(router.route(1, 99), PackedInt32Array())
	assert_eq(router.route(99, 1), PackedInt32Array())


func test_route_km_sums_the_straight_legs() -> void:
	var router: Router = _router()
	assert_almost_eq(router.route_km(PackedInt32Array([1, 3, 4])), Vector2(100, -10).length() * 2.0, 0.001)
	assert_eq(router.route_km(PackedInt32Array([2])), 0.0)


func test_amsterdam_to_paris_goes_through_the_low_countries() -> void:
	var provinces: ProvinceIndex = ProvinceIndex.load_from("res://data/provinces.json")
	var router := Router.new(provinces)
	var route: PackedInt32Array = router.route(_city(provinces, "Amsterdam"), _city(provinces, "Paris"))
	var km: float = router.route_km(route)
	assert_between(km, 430.0, 520.0)
	assert_true(Array(route).any(func(id: int) -> bool: return provinces.get_province(id)["country_1939"] == "BEL"))


func test_a_route_across_the_map_is_fast() -> void:
	var provinces: ProvinceIndex = ProvinceIndex.load_from("res://data/provinces.json")
	var router := Router.new(provinces)
	var from: int = _city(provinces, "Lisbon")
	var to: int = _city(provinces, "Warsaw")
	var start: int = Time.get_ticks_usec()
	for i: int in 10:
		router.route(from, to)
	var each_ms: float = (Time.get_ticks_usec() - start) / 10.0 / 1000.0
	gut.p("route() Lisbon-Warsaw %.2f ms" % each_ms)
	assert_false(router.route(from, to).is_empty())
	assert_lt(each_ms, 2.0)


func _city(provinces: ProvinceIndex, name: String) -> int:
	for id: int in provinces.ids():
		var city: Variant = provinces.get_province(id)["city"]
		if city is Dictionary and city["name"] == name:
			return id
	return 0
