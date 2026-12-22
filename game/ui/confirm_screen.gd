class_name ConfirmScreen
extends Control
## Asks before something that can't be undone; the map below gets no taps while it is open.

var _action: Callable


func _ready() -> void:
	$Panel/Box/Buttons/Cancel.pressed.connect(func() -> void: visible = false)
	$Panel/Box/Buttons/Yes.pressed.connect(func() -> void:
		visible = false
		_action.call())


func open(title: String, detail: String, yes: String, action: Callable) -> void:
	$Panel/Box/Title.text = title
	$Panel/Box/Detail.text = detail
	$Panel/Box/Buttons/Yes.text = yes
	_action = action
	visible = true
