extends SceneTree
## Scene for the look options: Germany against Poland and France, a few days in, seen at three zooms.
func _initialize() -> void:
	root.size = Vector2i(1600, 1000)
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		args[a.trim_prefix("--").get_slice("=", 0)] = a.get_slice("=", 1)
	var v: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(v)
	await process_frame
	var view: Node = v if v is MapView else v.find_children("*", "MapView", true, false)[0]
	await process_frame
	view._on_country_picked("DEU")
	var s: GameState = view.state
	var names: Dictionary = {}
	for id: int in view._provinces.ids():
		names[view._provinces.get_province(id)["name"]] = id
	var mine: Array = s.units.keys().filter(func(id: int) -> bool: return s.units[id]["owner"] == "DEU")
	AssignArmyCommand.new("DEU", mine).apply(s)
	var army: int = s.army_of(mine[0])
	SetFrontCommand.new("DEU", army, "POL").apply(s)
	var days: int = int(args.get("days", "8"))
	for i: int in days * 24:
		if i % 24 == 0:
			BuildUnitCommand.new("DEU", s.capitals["DEU"], ["infantry", "armour", "artillery"][(i / 24) % 3]).apply(s)
			if s.armies.has(army) and not s.armies[army]["attacking"]:
				var targets: Array = s.provinces_controlled_by("POL").filter(func(p: int) -> bool: return s.neighbours(p).any(func(n: int) -> bool: return s.controller_of(n) == "DEU"))
				SetPlanCommand.new("DEU", army, targets.slice(0, 1)).apply(s)
				RunPlanCommand.new("DEU", army, true).apply(s)
		if i >= 24 and i % 6 == 0:
			for u: int in s.units.keys():
				var here: int = s.units[u]["province"]
				var from: Vector2 = MapUnits.map_point(view._provinces.get_province(here))
				if s.units[u]["owner"] != "DEU" or not s.is_idle(u) or from.x < 2500 or from.y < 1550:
					continue
				for n: int in s.neighbours(here):
					if s.controller_of(n) == "POL":
						MoveUnitCommand.new(u, n).apply(s)
						break
		s.tick()
	view._headlines.clear()
	view._resources.refresh()
	view._army_bar.refresh()
	print("READY ", Time.get_ticks_msec())
	print("BATTLES ", s.battle_provinces().map(func(p: int) -> String: return view._provinces.get_province(p)["name"]))
	for shot: Array in [["far", "Berlin", 0.4, Vector2(-450, 330)], ["mid", "Wrocław", 0.62, Vector2(60, -30)], ["near", "Wrocław", 1.35, Vector2(130, -20)], ["close", "Kalisz", 2.2, Vector2(-60, -10)]]:
		var at: Vector2 = MapUnits.map_point(view._provinces.get_province(names[shot[1]])) + shot[3]
		view._camera.focus(at, shot[2])
		if shot[0] == "near":
			view._on_tapped(MapUnits.map_point(view._provinces.get_province(names["Wrocław"])))
		view._front_page.visible = false
		view._toast.visible = false
		view._clock.speed = 1
		for i: int in 3:
			await process_frame
		view._front_page.visible = false
		view._toast.visible = false
		await RenderingServer.frame_post_draw
		print(shot[0], " ", Time.get_ticks_msec())
		root.get_texture().get_image().save_png("%s/%s.png" % [args["out"], shot[0]])
	quit()
