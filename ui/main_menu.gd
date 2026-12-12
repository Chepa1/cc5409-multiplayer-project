class_name MainMenu
extends Control


@onready var host: Button = %Host
@onready var join: Button = %Join
@onready var tutorial: Button = %Tutorial
@onready var credits: Button = %Credits
@onready var quit: Button = %Quit


func _ready() -> void:
	if Game.instance.multiplayer_test:
		get_tree().call_deferred("change_scene_to_file", "res://lobby/lobby_test.tscn")
		#get_tree().change_scene_to_file("res://lobby/lobby_test.tscn")
		return
	
	quit.pressed.connect(func() -> void: get_tree().quit())
	host.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://lobby/host_screen.tscn"))
	join.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://lobby/join_screen.tscn"))
	tutorial.pressed.connect(func() -> void: Lobby.instance.go_to_tutorial())
	credits.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://ui/credits.tscn"))
	
	host.grab_focus()
