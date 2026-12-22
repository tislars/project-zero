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
const STRIP := 64.0  # height of the screen strips that keep the overlap check to nearby rects

var camera: MapCamera
## Android reports about 160 dpi per density step; larger screens get larger text and the same layout.
var ui_scale: float = maxf(1.0, DisplayServer.screen_get_dpi() / 160.0):
	set(value):
		ui_scale = value
		_measure()
var _items: Array[Dictionary] = []
var _widest: float = 0.0
var _last_view := Vector3.INF
## Screen rects labels must keep clear of, such as unit counters.
var blocked: Array[Rect2] = []:
	set(value):
		if value != blocked:
			blocked = value
			queue_redraw()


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
	_measure()


## Text sizes don't depend on the view, so they're measured once rather than on every pan.
func _measure() -> void:
	var font: Font = get_theme_default_font()
	_widest = 0.0
	for item: Dictionary in _items:
		item["size"] = font.get_string_size(item["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(item["kind"]))
		_widest = maxf(_widest, item["size"].x + DOT_RADIUS * ui_scale * 3.0)
	queue_redraw()


func _process(_delta: float) -> void:
	var view := Vector3(camera.position.x, camera.position.y, camera.zoom.x)
	if view != _last_view:
		_last_view = view
		queue_redraw()


## The labels that fit at this view: text, kind, anchor (the city dot or the name's centre) and rect, in screen pixels.
func place(center: Vector2, cam_zoom: float, view_size: Vector2) -> Array[Dictionary]:
	# A label that only partly fits stays, so labels at the edge don't flicker in and out while panning.
	var screen := Rect2(Vector2.ZERO, view_size)
	var reach: Rect2 = screen.grow(_widest)
	# Past MAX_ZOOM a threshold would never be reached; keep it at most half way on very dense screens.
	var city_zoom: float = minf(CITY_ZOOM * ui_scale, MapCamera.MAX_ZOOM / 2.0)
	var name_zoom: float = minf(NAME_ZOOM * ui_scale, MapCamera.MAX_ZOOM / 2.0)
	var dot: float = DOT_RADIUS * ui_scale
	var placed: Array[Dictionary] = []
	var taken: Dictionary[int, Array] = {}
	# Counters are centred on their province's point, which is also its city's anchor.
	var on_point: Dictionary[Vector2i, Rect2] = {}
	for counter: Rect2 in blocked:
		_take(counter, taken)
		on_point[Vector2i(counter.get_center().round())] = counter
	for item: Dictionary in _items:
		var kind: int = item["kind"]
		if (kind == Kind.CITY and cam_zoom < city_zoom) or (kind == Kind.NAME and cam_zoom < name_zoom):
			break  # sorted by kind, and names need at least the zoom that cities do
		var anchor: Vector2 = (item["world"] - center) * cam_zoom + view_size / 2.0
		if not reach.has_point(anchor):
			continue
		var size: Vector2 = item["size"]
		var rect := Rect2(anchor - size / 2.0, size) if kind == Kind.NAME \
			else Rect2(anchor + Vector2(dot * 2.0, -size.y / 2.0), size).merge(Rect2(anchor - Vector2.ONE * dot, Vector2.ONE * dot * 2.0))
		if not screen.intersects(rect):
			continue
		# A counter standing on the city: the name sits to its right instead of disappearing.
		if kind != Kind.NAME:
			var point := Vector2i(anchor.round())
			if on_point.has(point):
				rect = Rect2(Vector2(on_point[point].end.x + GAP * ui_scale + 1.0, anchor.y - size.y / 2.0), size)
		if _fits(rect, taken):
			_take(rect, taken)
			placed.append({"text": item["text"], "kind": kind, "anchor": anchor, "rect": rect, "size": size})
	return placed


## Files a rect under every strip it touches.
func _take(rect: Rect2, taken: Dictionary[int, Array]) -> void:
	for strip: int in range(floori(rect.position.y / STRIP), floori(rect.end.y / STRIP) + 1):
		if not taken.has(strip):
			taken[strip] = []
		taken[strip].append(rect)


func _fits(rect: Rect2, taken: Dictionary[int, Array]) -> bool:
	var padded: Rect2 = rect.grow(GAP * ui_scale)
	for strip: int in range(floori(padded.position.y / STRIP), floori(padded.end.y / STRIP) + 1):
		if taken.has(strip):
			for other: Rect2 in taken[strip]:
				if padded.intersects(other):
					return false
	return true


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
		var baseline := Vector2(rect.end.x - label["size"].x,
			rect.get_center().y + (font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0)
		if kind != Kind.NAME:
			var radius: float = DOT_RADIUS * ui_scale * (1.4 if kind == Kind.CAPITAL else 1.0)
			draw_circle(label["anchor"], radius + 1.5 * ui_scale, OUTLINE_COLOUR)
			draw_circle(label["anchor"], radius, TEXT_COLOURS[kind])
		draw_string_outline(font, baseline, label["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, roundi(OUTLINE_SIZE * ui_scale), OUTLINE_COLOUR)
		draw_string(font, baseline, label["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TEXT_COLOURS[kind])
