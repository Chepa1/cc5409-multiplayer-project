extends Node3D

const RESULT_SCENE: PackedScene = preload("res://VictoryScene.tscn")

@export var player_scene: PackedScene
@onready var spawn_points: Node3D = $SpawnPoints
@onready var manager_spawn: Marker3D = $ShovelRespawnPoints/Point1/ManagerSpawn
@onready var players: Node3D = $Players
@onready var shovel: ShovelPalette = $ShovelPalette
@onready var shovel_respawn_points: Node3D = $ShovelRespawnPoints
@onready var shovel_timer: Timer = $ShovelRespawnPoints/Timer

var _shovel_points: Array[Marker3D] = []
var _current_shovel_point: int = 0
var _match_finished: bool = false


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	for i: int in Game.instance.players.size():
		var player_data: Statics.PlayerData = Game.instance.players[i]
		var player_inst: Player = player_scene.instantiate() as Player
		player_inst.name = str(player_data.id)
		players.add_child(player_inst)
		player_inst.setup(player_data)
		if player_inst.is_multiplayer_authority():
			$MapHUD/Minimap.configure(self, player_inst, shovel)
		if player_data.role == Statics.Role.MANAGER:
			player_inst.global_position = manager_spawn.global_position
		else:
			player_inst.global_position = spawn_points.get_child(i).global_position
		if multiplayer.is_server() and player_data.role == Statics.Role.EMPLOYEE:
			player_inst.player_marked.connect(_check_manager_win, CONNECT_DEFERRED)
	shovel.employee_objective_completed.connect(_finish_match.bind(Statics.Role.EMPLOYEE))
	_setup_shovel_respawn()


func _setup_shovel_respawn() -> void:
	for child: Node in shovel_respawn_points.get_children():
		if child is Marker3D:
			_shovel_points.append(child as Marker3D)
	if _shovel_points.is_empty():
		push_warning("ShovelRespawnPoints no tiene Marker3D hijos")
		return
	# La pala parte en el primer punto (Point1).
	_move_shovel_to(0)
	shovel_timer.timeout.connect(_on_shovel_timer_timeout)
	# Solo el servidor decide cuándo y adónde se mueve la pala.
	if multiplayer.is_server():
		if shovel_timer.is_stopped():
			shovel_timer.start()
	else:
		shovel_timer.stop()


func _on_shovel_timer_timeout() -> void:
	if not multiplayer.is_server() or _shovel_points.size() < 2:
		return
	# Siguiente punto en orden: Point1 -> Point2 -> ... -> Point1 (siempre distinto al actual).
	var next_index: int = (_current_shovel_point + 1) % _shovel_points.size()
	_move_shovel_to.rpc(next_index)


@rpc("authority", "call_local", "reliable")
func _move_shovel_to(index: int) -> void:
	if index < 0 or index >= _shovel_points.size():
		return
	_current_shovel_point = index
	shovel.global_position = _shovel_points[index].global_position
	shovel.reset_progress()


func _check_manager_win() -> void:
	var has_employee: bool = false
	for child: Node in players.get_children():
		var player: Player = child as Player
		if player == null or player.rol != Statics.Role.EMPLOYEE:
			continue
		has_employee = true
		if not player.marcado:
			return
	if has_employee:
		_finish_match(Statics.Role.MANAGER)


func _finish_match(winner: Statics.Role) -> void:
	if multiplayer.is_server() and not _match_finished:
		_show_match_result.rpc(winner)


@rpc("authority", "call_local", "reliable")
func _show_match_result(winner: Statics.Role) -> void:
	if _match_finished:
		return
	_match_finished = true
	shovel_timer.stop()
	Game.instance.match_winner = winner
	_show_result_overlay.call_deferred()


func _show_result_overlay() -> void:
	# Keep network nodes available while peers receive the end of the match.
	process_mode = Node.PROCESS_MODE_DISABLED
	var overlay := CanvasLayer.new()
	overlay.name = "MatchResult"
	overlay.layer = 20
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(overlay)
	overlay.add_child(RESULT_SCENE.instantiate())
