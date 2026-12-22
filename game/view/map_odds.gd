class_name MapOdds
extends Control
## Marks on the map, over the counters: what an attack on a province by the selected divisions, or by the selected
## army's plan, may expect. Also knows where on the screen the battles are.

const FONT_SIZES: Array[int] = [16, 14]
const PADDING := Vector2(8, 1)
## How far below a province's point a mark starts: clear of a counter and its strength bar.
const BELOW := 24.0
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
	for province: int in state.battle_provinces():
		var swords: Vector2 = _on_screen(province) - Vector2(0, MapUnits.COUNTER_SIZE.y * 1.3 * ui_scale)
		if swords.distance_to(screen_point) <= FINGER * ui_scale:
			return province
	return 0


## The odds, and why when there is room for it: the divisions on each side and the terrain.
func lines(province: int) -> Array[String]:
	var forecast: Dictionary = marks[province]
	var terrain: String = state.terrain_of(province)
	var why: String = terrain.capitalize() if forecast["defenders"].is_empty() \
		else "%d against %d, %s" % [forecast["attackers"].size(), forecast["defenders"].size(), terrain]
	var result: Array[String] = [BattlePanel.VERDICTS[forecast["odds"]][0], why]
	var box: Rect2 = _box(province, result)
	var counter: Vector2 = MapUnits.COUNTER_SIZE * ui_scale
	for other: int in state.neighbours(province):
		if box.intersects(Rect2(_on_screen(other) - counter / 2.0, counter)):
			return [result[0]] as Array[String]
	return result


func _line_size(text: Array[String], i: int) -> Vector2:
	return get_theme_default_font().get_string_size(text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(FONT_SIZES[i] * ui_scale))


func _box(province: int, text: Array[String]) -> Rect2:
	var box := Vector2.ZERO
	for i: int in text.size():
		var line: Vector2 = _line_size(text, i)
		box = Vector2(maxf(box.x, line.x), box.y + line.y)
	box += PADDING * 2.0 * ui_scale
	return Rect2(_on_screen(province) + Vector2(-box.x / 2.0, BELOW * ui_scale), box)


func _on_screen(province: int) -> Vector2:
	return (MapUnits.map_point(_provinces.get_province(province)) - camera.position) * camera.zoom.x + size / 2.0


func _draw() -> void:
	var font: Font = get_theme_default_font()
	for province: int in marks:
		var text: Array[String] = lines(province)
		var box: Rect2 = _box(province, text)
		draw_rect(box.grow(2.0 * ui_scale), MapUnits.INK)
		draw_rect(box, BattlePanel.VERDICTS[marks[province]["odds"]][1])
		var y: float = box.position.y + PADDING.y * ui_scale
		for i: int in text.size():
			var font_size: int = roundi(FONT_SIZES[i] * ui_scale)
			var line: Vector2 = _line_size(text, i)
			draw_string(font, Vector2(box.get_center().x - line.x / 2.0, y + font.get_ascent(font_size)), text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, MapUnits.INK)
			y += line.y
