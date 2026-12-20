class_name ProvinceIndex
extends RefCounted
## Province data from provinces.json, looked up by the ID encoded in provinces.png.

var _by_id: Dictionary[int, Dictionary] = {}


static func load_from(path: String) -> ProvinceIndex:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Cannot open %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return null
	var records: Variant = JSON.parse_string(file.get_as_text())
	if not records is Array:
		push_error("%s is not a JSON array of provinces" % path)
		return null
	var index := ProvinceIndex.new()
	for record: Dictionary in records:
		record["id"] = int(record["id"])
		record["neighbours"] = record["neighbours"].map(func(n: float) -> int: return int(n))
		record["position_km"] = Vector2(record["position_km"][0], record["position_km"][1])
		index._by_id[record["id"]] = record
	return index


## ID = R + G×256 with 8-bit channels; 0 is sea.
static func decode_id(color: Color) -> int:
	return color.r8 + color.g8 * 256


func get_province(id: int) -> Dictionary:
	return _by_id.get(id, {})


func ids() -> Array[int]:
	return _by_id.keys()


func size() -> int:
	return _by_id.size()
