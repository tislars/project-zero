extends GutTest


func test_main_scene_is_set() -> void:
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), "res://main.tscn")
