extends GutTest


func test_provinces_carry_resources_and_factories() -> void:
	var provinces := ProvinceIndex.load_from("res://data/provinces.json")
	var essen: Dictionary = {}
	var katowice: Dictionary = {}
	for id: int in provinces.ids():
		if provinces.get_province(id)["name"] == "Essen":
			essen = provinces.get_province(id)
		if provinces.get_province(id)["name"] == "Katowice":
			katowice = provinces.get_province(id)
	assert_eq(katowice["resources"]["steel"], 3.0, "Silesia")
	assert_eq(essen["resources"]["steel"], 3.0)
	assert_gt(essen["resources"]["manpower"], 1.0)
	assert_true(essen["factory"])
	for country: Variant in JSON.parse_string(FileAccess.get_file_as_string("res://data/countries.json")):
		assert_true(provinces.get_province(int(country["capital"]))["factory"], "%s's capital has a factory" % country["tag"])
