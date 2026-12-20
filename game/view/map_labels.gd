class_name MapLabels
extends Control
## City and province names, drawn in screen space so they stay the same size at every zoom. Capitals always
## show; other cities from CITY_ZOOM and province names from NAME_ZOOM. Labels are placed in priority order
## (capitals, cities by population, province names) and a label that would overlap a placed one is skipped.

enum Kind { CAPITAL, CITY, NAME }

const CITY_ZOOM := 0.45
const NAME_ZOOM := 1.1
const FONT_SIZES: Array[int] = [26, 20, 17]
const TEXT_COLOURS: Array[Color] = [Color(0.06, 0.06, 0.06), Color(0.1, 0.1, 0.1), Color(0.15, 0.15, 0.15, 0.7)]
const OUTLINE_COLOUR := Color(1, 1, 1, 0.75)
const OUTLINE_SIZE := 5
const DOT_RADIUS := 4.0
const GAP := 6.0  # screen pixels kept free around each label

var camera: MapCamera
## Android reports about 160 dpi per density step; larger screens get larger text and the same layout.
var ui_scale: float = maxf(1.0, DisplayServer.screen_get_dpi() / 160.0)
var _items: Array[Dictionary] = []
var _last_view := Vector3.INF


func setup(provinces: ProvinceIndex) -> void:
	_items.clear()
	for id: int in provinces.ids():
		var province: Dictionary = provinces.get_province(id)
		var city: Variant = province["city"]
		if city is Dictionary:
			_items.append({
				"text": city["name"], "kind": Kind.CAPITAL if city["capital"] else Kind.CITY,
				"world": Vector2(city["position"][0], city["position"][1]) + Vector2(0.5, 0.5), "rank": city["population"],
			})
		_items.append({
			"text": String(province["name"]).to_upper(), "kind": Kind.NAME,
			"world": Vector2(province["centroid"][0], province["centroid"][1]) + Vector2(0.5, 0.5), "rank": 0,
		})
	_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["kind"] < b["kind"] or (a["kind"] == b["kind"] and (a["rank"] > b["rank"] or (a["rank"] == b["rank"] and a["text"] < b["text"]))))
	queue_redraw()


func _process(_delta: float) -> void:
	var view := Vector3(camera.position.x, camera.position.y, camera.zoom.x)
	if view != _last_view:
		_last_view = view
		queue_redraw()


## The labels that fit at this view: text, kind, anchor (the city dot or the name's centre) and rect, in screen pixels.
func place(center: Vector2, cam_zoom: float, view_size: Vector2) -> Array[Dictionary]:
	var font: Font = get_theme_default_font()
	var screen := Rect2(Vector2.ZERO, view_size)
	var placed: Array[Dictionary] = []
	for item: Dictionary in _items:
		var kind: int = item["kind"]
		if (kind == Kind.CITY and cam_zoom < CITY_ZOOM * ui_scale) or (kind == Kind.NAME and cam_zoom < NAME_ZOOM * ui_scale):
			continue
		var anchor: Vector2 = (item["world"] - center) * cam_zoom + view_size / 2.0
		var size: Vector2 = font.get_string_size(item["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(kind))
		var rect := Rect2(anchor - Vector2(size.x / 2.0, size.y / 2.0), size) if kind == Kind.NAME \
			else Rect2(anchor + Vector2(DOT_RADIUS * ui_scale * 2.0, -size.y / 2.0), size).merge(Rect2(anchor - Vector2.ONE * DOT_RADIUS * ui_scale, Vector2.ONE * DOT_RADIUS * ui_scale * 2.0))
		if not screen.encloses(rect):
			continue
		var padded: Rect2 = rect.grow(GAP * ui_scale)
		if placed.any(func(other: Dictionary) -> bool: return padded.intersects(other["rect"])):
			continue
		placed.append({"text": item["text"], "kind": kind, "anchor": anchor, "rect": rect})
	return placed


func _font_size(kind: int) -> int:
	return roundi(FONT_SIZES[kind] * ui_scale)


func _draw() -> void:
	if camera == null:
		return
	var font: Font = get_theme_default_font()
	for label: Dictionary in place(camera.position, camera.zoom.x, size):
		var kind: int = label["kind"]
		var rect: Rect2 = label["rect"]
		var font_size: int = _font_size(kind)
		var baseline := Vector2(rect.end.x - font.get_string_size(label["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x,
			rect.get_center().y + (font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0)
		if kind != Kind.NAME:
			var radius: float = DOT_RADIUS * ui_scale * (1.4 if kind == Kind.CAPITAL else 1.0)
			draw_circle(label["anchor"], radius + 1.5 * ui_scale, OUTLINE_COLOUR)
			draw_circle(label["anchor"], radius, TEXT_COLOURS[kind])
		draw_string_outline(font, baseline, label["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, roundi(OUTLINE_SIZE * ui_scale), OUTLINE_COLOUR)
		draw_string(font, baseline, label["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TEXT_COLOURS[kind])
