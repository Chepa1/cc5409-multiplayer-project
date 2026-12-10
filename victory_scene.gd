class_name MatchResultScreen
extends Control

@onready var back_button: Button = $Popup/Button
@onready var result_label: Label = $Popup/Label
@onready var backdrop: ColorRect = $Backdrop
@onready var popup: Control = $Popup

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.instance.change_window_scale = true
	var player: Statics.PlayerData = Game.instance.get_current_player()
	var winner: Statics.Role = Game.instance.match_winner
	var won: bool = player != null and winner != Statics.Role.NONE and player.role == winner
	result_label.text = "¡Ganaste!" if won else "Perdiste"
	back_button.pressed.connect(_on_back_button_pressed)
	await get_tree().process_frame
	popup.pivot_offset = popup.size * 0.5
	popup.scale = Vector2(0.72, 0.72)
	popup.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(popup, "scale", Vector2.ONE, 0.45) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(popup, "modulate", Color.WHITE, 0.3) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(backdrop, "color", Color(0.0, 0.0, 0.0, 0.45), 0.3) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	back_button.text = "Volver al lobby" 

func _on_back_button_pressed() -> void:
	back_button.disabled = true
	Lobby.instance.go_to_lobby.rpc()
