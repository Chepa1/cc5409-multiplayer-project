class_name NpcManager
extends Node3D
## Crea NPCs en sillas Chair_DeskChair* al azar y cada `intervalo_cambio` s
## los mueve a otra silla libre. Solo el servidor decide; se sincroniza por RPC.

const PATRON_SILLAS: String = "Chair_DeskChair*"
const SIN_SILLA: int = -1

var cantidad_npcs: int = 3
var intervalo_cambio: float = 15.0
var texto_etiqueta: String = "NPC"

var _sillas: Array[Marker3D] = []
var _npcs: Array[NpcSentado] = []
var _sillas_npc: PackedInt32Array = PackedInt32Array()
var _modelos_npc: PackedInt32Array = PackedInt32Array()
var _timer: Timer


func _ready() -> void:
	_recolectar_sillas()
	for i: int in cantidad_npcs:
		var npc: NpcSentado = NpcSentado.new()
		npc.name = "NPC_%d" % (i + 1)
		add_child(npc)
		npc.configurar_etiqueta(texto_etiqueta)
		_npcs.append(npc)
	_sillas_npc.resize(cantidad_npcs)
	_sillas_npc.fill(SIN_SILLA)
	_modelos_npc.resize(cantidad_npcs)
	_modelos_npc.fill(0)

	_timer = Timer.new()
	_timer.name = "ReseatTimer"
	_timer.wait_time = intervalo_cambio
	add_child(_timer)
	_timer.timeout.connect(_repartir_sillas)

	if multiplayer.is_server():
		for i: int in cantidad_npcs:
			_modelos_npc[i] = randi() % Player.EMPLOYEE_MODEL_SCENES.size()
		_repartir_sillas()
		_timer.start()
	else:
		# Por si el servidor mandó el estado antes de que esta escena cargara aquí.
		_pedir_estado.rpc_id(1)


func _recolectar_sillas() -> void:
	var lobby: Node = get_parent().get_node_or_null("Lobby")
	for nodo: Node in get_parent().find_children(PATRON_SILLAS, "", true, false):
		if lobby != null and lobby.is_ancestor_of(nodo):
			continue
		var punto: Marker3D = nodo as Marker3D
		if punto == null:
			punto = nodo.get_node_or_null("SitPoint") as Marker3D
		if punto != null and not _sillas.has(punto):
			_sillas.append(punto)
	# Mismo orden en todos los pares para que los índices coincidan.
	_sillas.sort_custom(func(a: Marker3D, b: Marker3D) -> bool:
		return String(a.get_path()) < String(b.get_path())
	)
	if _sillas.size() < cantidad_npcs + 1:
		push_warning("Hay %d sillas para %d NPCs" % [_sillas.size(), cantidad_npcs])


## Servidor: cada NPC va a una silla libre distinta de la actual.
func _repartir_sillas() -> void:
	if not multiplayer.is_server():
		return
	var libres: Array[int] = []
	for i: int in _sillas.size():
		if not Player.silla_ocupada_por_otro(_sillas[i], null):
			libres.append(i)
	libres.shuffle()
	var nuevas: PackedInt32Array = _sillas_npc.duplicate()
	for n: int in _npcs.size():
		if libres.is_empty():
			break  # sin sillas libres: se queda donde está
		nuevas[n] = libres.pop_back()
	_aplicar_estado.rpc(nuevas, _modelos_npc)


@rpc("any_peer", "call_remote", "reliable")
func _pedir_estado() -> void:
	if multiplayer.is_server():
		_aplicar_estado.rpc_id(multiplayer.get_remote_sender_id(), _sillas_npc, _modelos_npc)


@rpc("authority", "call_local", "reliable")
func _aplicar_estado(sillas: PackedInt32Array, modelos: PackedInt32Array) -> void:
	_sillas_npc = sillas
	_modelos_npc = modelos
	for npc: NpcSentado in _npcs:
		npc.liberar_silla()
	for n: int in mini(_npcs.size(), sillas.size()):
		var indice: int = sillas[n]
		var punto: Marker3D = _sillas[indice] if indice >= 0 and indice < _sillas.size() else null
		var modelo: int = modelos[n] if n < modelos.size() else 0
		_npcs[n].sentar_en(punto, modelo)
