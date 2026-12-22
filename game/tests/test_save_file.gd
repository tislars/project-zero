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


## 206.39999999999998, one bit below 206.4: Godot's text-to-number reads it as 206.4, so build it from bytes.
func _just_below_206_4() -> float:
	return "cccccccccccc6940".hex_decode().to_float64_array()[0]


func test_floats_come_back_bit_for_bit() -> void:
	var state: GameState = _state()
	var odd: float = _just_below_206_4()
	assert_ne(odd, 206.4, "the test value really is one bit off")
	state.stockpiles["NLD"] = {"manpower": odd, "steel": 0.0, "oil": 0.0}
	state.units[1]["progress_km"] = odd / 8.0
	SaveFile.write(state)
	var loaded: GameState = SaveFile.read(ProvinceIndex.load_from(FIXTURE))
	assert_true(loaded.stockpile("NLD")["manpower"] == odd)
	assert_true(loaded.units[1]["progress_km"] == odd / 8.0)
	for i: int in 50:
		state.tick()
		loaded.tick()
	assert_eq(loaded.to_json(), state.to_json(), "a resumed game plays exactly like one that never stopped")


## The fixture was written by the M6 preview, whose armies always cover the whole border.
func test_a_save_of_the_m6_preview_loads_with_the_whole_border_as_front() -> void:
	DirAccess.copy_absolute("res://tests/fixtures/save_v14.json", ProjectSettings.globalize_path(SaveFile.path))
	var state: GameState = SaveFile.read(ProvinceIndex.load_from(FIXTURE))
	assert_not_null(state)
	assert_eq(state.armies[1]["front"], "BEL")
	assert_eq(state.armies[1]["plan"], [4])
	assert_eq(Fronts.covered(state, state.armies[1]), [2, 3] as Array[int])
	assert_true(SetFrontCommand.new("NLD", 1, "BEL", [2]).apply(state))
