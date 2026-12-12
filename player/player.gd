extends CharacterBody3D
class_name Player

signal player_marked

const MANAGER_GUN_SCENE: PackedScene = preload(
	"res://scenes/gun.tscn"
)
const BOSS_WEAPON_SCENE: PackedScene = preload("res://scenes/boss_weapon.tscn")
const FIRE_LETTER_SCENE: PackedScene = preload("res://scenes/fire_letter.tscn")
const MAX_MANAGER_AMMO: int = 10
const PRINTER_AMMO_PER_PRINT: int = 5
const PAPER_STACK_USE_RANGE: float = 3.0
const PAPER_STACK_COOLDOWN_MSEC: int = 2000
const MANAGER_LETTER_SPEED: float = 25.0
const EMPLOYEE_MODEL_SCENES: Array[PackedScene] = [
	preload("res://empleado.tscn"),
	preload("res://empleada.tscn"),
]
const SUPERVISOR_MODEL_SCENE: PackedScene = preload("res://supervisor.tscn")
const CHARACTER_MODEL_SCALE: float = 0.55
const STAMINA_SYNC_INTERVAL: float = 0.15
const STAMINA_REENTRY_MINIMUM: float = 0.25
const STAMINA_EXIT_RETRY_INTERVAL: float = 0.25

const META_OCUPANTE: StringName = &"ocupante_silla"

const SUPERVISOR_VIGNETTE_SHADER: String = """
shader_type canvas_item;

uniform float inner_radius = 0.3;
uniform float outer_radius = 0.75;
uniform float max_darkness = 0.95;

void fragment() {
	vec2 uv = UV - vec2(0.5);
	uv.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float oscuridad = smoothstep(inner_radius, outer_radius, length(uv));
	COLOR = vec4(0.0, 0.0, 0.0, oscuridad * max_darkness);
}
"""

static func silla_ocupada_por_otro(punto: Marker3D, quien: Object) -> bool:
	if punto == null or not punto.has_meta(META_OCUPANTE):
		return false
	var ocupante: Variant = punto.get_meta(META_OCUPANTE)
	return is_instance_valid(ocupante) and ocupante != quien
	
var rol: Statics.Role = Statics.Role.NONE
var en_lobby: bool = false
var _skin_lobby: int = -1
var pistola: Node3D = null
var pistola_externa: Node3D = null
var boss_weapon: Node = null
var _paper_stack_interaction_active: bool = false
var nombre_personaje: String = ""
var marcado: bool = false
@export var duracion_marca: float = 15.0
var tiempo_marca_local: float = 0.0
var temporizador_marca: Timer
var ultimo_disparo_ms: int = -100000
var ultimo_efecto_ms: int = -100000
var ultimo_uso_pila_hojas_ms: int = -100000
var cartas_restantes: int = 3
var _next_letter_id: int = 0
var _fire_letters: Dictionary = {}
@onready var contador_cartas: Label = $RoleAmmoHUD/Counter
@onready var weapon_prompt_label: Label = $RoleAmmoHUD/WeaponPrompt

@export var alcance_pistola: float = 30.0
@export var tiempo_entre_disparos: float = 0.5

signal sit_state_changed

@export var move_speed: float = 5
@export var jump_speed: float = 2
@export var acceleration: float = 20
@export var mouse_sensitivity: float = 0.005
@export var sit_height_scale: float = 0.55
@export var sit_visual_offset: float = 0.45
@export var sit_head_offset: float = 0.45
@export var stand_offset: float = 1.2
@export_range(0.1, 120.0, 0.1) var seated_stamina_seconds: float = 10.0
@export_range(0.1, 120.0, 0.1) var stamina_recharge_seconds: float = 6.0
@export_range(0.0, 1.5, 0.01) var supervisor_vision_inner: float = 0.3
@export_range(0.0, 1.5, 0.01) var supervisor_vision_outer: float = 0.75
@export_range(0.0, 1.0, 0.01) var supervisor_vision_darkness: float = 0.95
@export var supervisor_footstep_sound: AudioStream  # opcional; vacío = sonido generado
@export var supervisor_step_distance: float = 1.4   # metros entre pasos
@export var supervisor_steps_max_distance: float = 9.0  # más lejos que esto no se oye
@export var supervisor_steps_volume_db: float = -8.0
@onready var role_notice_timer: Timer = $RoleNoticeTimer
@onready var role_hud: CanvasLayer = $RoleHUD
@onready var role_label: Label = $RoleHUD/RoleLabel
@onready var head: Node3D = $Head
@onready var camera_3d: Camera3D = $Head/Camera3D
@onready var nose: MeshInstance3D = $Head/Nose
@onready var visual_root: Node3D = $VisualRoot
@onready var label_3d: Label3D = $Label3D
@onready var input_synchronizer: InputSynchronizer = $InputSynchronizer
@onready var sync_timer: Timer = $SyncTimer
@onready var mesh: MeshInstance3D = $MeshInstance3D
@onready var collision: CollisionShape3D = $CollisionShape3D
@onready var stamina_hud: CanvasLayer = $StaminaHUD
@onready var stamina_bar: ProgressBar = $StaminaHUD/Bar
@onready var stamina_alarm: AudioStreamPlayer3D = $StaminaAlarm
@onready var alarm_beacon: OmniLight3D = $AlarmBeacon
@onready var aim_hud: CanvasLayer = $AimHUD

var _stamina: float = 1.0
var _stamina_exhausted: bool = false
var _stamina_sync_remaining: float = 0.0
var _last_stamina_sent: float = 1.0
var _stamina_exit_retry: float = 0.0

var sentado: bool = false
var available_sit_points: Array[Marker3D] = []
var silla_actual: Marker3D = null
var posicion_salida_silla: Vector3 = Vector3.ZERO
var posicion_antes_sentarse: Vector3 = Vector3.ZERO
var posicion_silla_actual: Vector3 = Vector3.ZERO
var rotacion_silla_actual: float = 0.0
var mesh_scale_original: Vector3
var mesh_position_original: Vector3
var collision_scale_original: Vector3
var collision_position_original: Vector3
var head_position_original: Vector3
var label_position_original: Vector3
var visual_scale_original: Vector3
var visual_position_original: Vector3
static var _sonido_paso_generado: AudioStreamWAV = null
var _pasos_player: AudioStreamPlayer3D = null
var _pasos_ultima_pos: Vector3 = Vector3.ZERO
var _pasos_recorrido: float = 0.0
var _tutorial_front_camera: bool = false
var _first_person_camera_transform: Transform3D


func _ready() -> void:
	sync_timer.timeout.connect(on_sync_timeout)
	role_notice_timer.timeout.connect(role_hud.hide)
	role_hud.hide()
	temporizador_marca = Timer.new()
	temporizador_marca.one_shot = true
	add_child(temporizador_marca)
	temporizador_marca.timeout.connect(_marca_vencida_servidor)
	mesh_scale_original = mesh.scale
	mesh_position_original = mesh.position
	collision_scale_original = collision.scale
	collision_position_original = collision.position
	head_position_original = head.position
	label_position_original = label_3d.position
	visual_scale_original = visual_root.scale
	visual_position_original = visual_root.position
	_first_person_camera_transform = camera_3d.transform
	configurar_boton_disparo()


func configurar_boton_disparo() -> void:
	# Permite disparar con clic izquierdo incluso si shoot aún no existe.
	if not InputMap.has_action("shoot"):
		InputMap.add_action("shoot")
	for entrada: InputEvent in InputMap.action_get_events("shoot"):
		if entrada is InputEventMouseButton:
			var boton: InputEventMouseButton = entrada as InputEventMouseButton
			if boton.button_index == MOUSE_BUTTON_LEFT:
				return
	var clic: InputEventMouseButton = InputEventMouseButton.new()
	clic.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("shoot", clic)


func _input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return

	if event.is_action_pressed("test"):
		test.rpc()

	if event.is_action_pressed("sit"):
		if sentado:
			intentar_levantarse()
		else:
			buscar_silla()

	if event.is_action_pressed("shoot") and not en_lobby:
		# El primer clic captura el mouse; los siguientes disparan.
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
			return
		if rol == Statics.Role.MANAGER and boss_weapon != null:
			boss_weapon.call("fire_letter")
			get_viewport().set_input_as_handled()


func add_sit_point(point: Marker3D) -> void:
	if not available_sit_points.has(point):
		available_sit_points.append(point)

func remove_sit_point(point: Marker3D) -> void:
	available_sit_points.erase(point)

func silla_cercana() -> Marker3D:
	var silla_mas_cercana: Marker3D = null
	var menor_distancia: float = INF
	for punto: Marker3D in available_sit_points:
		if is_instance_valid(punto) and not Player.silla_ocupada_por_otro(punto, self):
			var distancia: float = global_position.distance_to(punto.global_position)
			if distancia < menor_distancia:
				menor_distancia = distancia
				silla_mas_cercana = punto
	return silla_mas_cercana

func buscar_silla() -> void:
	if rol == Statics.Role.MANAGER: return
	if rol == Statics.Role.EMPLOYEE and _stamina_exhausted:
		return
	var silla: Marker3D = silla_cercana()
	if silla != null:
		sentarse.rpc(silla.global_position, silla.global_rotation.y)

@rpc("authority", "call_local", "reliable")
func sentarse(posicion_silla: Vector3, rotacion_silla: float) -> void:
	posicion_antes_sentarse = global_position
	posicion_silla_actual = posicion_silla
	rotacion_silla_actual = rotacion_silla
	sentado = true
	sit_state_changed.emit()
	velocity = Vector3.ZERO
	global_position = posicion_silla
	# La salida queda detrás de la silla, aunque el jugador gire la cámara.
	posicion_salida_silla = posicion_silla + Vector3.BACK.rotated(
		Vector3.UP, rotacion_silla
	) * stand_offset
	head.rotation.y = rotacion_silla - global_rotation.y
	input_synchronizer.head_rotation = head.rotation.y
	visual_root.scale = visual_scale_original
	visual_root.scale.y *= sit_height_scale
	visual_root.position = visual_position_original
	mesh.scale = mesh_scale_original
	mesh.position = mesh_position_original
	collision.scale = collision_scale_original
	collision.position = collision_position_original
	head.position = head_position_original + Vector3(0, -0.4, 0)
	label_3d.position = label_position_original + Vector3(0, -0.4, 0)
	_ocupar_silla(_buscar_punto_silla(posicion_silla))

func intentar_levantarse() -> void:
	if not sentado or not is_multiplayer_authority():
		return
	var destino: Variant = buscar_salida_segura()
	if destino != null:
		# Todos los pares reciben la misma posición elegida por el jugador local.
		levantarse.rpc(destino)

func buscar_salida_segura() -> Variant:
	# Primero detrás; si está bloqueado, probar diagonales y los lados.
	var angulos: Array[float] = [0.0, PI / 4.0, -PI / 4.0, PI / 2.0, -PI / 2.0, PI * 0.75, -PI * 0.75, PI]
	for distancia: float in [stand_offset, stand_offset + 0.3, stand_offset + 0.6]:
		for angulo: float in angulos:
			var candidato: Vector3 = posicion_silla_actual + Vector3.BACK.rotated(
				Vector3.UP, rotacion_silla_actual + angulo
			) * distancia
			var destino: Variant = validar_salida(candidato)
			if destino != null:
				return destino
	# La posición de aproximación suele ser útil en rincones estrechos.
	return validar_salida(posicion_antes_sentarse)

func validar_salida(candidato: Vector3) -> Variant:
	var espacio: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var suelo: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		candidato + Vector3.UP, candidato + Vector3.DOWN * 2.0, collision_mask, [get_rid()]
	)
	var impacto: Dictionary = espacio.intersect_ray(suelo)
	if impacto.is_empty():
		return null
	var punto_suelo: Vector3 = impacto.position
	var normal_suelo: Vector3 = impacto.normal
	# Evitar usar una mesa o el asiento como suelo de salida.
	if normal_suelo.y < 0.7 or punto_suelo.y > posicion_silla_actual.y - 0.25:
		return null
	var capsula: CapsuleShape3D = collision.shape as CapsuleShape3D
	if capsula == null:
		return null
	candidato.y = punto_suelo.y + capsula.height * 0.5 - collision.position.y + 0.02
	var trayecto: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		posicion_silla_actual, candidato, collision_mask, [get_rid()]
	)
	if not espacio.intersect_ray(trayecto).is_empty():
		return null
	var consulta: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	consulta.shape = capsula
	consulta.transform = collision.global_transform
	consulta.transform.origin = candidato + global_basis * collision.position
	consulta.collision_mask = collision_mask
	consulta.exclude = [get_rid()]
	consulta.margin = 0.01
	if not espacio.intersect_shape(consulta, 1).is_empty():
		return null
	return candidato

@rpc("authority", "call_local", "reliable")
func levantarse(posicion_segura: Vector3) -> void:
	if not sentado:
		return
	sentado = false
	sit_state_changed.emit()
	_liberar_silla()
	mesh.scale = mesh_scale_original
	mesh.position = mesh_position_original
	visual_root.scale = visual_scale_original
	visual_root.position = visual_position_original
	collision.scale = collision_scale_original
	collision.position = collision_position_original
	head.position = head_position_original
	label_3d.position = label_position_original
	velocity = Vector3.ZERO
	global_position = posicion_segura
func _buscar_punto_silla(posicion: Vector3) -> Marker3D:
	for nodo: Node in get_tree().get_nodes_in_group("sit_points"):
		var punto: Marker3D = nodo as Marker3D
		if punto != null and punto.global_position.distance_squared_to(posicion) < 0.0025:
			return punto
	return null


func _ocupar_silla(punto: Marker3D) -> void:
	_liberar_silla()
	silla_actual = punto
	if punto != null:
		punto.set_meta(META_OCUPANTE, self)


func _liberar_silla() -> void:
	if is_instance_valid(silla_actual):
		var ocupante: Variant = silla_actual.get_meta(META_OCUPANTE, null)
		if is_instance_valid(ocupante) and ocupante == self:
			silla_actual.remove_meta(META_OCUPANTE)
	silla_actual = null
	
func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if Game.instance.tutorial_mode and key_event.pressed and not key_event.echo \
			and key_event.keycode == KEY_V:
			toggle_tutorial_camera()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mouse_event: InputEventMouseMotion = event as InputEventMouseMotion
		head.rotate_y(-mouse_event.relative.x * mouse_sensitivity)
		if _tutorial_front_camera:
			visual_root.rotation.y = head.rotation.y
		camera_3d.rotate_x(-mouse_event.relative.y * mouse_sensitivity)
		camera_3d.rotation.x = clamp(
			camera_3d.rotation.x,
			deg_to_rad(-80),
			deg_to_rad(80)
		)
		input_synchronizer.head_rotation = head.rotation.y

	if Input.is_action_just_pressed("escape"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return

	if event is InputEventMouseButton and event.is_pressed():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return


func toggle_tutorial_camera() -> void:
	if not Game.instance.tutorial_mode or not is_multiplayer_authority():
		return
	_tutorial_front_camera = not _tutorial_front_camera
	if _tutorial_front_camera:
		visual_root.visible = true
		visual_root.rotation.y = head.rotation.y
		camera_3d.position = Vector3(0.0, 1.4, -2.5)
		camera_3d.rotation = Vector3(deg_to_rad(-8.0), PI, 0.0)
	else:
		camera_3d.transform = _first_person_camera_transform
		visual_root.visible = false


func setup(player_data: Statics.PlayerData) -> void:
	rol = player_data.role
	nombre_personaje = player_data.name
	label_3d.text = nombre_personaje
	var viewer: Statics.PlayerData = Game.instance.get_current_player()
	label_3d.visible = viewer == null or viewer.role != Statics.Role.MANAGER
	set_multiplayer_authority(player_data.id, true)
	if is_multiplayer_authority():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	configurar_modelo_personaje(player_data)
	camera_3d.current = is_multiplayer_authority()
	stamina_hud.visible = is_multiplayer_authority() and rol == Statics.Role.EMPLOYEE
	contador_cartas.visible = is_multiplayer_authority() and rol == Statics.Role.MANAGER
	weapon_prompt_label.visible = is_multiplayer_authority() and rol == Statics.Role.MANAGER
	contador_cartas.text = "Cartas de despido: %d" % cartas_restantes
	role_label.text = ""
	match player_data.role:
		Statics.Role.EMPLOYEE:
			role_label.text = "No dejes que tu jefe te vea! Encuentra la pala y gana ese ascenso."
		Statics.Role.MANAGER:
			role_label.text = "Tus empleados se están saltando el trabajo ¡Atrápalos!"
	role_notice_timer.stop()
	role_hud.visible = is_multiplayer_authority() and Game.instance.use_roles and not role_label.text.is_empty()
	if role_hud.visible:
		role_notice_timer.start()
	if rol == Statics.Role.MANAGER:
		configurar_pistola()
		configurar_boss_weapon()
		_crear_vineta_supervisor()
		_configurar_pasos_supervisor()
	elif boss_weapon != null:
		boss_weapon.queue_free()
		boss_weapon = null
	if is_multiplayer_authority():
		sync_timer.start()


func configurar_boss_weapon() -> void:
	if not can_use_boss_weapon() or boss_weapon != null:
		return
	var instancia: Node = BOSS_WEAPON_SCENE.instantiate()
	if not instancia is Node3D:
		push_error("boss_weapon.tscn necesita un nodo raíz Node3D")
		instancia.free()
		return
	instancia.set("owner_player", self)
	instancia.set("max_ammo", MAX_MANAGER_AMMO)
	camera_3d.add_child(instancia)
	boss_weapon = instancia
	boss_weapon.connect("ammo_changed", _on_boss_weapon_ammo_changed)
	boss_weapon.connect("prompt_changed", _on_boss_weapon_prompt_changed)
	boss_weapon.call("set_ammo", cartas_restantes)

func _crear_vineta_supervisor() -> void:
	if not is_multiplayer_authority() or rol != Statics.Role.MANAGER:
		return
	if has_node("SupervisorVignette"):
		return
	var capa: CanvasLayer = CanvasLayer.new()
	capa.name = "SupervisorVignette"
	capa.layer = -1  # encima del mundo 3D, debajo de HUD, mira y minimapa
	add_child(capa)

	var shader: Shader = Shader.new()
	shader.code = SUPERVISOR_VIGNETTE_SHADER
	var material_vineta: ShaderMaterial = ShaderMaterial.new()
	material_vineta.shader = shader
	material_vineta.set_shader_parameter("inner_radius", supervisor_vision_inner)
	material_vineta.set_shader_parameter("outer_radius", supervisor_vision_outer)
	material_vineta.set_shader_parameter("max_darkness", supervisor_vision_darkness)

	var rect: ColorRect = ColorRect.new()
	rect.name = "Vignette"
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE  # no bloquea clics
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.material = material_vineta
	capa.add_child(rect)
	
func _configurar_pasos_supervisor() -> void:
	# Solo los demás jugadores escuchan los pasos de la jefatura.
	if rol != Statics.Role.MANAGER or is_multiplayer_authority() or _pasos_player != null:
		return
	_pasos_player = AudioStreamPlayer3D.new()
	_pasos_player.name = "SupervisorSteps"
	if supervisor_footstep_sound != null:
		_pasos_player.stream = supervisor_footstep_sound
	else:
		_pasos_player.stream = _obtener_sonido_paso()
	_pasos_player.position = Vector3(0.0, -0.7, 0.0)  # a la altura de los pies
	_pasos_player.unit_size = 2.0
	_pasos_player.max_distance = supervisor_steps_max_distance
	_pasos_player.volume_db = supervisor_steps_volume_db
	_pasos_player.max_polyphony = 2
	add_child(_pasos_player)
	_pasos_ultima_pos = global_position


func _actualizar_pasos_supervisor(delta: float) -> void:
	if _pasos_player == null:
		return
	var actual: Vector3 = global_position
	var movimiento: float = Vector2(
		actual.x - _pasos_ultima_pos.x, actual.z - _pasos_ultima_pos.z
	).length()
	_pasos_ultima_pos = actual
	# Teletransporte o sentado: reiniciar la cuenta.
	if sentado or movimiento > 2.0:
		_pasos_recorrido = 0.0
		return
	# Ignorar saltos en el aire y los micro-ajustes de la sincronización de red.
	if not is_on_floor() or movimiento < 0.8 * delta:
		return
	_pasos_recorrido += movimiento
	if _pasos_recorrido >= supervisor_step_distance:
		_pasos_recorrido = 0.0
		_pasos_player.pitch_scale = randf_range(0.85, 1.15)
		_pasos_player.play()


## "Toc" suave de paso generado por código (ruido grave con caída rápida).
static func _obtener_sonido_paso() -> AudioStreamWAV:
	if _sonido_paso_generado != null:
		return _sonido_paso_generado
	const MIX_RATE: int = 22050
	var muestras: int = int(MIX_RATE * 0.14)
	var datos: PackedByteArray = PackedByteArray()
	datos.resize(muestras * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 12345
	var filtrado: float = 0.0
	for i: int in muestras:
		var t: float = float(i) / MIX_RATE
		var envolvente: float = exp(-t * 38.0) * minf(1.0, t * 400.0)
		filtrado = lerpf(filtrado, rng.randf_range(-1.0, 1.0), 0.18)  # filtro pasa-bajos
		var golpe: float = sin(TAU * 70.0 * t) * 0.6
		var muestra: float = clampf((filtrado * 1.4 + golpe) * envolvente, -1.0, 1.0)
		datos.encode_s16(i * 2, int(muestra * 32767.0 * 0.8))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = datos
	_sonido_paso_generado = wav
	return wav
	
func can_use_boss_weapon() -> bool:
	return rol == Statics.Role.MANAGER and is_multiplayer_authority()


func _on_boss_weapon_ammo_changed(current: int, _maximum: int) -> void:
	contador_cartas.text = "Cartas de despido: %d" % current


func _on_boss_weapon_prompt_changed(text: String) -> void:
	weapon_prompt_label.text = text
	weapon_prompt_label.visible = can_use_boss_weapon() and not text.is_empty()


func request_paper_stack_ammo(stack_path: NodePath) -> void:
	if not can_use_boss_weapon() or stack_path.is_empty():
		return
	if multiplayer.is_server():
		_add_paper_stack_ammo_on_server(stack_path)
	else:
		_request_paper_stack_ammo.rpc_id(1, stack_path)


@rpc("any_peer", "call_remote", "reliable")
func _request_paper_stack_ammo(stack_path: NodePath) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != get_multiplayer_authority():
		return
	if rol != Statics.Role.MANAGER or stack_path.is_empty():
		return
	_add_paper_stack_ammo_on_server(stack_path)


func _add_paper_stack_ammo_on_server(stack_path: NodePath) -> void:
	var current_scene: Node = get_tree().current_scene
	if current_scene == null:
		return
	var stack_node: Node = current_scene.get_node_or_null(stack_path)
	if not stack_node is PaperStack:
		return
	var stack: PaperStack = stack_node as PaperStack
	if global_position.distance_to(stack.global_position) > PAPER_STACK_USE_RANGE:
		return
	var now: int = Time.get_ticks_msec()
	if now - ultimo_uso_pila_hojas_ms < PAPER_STACK_COOLDOWN_MSEC:
		return
	if cartas_restantes >= MAX_MANAGER_AMMO:
		_broadcast_manager_ammo()
		return
	ultimo_uso_pila_hojas_ms = now
	cartas_restantes = mini(
		cartas_restantes + PRINTER_AMMO_PER_PRINT,
		MAX_MANAGER_AMMO
	)
	_broadcast_manager_ammo()


func _broadcast_manager_ammo() -> void:
	_apply_manager_ammo(cartas_restantes)
	_receive_manager_ammo.rpc(cartas_restantes)


@rpc("any_peer", "call_remote", "reliable")
func _receive_manager_ammo(amount: int) -> void:
	if multiplayer.get_remote_sender_id() != 1 or rol != Statics.Role.MANAGER:
		return
	_apply_manager_ammo(amount)


func _apply_manager_ammo(amount: int) -> void:
	cartas_restantes = clampi(amount, 0, MAX_MANAGER_AMMO)
	contador_cartas.text = "Cartas de despido: %d" % cartas_restantes
	if boss_weapon != null:
		boss_weapon.call("set_ammo", cartas_restantes)


func request_letter_shot(origin: Vector3, velocity: Vector3) -> void:
	if not can_use_boss_weapon():
		return
	if multiplayer.is_server():
		launch_letter_on_server(origin, velocity)
	else:
		_request_letter_shot.rpc_id(1, origin, velocity)


@rpc("any_peer", "call_remote", "reliable")
func _request_letter_shot(origin: Vector3, velocity: Vector3) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != get_multiplayer_authority():
		return
	launch_letter_on_server(origin, velocity)


func launch_letter_on_server(origin: Vector3, velocity: Vector3) -> void:
	if not multiplayer.is_server() or rol != Statics.Role.MANAGER:
		return
	if not origin.is_finite() or not velocity.is_finite():
		_broadcast_manager_ammo()
		return
	if velocity.length_squared() < 1.0 or velocity.length() > MANAGER_LETTER_SPEED * 1.1:
		_broadcast_manager_ammo()
		return
	var direction: Vector3 = velocity.normalized()
	if absf(direction.dot(Vector3.UP)) > 0.98:
		_broadcast_manager_ammo()
		return
	if origin.distance_to(head.global_position) > 2.0:
		_broadcast_manager_ammo()
		return
	var now: int = Time.get_ticks_msec()
	if now - ultimo_disparo_ms < int(tiempo_entre_disparos * 1000.0) \
		or cartas_restantes <= 0:
		_broadcast_manager_ammo()
		return

	ultimo_disparo_ms = now
	cartas_restantes -= 1
	_broadcast_manager_ammo()
	var letter_id: int = _next_letter_id
	_next_letter_id += 1
	_create_fire_letter(letter_id, origin, direction, true)
	_receive_fire_letter_spawn.rpc(letter_id, origin, direction)


@rpc("any_peer", "call_remote", "reliable")
func _receive_fire_letter_spawn(
	letter_id: int,
	origin: Vector3,
	direction: Vector3
) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	_create_fire_letter(letter_id, origin, direction, false)


func _create_fire_letter(
	letter_id: int,
	origin: Vector3,
	direction: Vector3,
	server_authoritative: bool
) -> void:
	var instance: Node = FIRE_LETTER_SCENE.instantiate()
	if not instance is RigidBody3D:
		push_error("fire_letter.tscn necesita un nodo raíz RigidBody3D")
		instance.free()
		return
	instance.call("configure", self, letter_id, server_authoritative)
	get_tree().current_scene.add_child(instance)
	var letter: RigidBody3D = instance as RigidBody3D
	letter.global_transform = Transform3D(
		Basis.looking_at(direction, Vector3.UP),
		origin
	)
	letter.linear_velocity = direction * MANAGER_LETTER_SPEED
	letter.add_collision_exception_with(self)
	_fire_letters[letter_id] = letter


func despawn_fire_letter(letter_id: int) -> void:
	if not multiplayer.is_server():
		return
	_remove_fire_letter(letter_id)
	_receive_fire_letter_despawn.rpc(letter_id)


@rpc("any_peer", "call_remote", "reliable")
func _receive_fire_letter_despawn(letter_id: int) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	_remove_fire_letter(letter_id)


func _remove_fire_letter(letter_id: int) -> void:
	var letter: Node = _fire_letters.get(letter_id) as Node
	if letter == null:
		return
	_fire_letters.erase(letter_id)
	if is_instance_valid(letter):
		letter.queue_free()


func fire() -> void:
	if not multiplayer.is_server() or rol != Statics.Role.EMPLOYEE or sentado:
		return
	activar_marca_servidor()


func configurar_modelo_personaje(player_data: Statics.PlayerData) -> void:
	match player_data.role:
		Statics.Role.EMPLOYEE:
			var posicion_actual: int = (
				player_data.index if player_data.index >= 0 else player_data.id
			)
			var indice_modelo: int = 0
			for otro_jugador: Statics.PlayerData in Game.instance.players:
				if otro_jugador.role != Statics.Role.EMPLOYEE:
					continue
				var otra_posicion: int = (
					otro_jugador.index if otro_jugador.index >= 0 else otro_jugador.id
				)
				if otra_posicion < posicion_actual:
					indice_modelo += 1
			_instanciar_modelo(
				EMPLOYEE_MODEL_SCENES[indice_modelo % EMPLOYEE_MODEL_SCENES.size()], "Empleado"
			)
		Statics.Role.MANAGER:
			_instanciar_modelo(SUPERVISOR_MODEL_SCENE, "Supervisor")
		_:
			for modelo_anterior: Node in visual_root.get_children():
				modelo_anterior.free()
			visual_root.visible = false
			mesh.visible = true
			nose.visible = true


func _instanciar_modelo(escena_modelo: PackedScene, nombre_modelo: String) -> void:
	for modelo_anterior: Node in visual_root.get_children():
		modelo_anterior.free()
	var instancia: Node3D = escena_modelo.instantiate() as Node3D
	if instancia == null:
		push_error("La escena del personaje debe tener un nodo raíz Node3D")
		return
	var jugador_modelo: CharacterBody3D = (
		instancia.get_node_or_null("player") as CharacterBody3D
	)
	if jugador_modelo == null:
		push_error("La escena del personaje necesita un nodo player CharacterBody3D")
		instancia.free()
		return
	var modelo: Node3D = jugador_modelo.get_node_or_null(nombre_modelo) as Node3D
	if modelo == null:
		push_error("No se encontró el nodo visual %s en la escena del personaje" % nombre_modelo)
		instancia.free()
		return
	jugador_modelo.collision_layer = 0
	jugador_modelo.collision_mask = 0
	for nodo: Node in jugador_modelo.get_children():
		if nodo == modelo:
			continue
		if nodo is VisualInstance3D:
			(nodo as VisualInstance3D).visible = false
		elif nodo is CollisionShape3D:
			(nodo as CollisionShape3D).disabled = true
		elif nodo is Camera3D:
			(nodo as Camera3D).current = false
	for nodo_raiz: Node in instancia.get_children():
		if nodo_raiz is VisualInstance3D:
			(nodo_raiz as VisualInstance3D).visible = false
	visual_root.add_child(instancia)
	visual_root.scale = Vector3.ONE * CHARACTER_MODEL_SCALE
	visual_root.visible = not is_multiplayer_authority()
	visual_scale_original = visual_root.scale
	visual_position_original = visual_root.position
	mesh.visible = false
	nose.visible = false

## Lobby: skin de empleado y SIN rol, sin estamina, armas, marcas ni victoria/derrota.
func setup_lobby(player_data: Statics.PlayerData, indice_skin: int) -> void:
	var primera_vez: bool = not en_lobby
	en_lobby = true
	rol = Statics.Role.NONE
	nombre_personaje = player_data.name
	label_3d.text = nombre_personaje
	label_3d.visible = true
	set_multiplayer_authority(player_data.id, true)
	if indice_skin != _skin_lobby:
		_skin_lobby = indice_skin
		_instanciar_modelo(
			EMPLOYEE_MODEL_SCENES[posmod(indice_skin, EMPLOYEE_MODEL_SCENES.size())], "Empleado"
		)
	camera_3d.current = is_multiplayer_authority()
	stamina_hud.visible = false
	contador_cartas.visible = false
	weapon_prompt_label.visible = false
	role_hud.visible = false
	if not primera_vez:
		return
	if is_multiplayer_authority():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		# El input solo se envía a quienes ya crearon este nodo (ver abajo).
		input_synchronizer.public_visibility = false
		sync_timer.start()
		if not multiplayer.get_peers().is_empty():
			_pedir_aviso_lobby.rpc()
	else:
		_avisar_nodo_lobby_listo.rpc_id(player_data.id)


@rpc("any_peer", "call_remote", "reliable")
func _pedir_aviso_lobby() -> void:
	var remitente: int = multiplayer.get_remote_sender_id()
	if remitente == get_multiplayer_authority():
		_avisar_nodo_lobby_listo.rpc_id(remitente)


@rpc("any_peer", "call_remote", "reliable")
func _avisar_nodo_lobby_listo() -> void:
	if is_multiplayer_authority():
		input_synchronizer.set_visibility_for(multiplayer.get_remote_sender_id(), true) 
		
@rpc("authority", "call_local", "unreliable_ordered")
func test() -> void:
	Debug.log("meh")

func _physics_process(delta: float) -> void:
	if rol == Statics.Role.EMPLOYEE:
		if multiplayer.is_server():
			_update_stamina_on_server(delta)
		if sentado and _stamina_exhausted and is_multiplayer_authority():
			_stamina_exit_retry -= delta
			if _stamina_exit_retry <= 0.0:
				_stamina_exit_retry = STAMINA_EXIT_RETRY_INTERVAL
				intentar_levantarse()
	if sentado:
		velocity = Vector3.ZERO
		return

	if not is_on_floor():
		velocity += get_gravity() * delta

	if input_synchronizer.jump:
		if is_on_floor():
			velocity.y = jump_speed
		input_synchronizer.jump = false

	var move_input: Vector2 = input_synchronizer.move_input
	var direction: Vector3 = Vector3(move_input.x, 0, move_input.y).rotated(
		Vector3.UP, input_synchronizer.head_rotation
	).normalized()
	var target: Vector2 = Vector2(direction.x, direction.z) * move_speed
	var current: Vector2 = Vector2(velocity.x, velocity.z)
	var result: Vector2 = current.move_toward(target, acceleration * delta)
	velocity.x = result.x
	velocity.z = result.y
	move_and_slide()


func _update_stamina_on_server(delta: float) -> void:
	if sentado:
		_stamina = move_toward(_stamina, 0.0, delta / seated_stamina_seconds)
		if _stamina == 0.0 and not _stamina_exhausted:
			_stamina_exhausted = true
			_start_stamina_alarm()
			if not multiplayer.get_peers().is_empty():
				_receive_stamina_alarm.rpc()
	else:
		_stamina = move_toward(_stamina, 1.0, delta / stamina_recharge_seconds)
		if _stamina >= STAMINA_REENTRY_MINIMUM:
			_stamina_exhausted = false
	if is_multiplayer_authority():
		_update_stamina_bar()
		return
	_stamina_sync_remaining -= delta
	if _stamina_sync_remaining <= 0.0 and _stamina != _last_stamina_sent \
		and multiplayer.get_peers().has(get_multiplayer_authority()):
		_stamina_sync_remaining = STAMINA_SYNC_INTERVAL
		_last_stamina_sent = _stamina
		_receive_stamina.rpc_id(get_multiplayer_authority(), _stamina, _stamina_exhausted)


@rpc("any_peer", "call_remote", "reliable")
func _receive_stamina(fraction: float, exhausted: bool) -> void:
	if multiplayer.get_remote_sender_id() != 1 or not is_multiplayer_authority():
		return
	_stamina = fraction
	_stamina_exhausted = exhausted
	_update_stamina_bar()


@rpc("any_peer", "call_remote", "reliable")
func _receive_stamina_alarm() -> void:
	if multiplayer.get_remote_sender_id() != 1 or rol != Statics.Role.EMPLOYEE:
		return
	if is_multiplayer_authority():
		_stamina = 0.0
		_stamina_exhausted = true
		_update_stamina_bar()
	_start_stamina_alarm()


func _start_stamina_alarm() -> void:
	_stamina_exit_retry = 0.0
	stamina_alarm.play()


func _update_stamina_bar() -> void:
	stamina_bar.value = _stamina * stamina_bar.max_value
	stamina_bar.self_modulate = Color(1.0, 0.58, 0.46) if _stamina_exhausted else Color.WHITE


func on_sync_timeout() -> void:
	_sync.rpc(global_position, velocity)

@rpc("authority", "call_remote", "reliable")
func _sync(pos: Vector3, vel: Vector3) -> void:
	global_position = global_position.lerp(pos, 0.5)
	velocity = velocity.lerp(vel, 0.5)

func _process(delta: float) -> void:
	alarm_beacon.visible = stamina_alarm.playing and fmod(stamina_alarm.get_playback_position(), 0.5) < 0.25
	var apuntando: bool = (
		is_multiplayer_authority()
		and rol == Statics.Role.MANAGER
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and not _paper_stack_interaction_active
	)
	aim_hud.visible = apuntando
	if pistola != null:
		_set_weapon_visuals_visible(pistola, apuntando)
	if not is_multiplayer_authority():
		head.rotation.y = input_synchronizer.head_rotation
		visual_root.rotation.y = head.rotation.y
	if is_multiplayer_authority() and rol == Statics.Role.EMPLOYEE and marcado:
		role_label.text = "¡DESPEDIDO!"
	_actualizar_pasos_supervisor(delta)
	
func configurar_pistola() -> void:
	if rol != Statics.Role.MANAGER or pistola != null or pistola_externa != null:
		return
	var instancia: Node = MANAGER_GUN_SCENE.instantiate()
	if not instancia is Node3D:
		push_error("gun.tscn necesita un nodo raíz Node3D")
		instancia.free()
		return
	if is_multiplayer_authority():
		pistola = instancia as Node3D
		camera_3d.add_child(pistola)
		pistola.position = Vector3(0.35, -0.25, -0.6)
		_set_weapon_visuals_visible(
			pistola,
			Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		)
	else:
		pistola_externa = instancia as Node3D
		head.add_child(pistola_externa)
		pistola_externa.position = Vector3(0.38, -0.30, -0.48)


func _set_weapon_visuals_visible(node: Node, visible: bool) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).visible = visible
	for child: Node in node.get_children():
		_set_weapon_visuals_visible(child, visible)


func set_paper_stack_interaction_active(active: bool) -> void:
	if not is_multiplayer_authority() or rol != Statics.Role.MANAGER:
		return
	_paper_stack_interaction_active = active
	if pistola != null:
		var should_show: bool = (
			not active and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		)
		_set_weapon_visuals_visible(pistola, should_show)


func disparar_manager() -> void:
	if not is_multiplayer_authority():
		return
	if rol != Statics.Role.MANAGER or pistola == null or cartas_restantes == 0:
		return
	var ahora: int = Time.get_ticks_msec()
	if ahora - ultimo_efecto_ms < int(tiempo_entre_disparos * 1000.0):
		return
	ultimo_efecto_ms = ahora

	var origen: Vector3 = camera_3d.global_position
	var direccion: Vector3 = -camera_3d.global_basis.z
	pedir_disparo(origen, direccion)


@rpc("any_peer", "call_remote", "reliable")
func recibir_disparo(origen: Vector3, destino: Vector3, restantes: int) -> void:
	if multiplayer.get_remote_sender_id() == 1:
		aplicar_disparo(origen, destino, restantes)


func aplicar_disparo(origen: Vector3, destino: Vector3, restantes: int) -> void:
	cartas_restantes = restantes
	contador_cartas.text = "Cartas de despido: %d" % cartas_restantes
	mostrar_proyectil(origen, destino)


func mostrar_proyectil(origen: Vector3, destino: Vector3) -> void:
	if not origen.is_finite() or not destino.is_finite():
		return

	var mundo: Node = get_tree().current_scene
	if mundo == null:
		return
	var bala: MeshInstance3D = MeshInstance3D.new()
	var esfera: SphereMesh = SphereMesh.new()
	esfera.radius = 0.085
	esfera.height = 0.17
	bala.mesh = esfera

	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.7, 0.1)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	material.emission = Color(1.0, 0.6, 0.0)
	material.emission_energy_multiplier = 3.0
	bala.material_override = material

	mundo.add_child(bala)
	bala.global_position = origen
	var distancia: float = origen.distance_to(destino)
	var duracion: float = maxf(distancia / 35.0, 0.01)
	var animacion: Tween = bala.create_tween()
	animacion.tween_property(bala, "global_position", destino, duracion)
	animacion.tween_callback(bala.queue_free)


func pedir_disparo(origen: Vector3, direccion: Vector3) -> void:
	if not is_multiplayer_authority():
		return

	if rol != Statics.Role.MANAGER:
		return

	if multiplayer.is_server():
		validar_disparo(origen, direccion)
	else:
		solicitar_disparo.rpc_id(1, origen, direccion)


@rpc("any_peer", "call_remote", "reliable")
func solicitar_disparo(
	origen: Vector3,
	direccion: Vector3
) -> void:
	if not multiplayer.is_server():
		return

	if multiplayer.get_remote_sender_id() != get_multiplayer_authority():
		return

	validar_disparo(origen, direccion)


func validar_disparo(
	origen: Vector3,
	direccion: Vector3
) -> void:
	if not multiplayer.is_server():
		return

	if rol != Statics.Role.MANAGER:
		return

	var ahora: int = Time.get_ticks_msec()

	if ahora - ultimo_disparo_ms < int(tiempo_entre_disparos * 1000.0):
		return

	if not origen.is_finite() or not direccion.is_finite():
		return

	if direccion.length_squared() < 0.9:
		return

	if origen.distance_to(head.global_position) > 2.0:
		return

	if cartas_restantes <= 0:
		return
	ultimo_disparo_ms = ahora

	var consulta: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origen,
		origen + direccion.normalized() * alcance_pistola,
		0xFFFFFFFF,
		[get_rid()]
	)

	var impacto: Dictionary = get_world_3d().direct_space_state.intersect_ray(
		consulta
	)
	var destino: Vector3 = impacto.get("position", consulta.to)
	var restantes: int = cartas_restantes - 1
	aplicar_disparo(origen, destino, restantes)
	recibir_disparo.rpc(origen, destino, restantes)

	if impacto.is_empty():
		print("Disparo sin impacto")
		return

	var objetivo: Object = impacto["collider"]

	var empleado: Player = obtener_empleado_impactado(objetivo)
	if empleado == null or empleado.rol != Statics.Role.EMPLOYEE or empleado.sentado:
		return

	# Cada impacto renueva la marca durante 15 segundos.
	_show_dismissal(empleado.nombre_personaje)
	_receive_dismissal.rpc(empleado.nombre_personaje)
	empleado.activar_marca_servidor()


@rpc("any_peer", "call_remote", "reliable")
func _receive_dismissal(employee_name: String) -> void:
	if multiplayer.get_remote_sender_id() == 1:
		_show_dismissal(employee_name)


func _show_dismissal(employee_name: String) -> void:
	var notice := Label.new()
	notice.text = "¡%s ha sido despedido!" % employee_name
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	notice.add_theme_constant_override("outline_size", 4)
	$DismissalHUD/Feed.add_child(notice)
	get_tree().create_timer(4.0).timeout.connect(notice.queue_free)


# Permite encontrar el Player aunque el collider sea un nodo hijo.
func obtener_empleado_impactado(objeto: Object) -> Player:
	var nodo: Node = objeto as Node
	while nodo != null:
		if nodo is Player:
			return nodo as Player
		nodo = nodo.get_parent()
	return null


# El servidor es el único que decide cuándo empieza y termina la marca.
func activar_marca_servidor() -> void:
	if not multiplayer.is_server() or rol != Statics.Role.EMPLOYEE or marcado:
		return
	# El despido es permanente: ya no se usa temporizador_marca.
	aplicar_marca_local(0.0)
	recibir_marca.rpc(0.0)


func aplicar_marca_local(segundos: float) -> void:
	if rol != Statics.Role.EMPLOYEE:
		return
	var primera_vez: bool = not marcado
	marcado = true
	tiempo_marca_local = segundos
	label_3d.text = nombre_personaje + "\nDESPEDIDO"
	label_3d.modulate = Color(1.0, 0.15, 0.15)
	if primera_vez:
		var resaltado: StandardMaterial3D = StandardMaterial3D.new()
		resaltado.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		resaltado.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		resaltado.albedo_color = Color(1.0, 0.05, 0.05, 0.55)
		_set_character_overlay(resaltado)
		player_marked.emit()
	if is_multiplayer_authority():
		role_notice_timer.stop()
		role_hud.show()
		role_label.text = "¡DESPEDIDO!"
	print("MARCA | peer=", multiplayer.get_unique_id(), " jugador=", name)


@rpc("any_peer", "call_remote", "reliable")
func recibir_marca(segundos: float) -> void:
	if multiplayer.is_server() or multiplayer.get_remote_sender_id() != 1:
		return
	aplicar_marca_local(segundos)


func _marca_vencida_servidor() -> void:
	if not multiplayer.is_server():
		return
	quitar_marca_local()
	recibir_fin_marca.rpc()


@rpc("any_peer", "call_remote", "reliable")
func recibir_fin_marca() -> void:
	if multiplayer.is_server() or multiplayer.get_remote_sender_id() != 1:
		return
	quitar_marca_local()


func quitar_marca_local() -> void:
	if not marcado:
		return
	marcado = false
	tiempo_marca_local = 0.0
	label_3d.text = nombre_personaje
	label_3d.modulate = Color.WHITE
	_set_character_overlay(null)
	if is_multiplayer_authority():
		role_hud.hide()
	print("MARCA TERMINADA | peer=", multiplayer.get_unique_id(), " jugador=", name)


func _set_character_overlay(material: Material) -> void:
	mesh.material_overlay = material
	_set_character_overlay_recursive(visual_root, material)


func _set_character_overlay_recursive(node: Node, material: Material) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).material_overlay = material
	for child: Node in node.get_children():
		_set_character_overlay_recursive(child, material)
