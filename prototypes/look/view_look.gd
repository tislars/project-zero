class_name Look
## Prototype: the look options Lars chooses from. Pick one with --look=1..4 after "--"; 0 is the look of today.

static var id: int = _pick()

const PALETTE: Dictionary[String, String] = {
	"DEU": "#50564f", "POL": "#7b4a40", "GBR": "#7c5247", "FRA": "#43566c", "NLD": "#8f683f", "BEL": "#8f8050",
	"DNK": "#7f6a58", "ITA": "#4f6e50", "ESP": "#9a7a45", "CHE": "#7d776c", "IRL": "#56724c", "LUX": "#56706e", "PRT": "#6c7444",
}
## Per look: paper and ink of labels and counters, fonts, the figure scale and the panel colours.
const LOOKS: Array[Dictionary] = [
	{},
	{"paper": "#d9d2bd", "ink": "#0c0d0d", "font": "BarlowCondensed-SemiBold", "ui": "BarlowCondensed-Medium", "label": "#e6e0cf", "halo": "#0a0b0b", "country_ink": 0.85,
		"panel": "#1c1f1eee", "edge": "#6b5f3f", "text": "#ddd5bf", "accent": "#c9a24b", "button": "#2b2f2d", "figure": 1.3},
	{"paper": "#cdbf9b", "ink": "#1d1710", "font": "OldStandard-Bold", "ui": "CourierPrime-Bold", "label": "#1d1710", "halo": "#cbbd97", "country_ink": 0.85,
		"panel": "#b9aa84f2", "edge": "#3a2f1f", "text": "#1d1710", "accent": "#8c2f22", "button": "#c9bb95", "figure": 1.5},
	{"paper": "#cfd2cc", "ink": "#050607", "font": "BarlowCondensed-SemiBold", "ui": "BarlowCondensed-Medium", "label": "#aeb3ae", "halo": "#050607", "country_ink": 0.8,
		"panel": "#0b0d0ef0", "edge": "#3b4240", "text": "#c5cac4", "accent": "#d08a35", "button": "#15191a", "figure": 1.0},
	{"paper": "#e4dfcf", "ink": "#0b0d08", "font": "OldStandard-Bold", "ui": "BarlowCondensed-Medium", "label": "#efe9d6", "halo": "#0d0f0a", "country_ink": 0.8,
		"panel": "#23261cee", "edge": "#595a41", "text": "#e0dcc8", "accent": "#d4b45c", "button": "#34382a", "figure": 1.3},
]
const ARMIES: Array[Array] = [
	[],
	["#d8a83c", "#5fa3ad", "#c9c2a8", "#a9603f"],
	["#9c2a1e", "#23456e", "#2f5a35", "#5b3a66"],
	["#e0762c", "#58a7a0", "#d0c9a0", "#a04a4a"],
	["#e3c25a", "#79b0b8", "#e8e2cc", "#c4683f"],
]


static func _pick() -> int:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--look="):
			return int(a.get_slice("=", 1))
	return 0


static func v(key: String) -> Variant:
	return LOOKS[id][key]


static func col(key: String, now: Color) -> Color:
	return now if id == 0 else Color.html(LOOKS[id][key])


static func num(key: String, now: float) -> float:
	return now if id == 0 else float(LOOKS[id][key])


static func font() -> FontFile:
	return load("res://fonts/%s.ttf" % ("OldStandard-Bold" if id == 0 else LOOKS[id]["font"]))


static func country(tag: String, now: Color) -> Color:
	if id == 0:
		return now
	var c := Color.html(PALETTE[tag])
	if id == 2:
		c.v = minf(c.v * 1.12, 1.0)
	elif id == 3 and tag == "DEU":
		c = Color("#7d8a80")
	elif id == 3:
		c.v = minf(c.v * 1.15, 1.0)
	elif id == 4:
		c.s = minf(c.s * 1.15, 1.0)
		c.v = minf(c.v * 1.25, 1.0)
		if tag == "DEU":
			c = Color("#2f3432")
	return c


static func army(nr: int, now: Color) -> Color:
	return now if id == 0 else Color.html(ARMIES[id][nr % 4])


static func box(bg: Color, edge: Color, width: int, margin: Vector2) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = edge
	b.set_border_width_all(width)
	b.set_corner_radius_all(1 if id != 2 else 0)
	b.content_margin_left = margin.x
	b.content_margin_right = margin.x
	b.content_margin_top = margin.y
	b.content_margin_bottom = margin.y
	b.shadow_color = Color(0, 0, 0, 0.45)
	b.shadow_size = 6 if width > 0 and margin.x > 10.0 else 0
	return b


## Puts the panels, buttons and text of a scene in this look.
static func dress(ui: Node) -> void:
	if id == 0:
		return
	var theme := Theme.new()
	theme.default_font = load("res://fonts/%s.ttf" % LOOKS[id]["ui"])
	var text: Color = col("text", Color.WHITE)
	var button: Color = col("button", Color.BLACK)
	var edge: Color = col("edge", Color.BLACK)
	var accent: Color = col("accent", Color.WHITE)
	for t: String in ["Button", "MenuButton", "OptionButton"]:
		theme.set_stylebox("normal", t, box(button, Color(edge, 0.7), 1, Vector2(10, 6)))
		theme.set_stylebox("hover", t, box(button.lightened(0.06), edge, 1, Vector2(10, 6)))
		theme.set_stylebox("pressed", t, box(accent.darkened(0.15), accent, 1, Vector2(10, 6)))
		theme.set_color("font_color", t, text)
		theme.set_color("font_hover_color", t, text)
		theme.set_color("font_pressed_color", t, Color("#14120c") if id != 2 else Color("#eadfc2"))
	theme.set_color("font_color", "Label", text)
	for n: Node in ui.find_children("*", "Control", true, false):
		if n is PanelContainer:
			n.add_theme_stylebox_override("panel", box(col("panel", Color.BLACK), edge, 2, Vector2(14, 8)))
	for n: Node in ui.get_children():
		if n is Control:
			n.theme = theme


## Whose miniatures a country uses: the big four have their own, the rest borrow the nearest in helmet and uniform.
static func army_art(tag: String) -> String:
	return {"DEU": "DEU", "POL": "POL", "FRA": "FRA", "GBR": "GBR", "BEL": "FRA", "ESP": "POL", "IRL": "GBR", "PRT": "GBR", "DNK": "GBR"}.get(tag, "POL")


static func texture(name: String) -> ImageTexture:
	var image := Image.load_from_file("res://data/%s.png" % name)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
