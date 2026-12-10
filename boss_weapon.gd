class_name BossWeapon
extends Node3D
## Se coloca como hijo de la Camera3D del jefe.
##
## Estructura sugerida:
## Camera3D
## └─ BossWeapon (este script)
##    ├─ InteractRay (RayCast3D, apuntando a -Z, longitud ~2.5, collide con la capa de interactuables)
##    ├─ Muzzle (Marker3D, punto de salida de la carta)
##    └─ Hand (Node3D)
##       ├─ Stamp (timbre, visible mientras se usa la impresora)
##       └─ Paper (hoja que se timbra)
##
## Acciones de Input necesarias: "interact" (E) y "shoot" (clic izquierdo).

signal ammo_changed(current: int, maximum: int)
signal prompt_changed(text: String)

@export var max_ammo := 10
@export var ammo := 0
@export var launch_speed := 25.0

@export_group("Nodos")
@export var interact_ray: RayCast3D
@export var muzzle: Marker3D
@export var hand: Node3D
@export var stamp: Node3D
@export var paper: Node3D

@export_group("Animación de interacción")
@export var hand_rest_pos := Vector3(0.35, -0.35, -0.6)
@export var stamp_approach_pos := Vector3(0.1, -0.15, -0.7)
@export var stamp_press_pos := Vector3(0.1, -0.15, -0.92)
@export var stamp_transition_time := 0.16

var owner_player: Node
var _last_prompt := ""


func _ready() -> void:
	hand.position = hand_rest_pos
	_set_visual_visibility(stamp, false)
	_set_visual_visibility(paper, false)
	ammo_changed.emit(ammo, max_ammo)


func _process(_delta: float) -> void:
	_update_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and can_use():
		var target := _get_interactable()
		if target:
			_connect_stack_signals(target)
			target.call("interact", self)


func can_use() -> bool:
	return owner_player != null \
		and owner_player.has_method("can_use_boss_weapon") \
		and bool(owner_player.call("can_use_boss_weapon"))


# --- Munición -------------------------------------------------------------

func add_ammo(amount: int, stack: Node) -> void:
	if not can_use() or amount <= 0:
		return
	owner_player.call("request_paper_stack_ammo", stack.get_path())


func set_ammo(amount: int) -> void:
	ammo = clampi(amount, 0, max_ammo)
	ammo_changed.emit(ammo, max_ammo)


func is_ammo_full() -> bool:
	return ammo >= max_ammo


# --- Interacción ----------------------------------------------------------

func _get_interactable() -> Node:
	if interact_ray and interact_ray.is_colliding():
		var c := interact_ray.get_collider()
		if c and c.has_method("interact"):
			return c
	return null


func _update_prompt() -> void:
	var text := ""
	var target := _get_interactable()
	if target and target.has_method("get_prompt"):
		text = str(target.call("get_prompt"))
		if is_ammo_full():
			text = "Munición completa"
	if text != _last_prompt:
		_last_prompt = text
		prompt_changed.emit(text)


# --- Disparar -------------------------------------------------------------

func fire_letter() -> void:
	if not can_use() or ammo <= 0:
		return
	ammo -= 1
	ammo_changed.emit(ammo, max_ammo)
	owner_player.call(
		"request_letter_shot",
		muzzle.global_position,
		-muzzle.global_basis.z * launch_speed
	)


func _connect_stack_signals(target: Node) -> void:
	if not target.has_signal("stamp_started") or not target.has_signal("stamp_finished"):
		return
	var started_callback := Callable(self, "_on_stack_stamp_started")
	var finished_callback := Callable(self, "_on_stack_stamp_finished")
	if not target.is_connected("stamp_started", started_callback):
		target.connect("stamp_started", started_callback)
	if not target.is_connected("stamp_finished", finished_callback):
		target.connect("stamp_finished", finished_callback)


func _on_stack_stamp_started() -> void:
	owner_player.call("set_paper_stack_interaction_active", true)
	_set_visual_visibility(stamp, true)
	_set_visual_visibility(paper, true)
	hand.position = hand_rest_pos
	var tween := create_tween()
	tween.tween_property(hand, "position", stamp_approach_pos, stamp_transition_time) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(hand, "position", stamp_press_pos, stamp_transition_time) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_interval(0.12)
	tween.tween_property(hand, "position", stamp_approach_pos, stamp_transition_time) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _on_stack_stamp_finished(_amount: int) -> void:
	var tween := create_tween()
	tween.tween_property(hand, "position", hand_rest_pos, stamp_transition_time) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_finish_paper_stack_interaction)


func _finish_paper_stack_interaction() -> void:
	_set_visual_visibility(stamp, false)
	_set_visual_visibility(paper, false)
	owner_player.call("set_paper_stack_interaction_active", false)


func _set_visual_visibility(node: Node, visible: bool) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).visible = visible
	for child: Node in node.get_children():
		_set_visual_visibility(child, visible)
