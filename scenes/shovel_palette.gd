class_name ShovelPalette
extends Node3D

signal employee_objective_completed

@export_range(0.1, 60.0) var time_to_complete: float = 3.0

@onready var interaction_area: InteractionArea = $InteractionArea
@onready var interact_label: Label3D = $InteractionArea/Label3D
@onready var progress_bar: ProgressBar = $ProgressViewport/ProgressBar
@onready var progress_display: Sprite3D = $ProgressDisplay

var _local_progress: float = 0.0
var _local_holding: bool = false
var _server_holds: Dictionary[int, float] = {}

func _ready() -> void:
	interact_label.hide()
	progress_display.hide()


func _process(delta: float) -> void:
	var player: Statics.PlayerData = Game.instance.get_current_player()
	var can_interact: bool = player != null and player.role == Statics.Role.EMPLOYEE \
		and interaction_area.has_local_player() and not _jugador_local_despedido()
	interact_label.visible = can_interact
	progress_display.visible = can_interact
	var holding: bool = can_interact and Input.is_action_pressed("interact")
	if holding != _local_holding:
		_local_holding = holding
		if multiplayer.is_server():
			_set_server_hold(multiplayer.get_unique_id(), holding)
		else:
			_request_hold.rpc_id(1, holding)
	_local_progress = minf(time_to_complete, _local_progress + delta) if holding else 0.0
	progress_bar.value = _local_progress / time_to_complete * 100.0

func _jugador_local_despedido() -> bool:
	for p: Player in interaction_area.players:
		if is_instance_valid(p) and p.is_multiplayer_authority():
			return p.marcado
	return false 
	
@rpc("any_peer", "call_remote", "reliable")
func _request_hold(holding: bool) -> void:
	if multiplayer.is_server():
		_set_server_hold(multiplayer.get_remote_sender_id(), holding)


func _set_server_hold(peer_id: int, holding: bool) -> void:
	if not holding:
		_server_holds.erase(peer_id)
		return
	var player: Statics.PlayerData = Game.instance.get_player(peer_id)
	if player != null and player.role == Statics.Role.EMPLOYEE and not _server_holds.has(peer_id):
		_server_holds[peer_id] = 0.0


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	var nearby_employees: Array[int] = []
	for player: Player in interaction_area.players:
		if is_instance_valid(player) and player.rol == Statics.Role.EMPLOYEE and not player.marcado:
			nearby_employees.append(player.get_multiplayer_authority())
	for peer_id: int in _server_holds:
		if not nearby_employees.has(peer_id):
			_server_holds[peer_id] = 0.0
			continue
		_server_holds[peer_id] += delta
		if _server_holds[peer_id] >= time_to_complete:
			employee_objective_completed.emit()
			return


func reset_progress() -> void:
	_local_progress = 0.0
	for peer_id: int in _server_holds:
		_server_holds[peer_id] = 0.0
