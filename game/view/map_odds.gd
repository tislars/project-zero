class_name MapOdds
extends Control
## Marks on the map, over the counters: what an attack on a province by the selected divisions, or by the selected
## army's plan, may expect. Also knows where on the screen the battles are.

const FONT_SIZES: Array[int] = [16, 14]
const PADDING := Vector2(8, 1)
## Between a mark and the counter in its province.
const GAP := 6.0
const FINGER := 28.0

var state: GameState
var camera: MapCamera
## Province -> its Odds forecast. Assign a new dictionary to change it.
var marks: Dictionary = {}:
	set(value):
		marks = value
		queue_redraw()
var ui_scale: float = maxf(1.0, DisplayServer.screen_get_dpi() / 160.0)
var _provinces: ProvinceIndex
var _last_view := Vector3.INF


func setup(provinces: ProvinceIndex) -> void:
	_provinces = provinces


func _process(_delta: float) -> void:
	var view := Vector3(camera.position.x, camera.position.y, camera.zoom.x)
	if view != _last_view:
		_last_view = view
		queue_redraw()


## The province whose crossed swords are under a screen point; 0 if none. They may be drawn over the province next to it.
func battle_under(screen_point: Vector2) -> int:
	for province: int in state.battle_provinces().filter(func(p: int) -> bool: return state.sight(state.player).level(p) != Sight.NONE):
		var swords: Vector2 = _on_screen(province) - Vector2(0, MapUnits.COUNTER_SIZE.y * 1.3 * ui_scale)
		if swords.distance_to(screen_point) <= FINGER * ui_scale:
			return province
	return 0


## The province whose mark is under a screen point, the topmost if they overlap; 0 if none.
func mark_under(screen_point: Vector2) -> int:
	var provinces: Array = marks.keys()
	provinces.reverse()
	for province: int in provinces:
		if (place(province)["box"] as Rect2).grow(2.0 * ui_scale).has_point(screen_point):
			return province
	return 0


## What a mark says and where: the odds, and why when there is room for it (the divisions on each side and the terrain).
## It stands below the province's counter, or above it if it would cover a neighbour's counter there.
func place(province: int) -> Dictionary:
	var forecast: Dictionary = marks[province]
	var terrain: String = state.terrain_of(province)
	var why: String = terrain.capitalize()
	if forecast["odds"] == "shell":
		var gun: int = forecast["guns"].keys()[0]
		why = ("Guns stay, down to %d%%" if state.is_scouted(state.units[gun]["owner"], province) else "Down to %d%%, half damage: no scouts") % roundi(GameState.SHELLING_LIMIT)
	elif forecast["odds"] == "scout":
		why = "Caught: %d%% a day" % roundi(forecast["caught"] * 100.0) if forecast["caught"] > 0.0 else "No enemies there"
	elif not forecast.get("defenders", {}).is_empty():
		var guns: int = forecast["guns"].size()
		why = "%d%s against %s, %s" % [forecast["attackers_in_time"], " + %s" % BattlePanel.guns(guns) if guns > 0 else "", BattlePanel.number_of(forecast["defenders"].keys()), terrain]
	var odds: String = BattlePanel.verdict(forecast, forecast["odds"])
	var short: Array[String] = [odds]
	var full: Array[String] = [odds, why]
	for text: Array[String] in [full, short]:
		for above: bool in [false, true]:
			var box: Rect2 = _box(province, text, above)
			if not _covers_a_neighbour(province, box):
				return {"text": text, "box": box}
	return {"text": short, "box": _box(province, short, false)}


func _covers_a_neighbour(province: int, box: Rect2) -> bool:
	return state.neighbours(province).any(func(other: int) -> bool:
		var counter: Rect2 = _counter(other)
		return box.intersects(Rect2(_on_screen(other) + counter.position, counter.size)))


## The room a counter in a province takes or may take, around the province's point.
func _counter(province: int) -> Rect2:
	var width: float = MapUnits.COUNTER_SIZE.x * ui_scale
	var above: float = MapUnits.COUNTER_SIZE.y / 2.0 * ui_scale
	var below: float = above
	if _miniature_in(province):
		width = MapUnits.size_at(camera.zoom.x, ui_scale).x
		above = MapUnits.reach_above(camera.zoom.x, ui_scale)
		below = MapUnits.reach_below(camera.zoom.x, ui_scale)
	return Rect2(-width / 2.0, -above, width, above + below)


func _line_size(text: Array[String], i: int) -> Vector2:
	return get_theme_default_font().get_string_size(text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(FONT_SIZES[i] * ui_scale))


func _box(province: int, text: Array[String], above: bool) -> Rect2:
	var box := Vector2.ZERO
	for i: int in text.size():
		var line: Vector2 = _line_size(text, i)
		box = Vector2(maxf(box.x, line.x), box.y + line.y)
	box += PADDING * 2.0 * ui_scale
	var counter: Rect2 = _counter(province).grow(GAP * ui_scale)
	return Rect2(_on_screen(province) + Vector2(-box.x / 2.0, counter.position.y - box.y if above else counter.end.y), box)


func _miniature_in(province: int) -> bool:
	if not MapUnits.figures_at(camera.zoom.x, ui_scale):
		return false
	var sight: Sight = state.sight(state.player)
	return state.units.keys().any(func(id: int) -> bool: return state.units[id]["province"] == province and sight.sees(id))


func _on_screen(province: int) -> Vector2:
	return (MapUnits.map_point(_provinces.get_province(province)) - camera.position) * camera.zoom.x + size / 2.0


func _draw() -> void:
	var font: Font = get_theme_default_font()
	for province: int in marks:
		var placed: Dictionary = place(province)
		var text: Array[String] = placed["text"]
		var box: Rect2 = placed["box"]
		draw_rect(box.grow(2.0 * ui_scale), MapUnits.INK)
		draw_rect(box, BattlePanel.VERDICTS[marks[province]["odds"]][1])
		var y: float = box.position.y + PADDING.y * ui_scale
		for i: int in text.size():
			var font_size: int = roundi(FONT_SIZES[i] * ui_scale)
			var line: Vector2 = _line_size(text, i)
			draw_string(font, Vector2(box.get_center().x - line.x / 2.0, y + font.get_ascent(font_size)), text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, MapUnits.INK)
			y += line.y
