@tool
extends Node3D

const RESULT_SCENE: PackedScene = preload("res://VictoryScene.tscn")
const MANAGER_WALL_COLOR: Color = Color(0.13, 0.14, 0.16, 1.0)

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
	_tint_manager_office_walls()
	if Engine.is_editor_hint():
		return
	_add_missing_asset_hitboxes()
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


func _tint_manager_office_walls() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = MANAGER_WALL_COLOR
	material.roughness = 0.85
	for wall: Node in find_children("Wall_Divider_A*", "Node3D", true, false):
		_apply_wall_material(wall, material)


func _apply_wall_material(node: Node, material: Material) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).material_override = material
	for child: Node in node.get_children():
		_apply_wall_material(child, material)


func _add_missing_asset_hitboxes() -> void:
	var targets: Array[Node] = find_children("*", "Node3D", true, false)
	for node: Node in targets:
		var target: Node3D = node as Node3D
		if not _needs_asset_hitbox(target.name) \
			or _has_matching_asset_ancestor(target) \
			or _has_hitbox(target):
			continue
		var bounds: AABB = _get_world_visual_bounds(target)
		if bounds.size.x <= 0.01 or bounds.size.y <= 0.01 or bounds.size.z <= 0.01:
			push_warning("No se pudo calcular el hitbox de %s" % target.get_path())
			continue

		var body := StaticBody3D.new()
		body.name = "GeneratedHitbox_%s" % target.name
		body.collision_layer = 1
		body.collision_mask = 1
		add_child(body)
		body.global_position = bounds.position + bounds.size * 0.5

		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = bounds.size + Vector3(0.04, 0.04, 0.04)
		shape.shape = box
		body.add_child(shape)


func _needs_asset_hitbox(node_name: String) -> bool:
	return not _asset_hitbox_category(node_name).is_empty()


func _asset_hitbox_category(node_name: String) -> String:
	if node_name.begins_with("Wall_Divider_A"):
		return "wall"
	if node_name.begins_with("Desk_") or node_name.begins_with("Table_OfficeDesk"):
		return "desk"
	if node_name.begins_with("Chair_"):
		return "chair"
	if node_name.begins_with("Vase_"):
		return "vase"
	if node_name.begins_with("PlantPot") \
		or node_name.begins_with("PlantType") \
		or node_name.begins_with("Plant_"):
		return "plant"
	return ""


func _has_matching_asset_ancestor(target: Node3D) -> bool:
	var category: String = _asset_hitbox_category(target.name)
	var ancestor: Node = target.get_parent()
	while ancestor != null and ancestor != self:
		if _asset_hitbox_category(ancestor.name) == category:
			return true
		ancestor = ancestor.get_parent()
	return false


func _has_hitbox(target: Node3D) -> bool:
	if not target.find_children("*", "CollisionShape3D", true, false).is_empty():
		return true

	var collision_name := ""
	match target.name:
		"PlantPotLargeC7":
			collision_name = "Plant_C7"
		"PlantPotLargeC8":
			collision_name = "Plant_C8"
		"PlantPotLargeC9":
			collision_name = "Plant_C9"
		"PlantPotLargeC10":
			collision_name = "Plant_C10"
	if collision_name.is_empty():
		return false
	var module: Node = target.get_parent()
	var asset_collisions: Node = module.get_node_or_null("AssetCollisions")
	return asset_collisions != null and asset_collisions.has_node(collision_name)


func _get_world_visual_bounds(target: Node3D) -> AABB:
	var visuals: Array[Node] = target.find_children("*", "VisualInstance3D", true, false)
	if target is VisualInstance3D:
		visuals.append(target)

	var bounds := AABB()
	var has_bounds := false
	for node: Node in visuals:
		var visual := node as VisualInstance3D
		if not visual.is_visible_in_tree():
			continue
		var local_bounds: AABB = visual.get_aabb()
		for x: int in range(2):
			for y: int in range(2):
				for z: int in range(2):
					var local_point: Vector3 = local_bounds.position + Vector3(
						local_bounds.size.x * x,
						local_bounds.size.y * y,
						local_bounds.size.z * z
					)
					var world_point: Vector3 = visual.global_transform * local_point
					if has_bounds:
						bounds = bounds.expand(world_point)
					else:
						bounds = AABB(world_point, Vector3.ZERO)
						has_bounds = true
	return bounds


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
