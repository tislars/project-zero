extends GutTest

const FIXTURE := "res://tests/fixtures/provinces_small.json"
const PROVINCES_JSON := "res://data/provinces.json"
const PROVINCES_PNG := "res://data/provinces.png"


func test_decode_id_from_red_and_green() -> void:
	assert_eq(ProvinceIndex.decode_id(Color8(0, 0, 0)), 0)
	assert_eq(ProvinceIndex.decode_id(Color8(1, 0, 0)), 1)
	assert_eq(ProvinceIndex.decode_id(Color8(44, 1, 0)), 300)
	assert_eq(ProvinceIndex.decode_id(Color8(255, 255, 0)), 65535)


func test_load_gives_provinces_by_int_id() -> void:
	var index: ProvinceIndex = ProvinceIndex.load_from(FIXTURE)
	assert_eq(index.size(), 2)
	assert_eq(index.get_province(300)["name"], "Bravo")
	assert_eq(index.get_province(1)["neighbours"], [2])


func test_position_km_becomes_a_vector() -> void:
	var index: ProvinceIndex = ProvinceIndex.load_from(FIXTURE)
	assert_eq(index.get_province(1)["position_km"], Vector2(3900.5, 3200.0))


func test_unknown_id_gives_empty_dictionary() -> void:
	var index: ProvinceIndex = ProvinceIndex.load_from(FIXTURE)
	assert_eq(index.get_province(0), {})
	assert_eq(index.get_province(7), {})


func test_missing_file_gives_null() -> void:
	assert_null(ProvinceIndex.load_from("res://tests/fixtures/nope.json"))
	assert_push_error("Cannot open")


func test_every_centroid_pixel_decodes_to_its_own_province() -> void:
	var index: ProvinceIndex = ProvinceIndex.load_from(PROVINCES_JSON)
	var image: Image = load(PROVINCES_PNG).get_image()
	assert_gt(index.size(), 0)
	var wrong: Array[int] = []
	for id: int in index.ids():
		var centroid: Array = index.get_province(id)["centroid"]
		if ProvinceIndex.decode_id(image.get_pixel(centroid[0], centroid[1])) != id:
			wrong.append(id)
	assert_eq(wrong, [] as Array[int])
