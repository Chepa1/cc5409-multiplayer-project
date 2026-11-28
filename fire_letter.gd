class_name FireLetter
extends RigidBody3D
## Escena de la carta: RigidBody3D + CollisionShape3D + malla de la hoja.
## Activa "Contact Monitor" y pon "Max Contacts Reported" en 1 o más.

@export var lifetime := 5.0

var shooter: Node
var projectile_id: int = -1
var server_authoritative: bool = true


func configure(projectile_shooter: Node, id: int, authoritative: bool) -> void:
	shooter = projectile_shooter
	projectile_id = id
	server_authoritative = authoritative


func _ready() -> void:
	if server_authoritative:
		contact_monitor = true
		max_contacts_reported = 1
		body_entered.connect(_on_body_entered)
	else:
		collision_layer = 0
		collision_mask = 0
	get_tree().create_timer(lifetime).timeout.connect(_on_lifetime_timeout)


func _on_body_entered(body: Node) -> void:
	if not server_authoritative or not multiplayer.is_server():
		return
	if body.has_method("fire"):
		body.call("fire")
	_despawn()


func _on_lifetime_timeout() -> void:
	_despawn()


func _despawn() -> void:
	if server_authoritative and is_instance_valid(shooter):
		shooter.call("despawn_fire_letter", projectile_id)
	else:
		queue_free()
