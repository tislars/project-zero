class_name SaveFile
extends RefCounted
## The one autosave (ADR-021): the whole GameState as JSON, written to a temp file and then renamed, so a
## crash mid-write leaves the previous save intact.

static var path := "user://autosave.json"


static func write(state: GameState) -> void:
	var temp: String = path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		push_warning("autosave failed: %s" % error_string(FileAccess.get_open_error()))
		return
	var written: bool = file.store_string(state.to_json())
	file.close()
	if not written:
		push_warning("autosave failed while writing; the previous save is kept")
		DirAccess.remove_absolute(temp)
		return
	var renamed: Error = DirAccess.rename_absolute(temp, path)
	if renamed != OK:
		push_warning("autosave failed to replace the save: %s" % error_string(renamed))


## The saved game's raw data, or {} when there is none or it is from another save version.
static func peek() -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	var data: Variant = json.data
	if not data is Dictionary or int(data.get("version", -1)) != GameState.SAVE_VERSION:
		return {}
	return data


static func read(provinces: ProvinceIndex) -> GameState:
	var data: Dictionary = peek()
	return null if data.is_empty() else GameState.from_dict(data, provinces)


static func remove() -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
