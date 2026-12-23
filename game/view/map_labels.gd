class_name MapLabels
extends MeshInstance2D
## The names of provinces and countries, printed on the map under the counters. tools/map_names.py picks each name's
## place, angle and size; here all letters become one mesh, so they cost one draw call and nothing while panning. The
## shader fades them with the zoom: country names far out, province names closer in, the largest first.

## Drawn from a distance field, so the letters are sharp at every zoom.
const FONT: FontFile = preload("res://fonts/OldStandard-Bold.ttf")
## Font size on the screen, in density-independent pixels, where a province name starts to show and where it is fully drawn.
const PROVINCE_SIZES := Vector2(16.0, 21.0)
## The same for a country name, so that those too small to read are left out.
const COUNTRY_SIZES := Vector2(8.0, 9.0)
## The size travels to the shader as a share of this, in an 8-bit colour channel: whole sizes are one step apart.
## Larger country names count as this size.
const MAX_SIZE := 255.0


func setup(provinces: ProvinceIndex, countries: Array) -> void:
	var cache := Vector2i(FONT.msdf_size, 0)
	# Text in the interface adds letters to the same font, which then no longer fit one texture.
	FONT.clear_glyphs(0, cache)
	FONT.clear_textures(0, cache)
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colours := PackedColorArray()
	for country: Dictionary in countries:
		_print_name(String(country["name"]).to_upper(), country["label"], 1.0, points, uvs, colours)
	var smallest := INF
	for id: int in provinces.ids():
		var province: Dictionary = provinces.get_province(id)
		smallest = minf(smallest, province["label"]["size"])
		_print_name(province["name"], province["label"], 0.0, points, uvs, colours)
	assert(FONT.get_texture_count(0, cache) == 1, "the mesh draws from one font texture")
	texture = ImageTexture.create_from_image(FONT.get_texture_image(0, cache, 0))
	var indices := PackedInt32Array()
	for first: int in range(0, points.size(), 4):
		for corner: int in [0, 1, 2, 0, 2, 3]:
			indices.append(first + corner)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = indices
	var letters := ArrayMesh.new()
	letters.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = letters
	var shader := material as ShaderMaterial
	shader.set_shader_parameter("province_sizes", PROVINCE_SIZES)
	shader.set_shader_parameter("country_sizes", COUNTRY_SIZES)
	shader.set_shader_parameter("max_size", MAX_SIZE)
	shader.set_shader_parameter("field_range", float(FONT.msdf_pixel_range))
	shader.set_shader_parameter("ui_scale", text_scale(DisplayServer.screen_get_dpi(), smallest))


## Screen pixels per density-independent pixel; Android reports about 160 dpi per density step. Very dense screens show
## names at a smaller size than others do, or the smallest name would not show even at the largest zoom.
static func text_scale(dpi: int, smallest: float) -> float:
	return clampf(dpi / 160.0, 1.0, smallest * MapCamera.MAX_ZOOM / PROVINCE_SIZES.y)


## Adds four corners per letter. The colour tells the shader the font size (red) and whether it is a country (green).
func _print_name(text: String, label: Dictionary, country: float, points: PackedVector2Array, uvs: PackedVector2Array, colours: PackedColorArray) -> void:
	var cache := Vector2i(FONT.msdf_size, 0)
	var line := TextLine.new()
	line.add_string(text, FONT, FONT.msdf_size)
	var place := Transform2D(deg_to_rad(label["angle"]), Vector2.ONE * (label["size"] / FONT.msdf_size), 0.0, Vector2(label["at"][0], label["at"][1]))
	var code := Color(minf((label["size"] + 0.1) / MAX_SIZE, 1.0), country, 0.0)  # the channel rounds down
	var pen := Vector2.ZERO
	for glyph: Dictionary in TextServerManager.get_primary_interface().shaped_text_get_glyphs(line.get_rid()):
		FONT.render_glyph(0, cache, glyph["index"])
		var box := Rect2(pen + glyph["offset"] + FONT.get_glyph_offset(0, cache, glyph["index"]), FONT.get_glyph_size(0, cache, glyph["index"]))
		var uv: Rect2 = FONT.get_glyph_uv_rect(0, cache, glyph["index"])
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			points.append(place * (box.position + corner * box.size))
			uvs.append(uv.position + corner * uv.size)
			colours.append(code)
		pen.x += glyph["advance"]
