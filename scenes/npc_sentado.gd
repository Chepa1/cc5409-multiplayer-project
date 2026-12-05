class_name NpcSentado
extends StaticBody3D
## NPC que imita a un empleado sentado para despistar a la jefatura.

const SIT_HEIGHT_SCALE: float = 0.55
const LABEL_HEIGHT: float = 0.645  # Label3D de un jugador sentado (1.0448768 - 0.4)
const CAPSULE_RADIUS: float = 0.4
const CAPSULE_HEIGHT: float = 1.6
const MAX_LOOK_ANGLE: float = 0.7
const LOOK_TURN_SPEED: float = 1.5

var silla: Marker3D = null
var _visual_root: Node3D
var _label: Label3D
var _collision: CollisionShape3D
var _modelo_actual: int = -1
var _yaw_offset: float = 0.0
var _yaw_objetivo: float = 0.0
var _tiempo_proxima_mirada: float = 0.0


func _init() -> void:
	collision_layer = 1
	collision_mask = 0
	_collision = CollisionShape3D.new()
	var capsula: CapsuleShape3D = CapsuleShape3D.new()
	capsula.radius = CAPSULE_RADIUS
	capsula.height = CAPSULE_HEIGHT
	_collision.shape = capsula
	add_child(_collision)
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)
	_label = Label3D.new()
	_label.name = "Label3D"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position = Vector3(0.0, LABEL_HEIGHT, 0.0)
	add_child(_label)
	visible = false
	_collision.disabled = true


## Igual que player.gd: la jefatura no ve nombres; los empleados sí.
func configurar_etiqueta(texto: String) -> void:
	_label.text = texto
	var viewer: Statics.PlayerData = Game.instance.get_current_player()
	_label.visible = viewer == null or viewer.role != Statics.Role.MANAGER


func sentar_en(punto: Marker3D, indice_modelo: int) -> void:
	liberar_silla()
	if punto == null:
		visible = false
		_collision.set_deferred("disabled", true)
		return
	if indice_modelo != _modelo_actual:
		_cargar_modelo(indice_modelo)
	silla = punto
	punto.set_meta(Player.META_OCUPANTE, self)
	global_position = punto.global_position
	global_rotation = Vector3(0.0, punto.global_rotation.y, 0.0)
	_yaw_offset = 0.0
	_yaw_objetivo = 0.0
	_tiempo_proxima_mirada = randf_range(0.5, 3.0)
	_visual_root.rotation.y = 0.0
	visible = true
	_collision.set_deferred("disabled", false)


func liberar_silla() -> void:
	if is_instance_valid(silla):
		var ocupante: Variant = silla.get_meta(Player.META_OCUPANTE, null)
		if is_instance_valid(ocupante) and ocupante == self:
			silla.remove_meta(Player.META_OCUPANTE)
	silla = null


func _exit_tree() -> void:
	liberar_silla()


func _process(delta: float) -> void:
	if silla == null:
		return
	# Un jugador sentado gira con la cámara; el NPC "mira alrededor".
	_tiempo_proxima_mirada -= delta
	if _tiempo_proxima_mirada <= 0.0:
		_tiempo_proxima_mirada = randf_range(1.5, 5.0)
		_yaw_objetivo = randf_range(-MAX_LOOK_ANGLE, MAX_LOOK_ANGLE) if randf() < 0.7 else 0.0
	_yaw_offset = move_toward(_yaw_offset, _yaw_objetivo, LOOK_TURN_SPEED * delta)
	_visual_root.rotation.y = _yaw_offset


## Copia de Player.configurar_modelo_personaje para EMPLOYEE.
func _cargar_modelo(indice: int) -> void:
	for anterior: Node in _visual_root.get_children():
		anterior.free()
	_modelo_actual = -1
	var escenas: Array[PackedScene] = Player.EMPLOYEE_MODEL_SCENES
	var instancia: Node3D = escenas[posmod(indice, escenas.size())].instantiate() as Node3D
	if instancia == null:
		push_error("La escena del personaje debe tener un nodo raíz Node3D")
		return
	var jugador_modelo: CharacterBody3D = instancia.get_node_or_null("player") as CharacterBody3D
	if jugador_modelo == null:
		push_error("La escena del personaje necesita un nodo player CharacterBody3D")
		instancia.free()
		return
	var modelo: Node3D = jugador_modelo.get_node_or_null("Empleado") as Node3D
	if modelo == null:
		push_error("No se encontró el nodo visual Empleado")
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
	_visual_root.add_child(instancia)
	_visual_root.scale = Vector3(1.0, SIT_HEIGHT_SCALE, 1.0) * Player.CHARACTER_MODEL_SCALE
	_modelo_actual = indice
