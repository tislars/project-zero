class_name EndScreen
extends Control
## Shown when the game is over: the outcome, and New game (or Keep playing after a victory).

signal new_game
signal keep_playing


func _ready() -> void:
	$Panel/Box/NewGame.pressed.connect(func() -> void: new_game.emit())
	$Panel/Box/KeepPlaying.pressed.connect(func() -> void:
		visible = false
		keep_playing.emit())


func open(title: String, detail: String, won: bool) -> void:
	$Panel/Box/Title.text = title
	$Panel/Box/Detail.text = detail
	$Panel/Box/KeepPlaying.visible = won
	visible = true
