class_name SaveFile
extends RefCounted
## The one autosave (ADR-021): the whole GameState as JSON, written to a temp file and then renamed, so a
## crash mid-write leaves the previous save intact. Floats are stored as the hex of their 8 bytes, because
## Godot's text-to-number conversion can be one bit off (206.39999999999998 reads as 206.4), and a
## resumed game must play exactly like one that never stopped.

const FLOAT_PREFIX := "#f"

static var path := "user://autosave.json"


static func write(state: GameState) -> void:
	var temp: String = path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		push_warning("autosave failed: %s" % error_string(FileAccess.get_open_error()))
		return
	var written: bool = file.store_string(JSON.stringify(_encode(state.to_dict())))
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
	var data: Variant = _decode(json.data)
	if not data is Dictionary or int(data.get("version", -1)) != GameState.SAVE_VERSION:
		return {}
	return data


static func read(provinces: ProvinceIndex) -> GameState:
	var data: Dictionary = peek()
	return null if data.is_empty() else GameState.from_dict(data, provinces)


static func remove() -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _encode(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			return FLOAT_PREFIX + PackedFloat64Array([value]).to_byte_array().hex_encode()
		TYPE_DICTIONARY:
			var result: Dictionary = {}
			for key: Variant in value:
				result[key] = _encode(value[key])
			return result
		TYPE_ARRAY:
			return (value as Array).map(_encode)
	return value


static func _decode(value: Variant) -> Variant:
	match typeof(value):
		TYPE_STRING:
			if (value as String).begins_with(FLOAT_PREFIX):
				return (value as String).substr(FLOAT_PREFIX.length()).hex_decode().to_float64_array()[0]
		TYPE_DICTIONARY:
			var result: Dictionary = {}
			for key: Variant in value:
				result[key] = _decode(value[key])
			return result
		TYPE_ARRAY:
			return (value as Array).map(_decode)
	return value
