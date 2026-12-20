class_name StartScreen
extends Control
## The country choice at the start of a new game: one button per country, with its colour.

signal picked(tag: String)

const ROW_HEIGHT := 64.0


## countries: countries.json entries, in order.
func setup(countries: Array) -> void:
	var list: GridContainer = $Panel/Box/List
	for country: Dictionary in countries:
		var button := Button.new()
		button.text = country["name"]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(300, ROW_HEIGHT)
		button.add_theme_font_size_override("font_size", 28)
		button.add_theme_constant_override("h_separation", 16)
		var swatch := Image.create(40, 40, false, Image.FORMAT_RGBA8)
		swatch.fill(Color.html(country["colour"]))
		button.icon = ImageTexture.create_from_image(swatch)
		var tag: String = country["tag"]
		button.pressed.connect(func() -> void: picked.emit(tag))
		list.add_child(button)
