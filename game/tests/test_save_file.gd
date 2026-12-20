extends GutTest

const FIXTURE := "res://tests/fixtures/route_graph.json"


func before_each() -> void:
	SaveFile.path = "user://test_autosave.json"
	SaveFile.remove()


func after_each() -> void:
	SaveFile.remove()


func _state() -> GameState:
	var state := GameState.create(ProvinceIndex.load_from(FIXTURE), ["NLD", "BEL"] as Array[String])
	state.player = "NLD"
	SpawnUnitCommand.new("NLD", 1).apply(state)
	for i: int in 30:
		state.tick()
	return state


func test_a_saved_game_reads_back_the_same() -> void:
	var state: GameState = _state()
	SaveFile.write(state)
	assert_false(FileAccess.file_exists(SaveFile.path + ".tmp"), "the temp file was renamed")
	assert_eq(SaveFile.read(ProvinceIndex.load_from(FIXTURE)).to_json(), state.to_json())


func test_no_save_reads_as_nothing() -> void:
	assert_eq(SaveFile.peek(), {})
	assert_null(SaveFile.read(ProvinceIndex.load_from(FIXTURE)))


func test_a_save_of_another_version_is_ignored() -> void:
	var data: Dictionary = _state().to_dict()
	data["version"] = GameState.SAVE_VERSION - 1
	var file := FileAccess.open(SaveFile.path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	assert_eq(SaveFile.peek(), {})
	assert_null(SaveFile.read(ProvinceIndex.load_from(FIXTURE)))


func test_a_broken_save_is_ignored() -> void:
	var file := FileAccess.open(SaveFile.path, FileAccess.WRITE)
	file.store_string("{not json")
	file.close()
	assert_eq(SaveFile.peek(), {})
