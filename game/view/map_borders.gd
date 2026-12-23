class_name MapBorders
extends Node
## Works out how far each spot on the map is from the nearest country border, for the wash along the borders. The
## GPU draws it in three passes into a picture a quarter of the map's size, once at the start and again only when
## land changes owner, so the map shader needs one texture read for it.

const SHADER := preload("res://view/map_borders.gdshader")
const SHRINK := 4  # map pixels per texel, as in map_borders.gdshader
const PASSES := 3

## 0 on a border to 1 at REACH map pixels from it or more.
var texture: ViewportTexture
var _viewports: Array[SubViewport] = []


## Each pass is a child of the one that reads it: Godot draws the inner viewport first.
func setup(ids: Texture2D, province_lut: Texture2D) -> void:
	var parent: Node = self
	var reader: ShaderMaterial = null
	for i: int in range(PASSES - 1, -1, -1):
		var viewport := SubViewport.new()
		viewport.size = (ids.get_size() / SHRINK).ceil()
		viewport.disable_3d = true
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter("step", i)
		material.set_shader_parameter("ids", ids)
		material.set_shader_parameter("province_lut", province_lut)
		var canvas := ColorRect.new()
		canvas.size = viewport.size
		canvas.material = material
		viewport.add_child(canvas)
		parent.add_child(viewport)
		if reader == null:
			texture = viewport.get_texture()
		else:
			reader.set_shader_parameter("previous", viewport.get_texture())
		_viewports.append(viewport)
		reader = material
		parent = viewport
	refresh()


func refresh() -> void:
	for viewport: SubViewport in _viewports:
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
