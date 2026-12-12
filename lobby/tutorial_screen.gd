class_name LobbyTutorialScreen
extends Control

@onready var employee_button: Button = %EmployeeButton
@onready var manager_button: Button = %ManagerButton
@onready var back_button: Button = %BackButton


func _ready() -> void:
	employee_button.pressed.connect(
		func() -> void: Lobby.instance.start_tutorial(Statics.Role.EMPLOYEE)
	)
	manager_button.pressed.connect(
		func() -> void: Lobby.instance.start_tutorial(Statics.Role.MANAGER)
	)
	back_button.pressed.connect(func() -> void: Lobby.instance.go_to_menu())
