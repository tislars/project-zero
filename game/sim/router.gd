class_name Router
extends RefCounted
## Routes over the province neighbour graph (links over water included), built once from provinces.json.
## A* over straight legs between the provinces' `position_km` points. With speeds (terrain -> share of full speed), a leg costs more the slower the
## province it enters.

var _astar := AStar2D.new()
var _positions: Dictionary[int, Vector2] = {}


func _init(provinces: ProvinceIndex, speeds: Dictionary = {}) -> void:
	for id: int in provinces.ids():
		_positions[id] = provinces.get_province(id)["position_km"]
		_astar.add_point(id, _positions[id], 1.0 / speeds.get(provinces.get_province(id)["terrain"], 1.0))
	for id: int in provinces.ids():
		for other: int in provinces.get_province(id)["neighbours"]:
			if _astar.has_point(other) and not _astar.are_points_connected(id, other):
				_astar.connect_points(id, other)


## The provinces in order, both ends included; empty when there is no route or an ID is unknown.
## Closed provinces can't be passed through or entered.
func route(from: int, to: int, closed: PackedInt32Array = PackedInt32Array()) -> PackedInt32Array:
	if not _astar.has_point(from) or not _astar.has_point(to):
		return PackedInt32Array()
	for id: int in closed:
		_astar.set_point_disabled(id, true)
	var path := PackedInt32Array(Array(_astar.get_id_path(from, to)))
	for id: int in closed:
		_astar.set_point_disabled(id, false)
	return path


func route_km(path: PackedInt32Array) -> float:
	var km := 0.0
	for i: int in range(1, path.size()):
		km += _positions[path[i - 1]].distance_to(_positions[path[i]])
	return km
