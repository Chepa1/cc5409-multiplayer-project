@tool
extends Node3D

const RESULT_SCENE: PackedScene = preload("res://VictoryScene.tscn")
const MANAGER_WALL_COLOR: Color = Color(0.13, 0.14, 0.16, 1.0)

const SPAWN_EYE_HEIGHT: float = 0.62      # altura de la cámara del jugador (player.tscn)
const SPAWN_CAPSULE_RADIUS: float = 0.4
const SPAWN_CAPSULE_HEIGHT: float = 1.6

@export var player_scene: PackedScene
@export var npc_count: int = 3
@export var npc_reseat_interval: float = 15.0
@export_group("Spawn aleatorio")
@export var random_spawns: bool = true
@export var spawn_min_distance_shovel: float = 8.0
@export var spawn_min_distance_manager: float = 12.0
@export var spawn_min_separation: float = 1.0
@export var spawn_wall_margin: float = 0.15
@export var spawn_attempts: int = 300
@export_group("")

@export_group("Música")
@export var lobby_music: AudioStream = preload("res://lobby music.mp3")
@export var game_music: AudioStream = preload("res://game music.mp3")
@export_range(-40.0, 6.0, 0.5) var music_volume_db: float = -10.0
@export_group("")

var _music_player: AudioStreamPlayer = null

@onready var spawn_points: Node3D = $SpawnPoints
@onready var manager_spawn: Marker3D = $ShovelRespawnPoints/Point1/ManagerSpawn
@onready var players: Node3D = $Players
@onready var shovel: ShovelPalette = $ShovelPalette
@onready var shovel_respawn_points: Node3D = $ShovelRespawnPoints
@onready var shovel_timer: Timer = $ShovelRespawnPoints/Timer

var _shovel_points: Array[Marker3D] = []
var _current_shovel_point: int = 0
var _match_finished: bool = false

var _spawn_ids: PackedInt32Array = PackedInt32Array()
var _spawn_positions: PackedVector3Array = PackedVector3Array()
var _cajas_solidas: Array[CSGBox3D] = []
var _lobby_hud: LobbyHud = null
var _shovel_countdown_label: Label = null


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	_tint_manager_office_walls()
	if Engine.is_editor_hint():
		return
	_add_missing_asset_hitboxes()
	_asegurar_piso_lobby()
	if not Game.instance.match_started:
		_reproducir_musica(lobby_music)
		_iniciar_lobby()
		return
	_reproducir_musica(game_music)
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
	if Game.instance.tutorial_mode:
		_lobby_hud = LobbyHud.new()
		_lobby_hud.name = "TutorialHUD"
		add_child(_lobby_hud)
	shovel.employee_objective_completed.connect(_finish_match.bind(Statics.Role.EMPLOYEE))
	_setup_shovel_respawn()
	_setup_shovel_countdown()
	_setup_npcs()
	_setup_random_spawns()


func _process(_delta: float) -> void:
	if _shovel_countdown_label == null or Engine.is_editor_hint():
		return
	var seconds_left: float = shovel_timer.time_left
	var countdown_active: bool = not shovel_timer.is_stopped() \
		and seconds_left > 0.0 and seconds_left <= 10.0
	_shovel_countdown_label.visible = countdown_active
	if countdown_active:
		_shovel_countdown_label.text = "La pala cambia de posición en: %d s" % int(ceil(seconds_left))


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


func _setup_shovel_countdown() -> void:
	if _shovel_points.size() < 2:
		return

	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "ShovelCountdownHUD"
	layer.layer = 20
	add_child(layer)

	_shovel_countdown_label = Label.new()
	_shovel_countdown_label.name = "ShovelCountdown"
	_shovel_countdown_label.anchor_left = 0.5
	_shovel_countdown_label.anchor_right = 0.5
	_shovel_countdown_label.offset_left = -250.0
	_shovel_countdown_label.offset_right = 250.0
	_shovel_countdown_label.offset_top = 104.0
	_shovel_countdown_label.offset_bottom = 144.0
	_shovel_countdown_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_shovel_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shovel_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_shovel_countdown_label.add_theme_font_size_override("font_size", 20)
	_shovel_countdown_label.add_theme_color_override("font_color", Color.WHITE)
	_shovel_countdown_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_shovel_countdown_label.add_theme_constant_override("outline_size", 4)
	_shovel_countdown_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shovel_countdown_label.hide()
	layer.add_child(_shovel_countdown_label)


func _on_shovel_timer_timeout() -> void:
	if not multiplayer.is_server() or _shovel_points.size() < 2:
		return
	# Siguiente punto en orden: Point1 -> Point2 -> ... -> Point1 (siempre distinto al actual).
	var next_index: int = (_current_shovel_point + 1) % _shovel_points.size()
	_move_shovel_to.rpc(next_index)

func _setup_npcs() -> void:
	if npc_count <= 0:
		return
	var npc_manager: NpcManager = NpcManager.new()
	npc_manager.name = "NPCs"
	npc_manager.cantidad_npcs = npc_count
	npc_manager.intervalo_cambio = npc_reseat_interval
	add_child(npc_manager)

func _setup_random_spawns() -> void:
	if not random_spawns:
		return
	if multiplayer.is_server():
		# Espera breve para que existan todas las colisiones (muros CSG e hitboxes generados).
		get_tree().create_timer(0.2, true, true).timeout.connect(_compute_random_spawns)
	else:
		_request_spawn_positions.rpc_id(1)


func _compute_random_spawns() -> void:
	if not multiplayer.is_server() or _match_finished:
		return
	var floors: Array[AABB] = _get_office_floor_boxes()
	if floors.is_empty():
		push_warning("No hay pisos OfficeModule*/StaticBody3D/MeshFloor; se usan los SpawnPoints")
		return
	_cajas_solidas = _recolectar_cajas_solidas()
	var ids: PackedInt32Array = PackedInt32Array()
	var positions: PackedVector3Array = PackedVector3Array()
	for player_data: Statics.PlayerData in Game.instance.players:
		if player_data.role == Statics.Role.MANAGER:
			continue
		var spawn: Vector3 = _find_spawn_position(floors, positions)
		if not spawn.is_finite():
			push_warning("Sin spawn aleatorio para %d; queda en su SpawnPoint" % player_data.id)
			continue
		ids.append(player_data.id)
		positions.append(spawn)
	_spawn_ids = ids
	_spawn_positions = positions
	_apply_spawn_positions.rpc(ids, positions)


func _find_spawn_position(floors: Array[AABB], taken: PackedVector3Array) -> Vector3:
	var solid_exclude: Array[RID] = _get_body_rids(false)  # ignora jugadores
	var view_exclude: Array[RID] = _get_body_rids(true)    # ignora jugadores y NPCs
	var factor: float = 1.0
	for _ronda: int in 4:
		for _intento: int in spawn_attempts:
			var spawn: Vector3 = _validate_spawn(
				_random_floor_point(floors), taken, factor, solid_exclude, view_exclude
			)
			if spawn.is_finite():
				return spawn
		factor *= 0.7  # si no hay lugar, se relajan las distancias mínimas
	return Vector3.INF


func _validate_spawn(
	candidate: Vector3,
	taken: PackedVector3Array,
	factor: float,
	solid_exclude: Array[RID],
	view_exclude: Array[RID]
) -> Vector3:
	var flat: Vector2 = Vector2(candidate.x, candidate.z)
	for point: Marker3D in _shovel_points:
		var p: Vector3 = point.global_position
		if flat.distance_to(Vector2(p.x, p.z)) < spawn_min_distance_shovel * factor:
			return Vector3.INF
	var m: Vector3 = manager_spawn.global_position
	if flat.distance_to(Vector2(m.x, m.z)) < spawn_min_distance_manager * factor:
		return Vector3.INF
	for other: Vector3 in taken:
		if flat.distance_to(Vector2(other.x, other.z)) < spawn_min_separation:
			return Vector3.INF

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	# 1) Piso de oficina justo debajo (no una mesa ni otro mueble).
	var floor_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		candidate + Vector3.UP * 1.5, candidate + Vector3.DOWN * 0.5, 1, solid_exclude
	)
	var hit: Dictionary = space.intersect_ray(floor_ray)
	if hit.is_empty():
		return Vector3.INF
	var hit_pos: Vector3 = hit["position"]
	var hit_normal: Vector3 = hit["normal"]
	if hit_normal.y < 0.9 or absf(hit_pos.y - candidate.y) > 0.2:
		return Vector3.INF
	var center: Vector3 = hit_pos + Vector3.UP * (SPAWN_CAPSULE_HEIGHT * 0.5 + 0.05)
	var radio_seguro: float = SPAWN_CAPSULE_RADIUS + spawn_wall_margin
	for caja: CSGBox3D in _cajas_solidas:
		if _dentro_de_caja(caja, center, radio_seguro, SPAWN_CAPSULE_HEIGHT * 0.5):
			return Vector3.INF

	# 2) La cápsula del jugador (con margen) no toca muros, muebles ni NPCs.
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = SPAWN_CAPSULE_RADIUS + spawn_wall_margin
	capsule.height = SPAWN_CAPSULE_HEIGHT
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform = Transform3D(Basis.IDENTITY, center)
	query.collision_mask = 1
	query.exclude = solid_exclude
	if not space.intersect_shape(query, 1).is_empty():
		return Vector3.INF

	# 3) Fuera de la vista del supervisor: algo debe tapar la línea ojo a ojo.
	var eye: Vector3 = manager_spawn.global_position + Vector3.UP * SPAWN_EYE_HEIGHT
	var view_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		eye, center + Vector3.UP * SPAWN_EYE_HEIGHT, 1, view_exclude
	)
	if space.intersect_ray(view_ray).is_empty():
		return Vector3.INF
	return center


func _random_floor_point(floors: Array[AABB]) -> Vector3:
	var total: float = 0.0
	for box: AABB in floors:
		total += box.size.x * box.size.z
	var pick: float = randf() * total
	for box: AABB in floors:
		pick -= box.size.x * box.size.z
		if pick <= 0.0:
			return Vector3(
				randf_range(box.position.x, box.end.x),
				box.end.y,
				randf_range(box.position.z, box.end.z)
			)
	var last: AABB = floors[floors.size() - 1]
	return Vector3(last.get_center().x, last.end.y, last.get_center().z)


func _get_office_floor_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	for module: Node in get_children():
		if not module.name.begins_with("OfficeModule"):
			continue
		var floor_mesh: MeshInstance3D = module.get_node_or_null("StaticBody3D/MeshFloor") as MeshInstance3D
		if floor_mesh != null:
			boxes.append(floor_mesh.global_transform * floor_mesh.get_aabb())
	return boxes


func _get_body_rids(include_npcs: bool) -> Array[RID]:
	var rids: Array[RID] = []
	for body: Node in players.get_children():
		if body is CollisionObject3D:
			rids.append((body as CollisionObject3D).get_rid())
	var npcs: Node = get_node_or_null("NPCs")
	if include_npcs and npcs != null:
		for body: Node in npcs.get_children():
			if body is CollisionObject3D:
				rids.append((body as CollisionObject3D).get_rid())
	return rids


@rpc("any_peer", "call_remote", "reliable")
func _request_spawn_positions() -> void:
	if multiplayer.is_server() and not _spawn_ids.is_empty():
		_apply_spawn_positions.rpc_id(
			multiplayer.get_remote_sender_id(), _spawn_ids, _spawn_positions
		)


@rpc("authority", "call_local", "reliable")
func _apply_spawn_positions(ids: PackedInt32Array, positions: PackedVector3Array) -> void:
	for i: int in mini(ids.size(), positions.size()):
		var player: Player = players.get_node_or_null(str(ids[i])) as Player
		if player == null or player.sentado:
			continue
		player.velocity = Vector3.ZERO
		player.global_position = positions[i]
		
@rpc("authority", "call_local", "reliable")
func _move_shovel_to(index: int) -> void:
	if index < 0 or index >= _shovel_points.size():
		return
	_current_shovel_point = index
	shovel.global_position = _shovel_points[index].global_position
	shovel.reset_progress()
	shovel_timer.start()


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

# ============================== LOBBY ==============================

func _iniciar_lobby() -> void:
	(get_node("MapHUD") as CanvasLayer).hide()
	_lobby_hud = LobbyHud.new()
	_lobby_hud.name = "LobbyHUD"
	add_child(_lobby_hud)
	_lobby_hud.start_requested.connect(_on_lobby_start_requested)
	Game.instance.players_updated.connect(_sincronizar_jugadores_lobby)
	Game.instance.player_updated.connect(_on_lobby_player_updated)
	_sincronizar_jugadores_lobby()
	if multiplayer.is_server():
		Game.instance.refresh_role_settings()  # limpia roles de la partida anterior


func _on_lobby_player_updated(_id: int) -> void:
	_sincronizar_jugadores_lobby()


## Crea un Player por jugador conectado y borra a los que se fueron.
func _sincronizar_jugadores_lobby() -> void:
	if Game.instance.match_started or not is_inside_tree():
		return
	var ids: Array[int] = []
	for i: int in Game.instance.players.size():
		var data: Statics.PlayerData = Game.instance.players[i]
		ids.append(data.id)
		var jugador: Player = players.get_node_or_null(str(data.id)) as Player
		if jugador == null:
			jugador = player_scene.instantiate() as Player
			jugador.name = str(data.id)
			players.add_child(jugador)
			jugador.global_position = _posicion_spawn_lobby(i)
		jugador.setup_lobby(data, i)
	for hijo: Node in players.get_children():
		if not ids.has(String(hijo.name).to_int()) and not hijo.is_queued_for_deletion():
			hijo.queue_free()


func _posicion_spawn_lobby(indice: int) -> Vector3:
	# Opcional: crea Lobby/LobbySpawnPoints con Marker3D hijos para elegir los puntos.
	var marcadores: Node = get_node_or_null("Lobby/LobbySpawnPoints")
	if marcadores != null and marcadores.get_child_count() > 0:
		var marcador: Node3D = marcadores.get_child(indice % marcadores.get_child_count()) as Node3D
		if marcador != null:
			return marcador.global_position
	var piso: MeshInstance3D = get_node_or_null("Lobby/MeshFloor") as MeshInstance3D
	if piso == null:
		return Vector3.ZERO
	var caja: AABB = piso.global_transform * piso.get_aabb()
	var centro: Vector3 = Vector3(caja.get_center().x, caja.end.y, caja.get_center().z)
	var angulo: float = TAU * float(indice) / float(Statics.MAX_CLIENTS + 1)
	return centro + Vector3(cos(angulo), 0.0, sin(angulo)) * 1.5 \
		+ Vector3.UP * (SPAWN_CAPSULE_HEIGHT * 0.5 + 0.1)


## Lobby/MeshFloor no tiene colisión: se crea una caja delgada bajo el piso.
func _asegurar_piso_lobby() -> void:
	var piso: MeshInstance3D = get_node_or_null("Lobby/MeshFloor") as MeshInstance3D
	if piso == null or not piso.find_children("*", "CollisionShape3D", true, false).is_empty():
		return
	var caja: AABB = piso.global_transform * piso.get_aabb()
	var cuerpo: StaticBody3D = StaticBody3D.new()
	cuerpo.name = "LobbyFloorCollision"
	add_child(cuerpo)
	cuerpo.global_position = Vector3(caja.get_center().x, caja.end.y - 0.1, caja.get_center().z)
	var forma: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(caja.size.x, 0.2, caja.size.z)
	forma.shape = box
	cuerpo.add_child(forma)


func _on_lobby_start_requested() -> void:
	if not multiplayer.is_server() or Game.instance.match_started or not LobbyHud.puede_iniciar():
		return
	var manager_id: int = Game.instance.choose_manager() if Game.instance.use_roles else 0
	if Game.instance.use_roles and manager_id == 0:
		return
	_comenzar_partida.rpc(manager_id)


@rpc("authority", "call_local", "reliable")
func _comenzar_partida(manager_id: int) -> void:
	if Game.instance.use_roles and not Game.instance.apply_match_roles(manager_id):
		return
	Game.instance.match_started = true
	Game.instance.match_winner = Statics.Role.NONE
	for data: Statics.PlayerData in Game.instance.players:
		data.vote = false
	# Misma escena: ahora _ready() entra en modo partida.
	get_tree().change_scene_to_packed(Game.instance.main_scene)
	
func _reproducir_musica(stream: AudioStream) -> void:
	if stream == null:
		return
	# Loop por código, así no depende de la configuración de importación.
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "Music"
	_music_player.stream = stream
	_music_player.volume_db = -40.0
	# ALWAYS: sigue sonando aunque Office quede deshabilitado en la pantalla de resultado.
	_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music_player)
	_music_player.play()
	# Fade-in corto para que no parta de golpe.
	_music_player.create_tween().tween_property(_music_player, "volume_db", music_volume_db, 1.0)


## CSGBox3D cuya raíz CSG tiene colisión (murallas, tabiques, etc.).
## Las restas (ventanas, operation SUBTRACTION) no cuentan como sólido.
func _recolectar_cajas_solidas() -> Array[CSGBox3D]:
	var cajas: Array[CSGBox3D] = []
	for nodo: Node in find_children("*", "CSGBox3D", true, false):
		var caja: CSGBox3D = nodo as CSGBox3D
		if caja.operation != CSGShape3D.OPERATION_UNION or not caja.is_visible_in_tree():
			continue
		var raiz: CSGShape3D = caja
		while raiz.get_parent() is CSGShape3D:
			raiz = raiz.get_parent() as CSGShape3D
		if raiz.use_collision:
			cajas.append(caja)
	return cajas


## ¿La cápsula (centro, radio, media altura) se mete en la caja? Se evalúa en el
## espacio local de la caja, así funciona aunque esté rotada o escalada.
func _dentro_de_caja(caja: CSGBox3D, centro: Vector3, radio: float, media_altura: float) -> bool:
	var local: Vector3 = caja.global_transform.affine_inverse() * centro
	var escala: Vector3 = caja.global_basis.get_scale()
	var mitad: Vector3 = caja.size * 0.5
	return absf(local.x) < mitad.x + radio / escala.x \
		and absf(local.y) < mitad.y + media_altura / escala.y \
		and absf(local.z) < mitad.z + radio / escala.z
