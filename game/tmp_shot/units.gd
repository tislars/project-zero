extends Node2D

func _ready() -> void:
	var view: MapView = $MapView
	await get_tree().process_frame
	var p: ProvinceIndex = view._provinces
	var find := func(n: String) -> int:
		for id: int in p.ids():
			var c: Variant = p.get_province(id)["city"]
			if c is Dictionary and c["name"] == n: return id
		return 0
	for i in 3: SpawnUnitCommand.new("NLD", find.call("Amsterdam")).apply(view.state)
	SpawnUnitCommand.new("FRA", find.call("Paris")).apply(view.state)
	SpawnUnitCommand.new("DEU", find.call("Berlin")).apply(view.state)
	SpawnUnitCommand.new("POL", find.call("Warsaw")).apply(view.state)
	SpawnUnitCommand.new("BEL", find.call("Brussels")).apply(view.state)
	MoveUnitCommand.new(1, find.call("Paris")).apply(view.state)
	for i in 60: view.state.tick()
	view._units.selected_unit = 1
	view._show_selected()
	view._camera.position = Vector2(1750, 1600); view._camera.zoom = Vector2(0.7, 0.7)
