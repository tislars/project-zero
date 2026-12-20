extends SceneTree

const DEFAULT_SCENE := "res://main.tscn"
const DEFAULT_OUT := "res://../out/shot.png"
const SETTLE_FRAMES := 10


func _initialize() -> void:
	var args: Dictionary = _parse_args(OS.get_cmdline_user_args())
	var scene_path: String = args.get("scene", DEFAULT_SCENE)
	var out_path: String = ProjectSettings.globalize_path(args.get("out", DEFAULT_OUT))
	var packed: PackedScene = load(scene_path)
	if packed == null:
		push_error("Cannot load scene %s" % scene_path)
		quit(1)
		return
	root.add_child(packed.instantiate())
	for i in SETTLE_FRAMES:
		await process_frame
	await RenderingServer.frame_post_draw
	var err: Error = root.get_texture().get_image().save_png(out_path)
	if err != OK:
		push_error("Cannot save %s: %s" % [out_path, error_string(err)])
	quit(0 if err == OK else 1)


func _parse_args(user_args: PackedStringArray) -> Dictionary:
	var result: Dictionary = {}
	for arg in user_args:
		var parts: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		if parts.size() == 2:
			result[parts[0]] = parts[1]
	return result
