class_name PaperStack
extends Area3D
## Pila de hojas que permite timbrar cartas de despido.

signal stamp_started
signal stamp_finished(amount: int)

@export var print_time := 2.0
@export var letters_per_print := 5
@export var anim_player: AnimationPlayer

var _busy := false


func get_prompt() -> String:
	if _busy:
		return "Timbrando cartas..."
	return "[E] Timbrar cartas de despido"


func interact(who: Node) -> void:
	if _busy or not who.has_method("can_use") or not bool(who.call("can_use")):
		return
	if not who.has_method("add_ammo") or not who.has_method("is_ammo_full"):
		return
	if bool(who.call("is_ammo_full")):
		return

	_busy = true
	stamp_started.emit()

	if anim_player and anim_player.has_animation("print"):
		anim_player.play("print")

	await get_tree().create_timer(print_time).timeout

	if not is_instance_valid(who) or not who.has_method("add_ammo"):
		_busy = false
		return
	who.call("add_ammo", letters_per_print, self)
	stamp_finished.emit(letters_per_print)
	_busy = false
