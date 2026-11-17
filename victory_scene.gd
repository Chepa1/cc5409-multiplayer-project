class_name MatchResultScreen
extends Control

@onready var back_button: Button = $Button
@onready var result_label: Label = $Label

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.instance.change_window_scale = true
	var player: Statics.PlayerData = Game.instance.get_current_player()
	var winner: Statics.Role = Game.instance.match_winner
	var won: bool = player != null and winner != Statics.Role.NONE and player.role == winner
	result_label.text = "¡Ganaste!" if won else "Perdiste"
	back_button.pressed.connect(_on_back_button_pressed)

func _on_back_button_pressed() -> void:
	Lobby.instance.go_to_menu()
