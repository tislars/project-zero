class_name NewsLog
extends Control
## The objectives and below them the news so far, the newest day first, on a sheet of paper. A tap on a line picks its place; a tap beside the paper closes it.

signal picked(province: int)
signal closed

const ROW_HEIGHT := 64.0
const INK := Color(0.09, 0.07, 0.05)
## Ink for how an objective stands.
const INKS: Dictionary[String, Color] = {"open": INK, "done": Color(0.13, 0.36, 0.13), "failed": Color(0.6, 0.12, 0.08)}

@onready var _list: Control = $Paper/Box/Scroll/List
@onready var _goals: Control = $Paper/Box/Goals


func _ready() -> void:
	$Paper/Box/Head/Close.pressed.connect(close)
	# On the release: after a press the map would get the rest of the touch.
	$Shade.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and not event.pressed:
			close())
	$Paper/Box/Head/FrontPages.pressed.connect(func() -> void:
		FrontPage.set_wanted(not FrontPage.wanted())
		_show_switch())


## lines: {date, text, province}, oldest first. goals: {text, status, state}; none hides that part.
func open(lines: Array[Dictionary], goals: Array[Dictionary] = []) -> void:
	for row: Node in _list.get_children() + _goals.get_node("List").get_children():
		row.get_parent().remove_child(row)
		row.queue_free()
	_goals.visible = not goals.is_empty()
	_goals.get_node("Title").text = "Objectives: %d of these %d win the game" % [Objectives.TO_WIN, goals.size()]
	for goal: Dictionary in goals:
		for part: String in ["text", "status"]:
			var label := Label.new()
			label.text = goal[part]
			label.add_theme_font_size_override("font_size", 24)
			label.add_theme_color_override("font_color", INKS[goal["state"]])
			if part == "text":
				label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_goals.get_node("List").add_child(label)
	_show_switch()
	$Paper/Box/Empty.visible = lines.is_empty()
	var by_date: Dictionary[String, Array] = {}
	for line: Dictionary in lines:
		by_date.get_or_add(line["date"], []).append(line)
	var dates: Array = by_date.keys()
	dates.reverse()
	for date: String in dates:
		var heading := Label.new()
		heading.text = date
		heading.add_theme_font_size_override("font_size", 28)
		heading.custom_minimum_size = Vector2(0, ROW_HEIGHT)
		heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_list.add_child(heading)
		for line: Dictionary in by_date[date]:
			_list.add_child(_row(line))
	$Paper/Box/Scroll.scroll_vertical = 0
	visible = true


func _show_switch() -> void:
	$Paper/Box/Head/FrontPages.text = "Front pages: %s" % ("on" if FrontPage.wanted() else "off")


func close() -> void:
	visible = false
	closed.emit()


func _row(line: Dictionary) -> Button:
	var button := Button.new()
	button.text = line["text"]
	button.flat = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	button.mouse_filter = Control.MOUSE_FILTER_PASS  # so a drag over the lines scrolls the list
	button.add_theme_font_size_override("font_size", 24)
	for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, INK)
	button.pressed.connect(func() -> void:
		close()
		picked.emit(line["province"]))
	return button
