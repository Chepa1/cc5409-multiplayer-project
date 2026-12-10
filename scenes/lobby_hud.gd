class_name LobbyHud
extends CanvasLayer
## HUD del lobby 3D: lista de jugadores para todos y, solo para el anfitrión,
## la configuración de jefatura y el botón para iniciar la partida.

signal start_requested

var _lista: VBoxContainer
var _panel_host: VBoxContainer
var _azar: CheckBox
var _selector: OptionButton
var _iniciar: Button
var _estado: Label


func _ready() -> void:
	layer = 10
	_construir_ui()
	Game.instance.players_updated.connect(refrescar)
	Game.instance.player_updated.connect(_on_player_updated)
	Game.instance.role_settings_updated.connect(refrescar)
	refrescar()


static func puede_iniciar() -> bool:
	var game: Game = Game.instance
	if game.players.size() < game.min_players:
		return false
	if not game.use_roles or game.random_manager:
		return true
	return game.get_player(game.selected_manager_id) != null


func refrescar() -> void:
	var game: Game = Game.instance
	for hijo: Node in _lista.get_children():
		_lista.remove_child(hijo)
		hijo.queue_free()
	for jugador: Statics.PlayerData in game.players:
		var rol_texto: String = "Sin asignar"
		if game.use_roles and not game.random_manager:
			rol_texto = Statics.get_role_name(jugador.role)
		var anfitrion: String = " (anfitrión)" if jugador.id == 1 else ""
		var fila: Label = Label.new()
		fila.text = "%s%s — %s" % [jugador.name, anfitrion, rol_texto]
		_lista.add_child(fila)

	var es_host: bool = multiplayer.is_server()
	_panel_host.visible = es_host
	_azar.visible = game.use_roles
	_azar.set_pressed_no_signal(game.random_manager)
	_selector.visible = game.use_roles and not game.random_manager
	_selector.clear()
	for jugador: Statics.PlayerData in game.players:
		_selector.add_item("Jefatura: " + jugador.name, jugador.id)
	_selector.select(_selector.get_item_index(game.selected_manager_id))

	var puede: bool = puede_iniciar()
	_iniciar.disabled = not puede
	if not es_host:
		_estado.text = "Esperando a que el anfitrión inicie la partida..."
	elif puede:
		_estado.text = "Todo listo. Presiona \"Iniciar partida\"."
	else:
		_estado.text = "Se necesitan al menos %d jugadores." % game.min_players


func _construir_ui() -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -336.0
	panel.offset_right = -16.0
	panel.offset_top = 16.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(panel)

	var margen: MarginContainer = MarginContainer.new()
	for lado: String in ["left", "right", "top", "bottom"]:
		margen.add_theme_constant_override("margin_" + lado, 12)
	panel.add_child(margen)

	var caja: VBoxContainer = VBoxContainer.new()
	caja.add_theme_constant_override("separation", 8)
	margen.add_child(caja)

	var titulo: Label = Label.new()
	titulo.text = "Lobby"
	titulo.add_theme_font_size_override("font_size", 24)
	caja.add_child(titulo)

	_lista = VBoxContainer.new()
	caja.add_child(_lista)
	caja.add_child(HSeparator.new())

	_panel_host = VBoxContainer.new()
	caja.add_child(_panel_host)

	# FOCUS_NONE: así Espacio (saltar) no activa botones por accidente.
	_azar = CheckBox.new()
	_azar.text = "Jefatura al azar"
	_azar.focus_mode = Control.FOCUS_NONE
	_azar.toggled.connect(_on_azar_toggled)
	_panel_host.add_child(_azar)

	_selector = OptionButton.new()
	_selector.focus_mode = Control.FOCUS_NONE
	_selector.item_selected.connect(_on_jefatura_elegida)
	_panel_host.add_child(_selector)

	_iniciar = Button.new()
	_iniciar.text = "Iniciar partida"
	_iniciar.focus_mode = Control.FOCUS_NONE
	_iniciar.pressed.connect(_on_iniciar_pressed)
	_panel_host.add_child(_iniciar)

	_estado = Label.new()
	_estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caja.add_child(_estado)

	var ayuda: Label = Label.new()
	ayuda.text = "Clic: mover cámara · Esc: liberar mouse"
	ayuda.add_theme_font_size_override("font_size", 12)
	ayuda.modulate = Color(1.0, 1.0, 1.0, 0.7)
	caja.add_child(ayuda)


func _on_player_updated(_id: int) -> void:
	refrescar()


func _on_azar_toggled(activado: bool) -> void:
	# Al pasar a selección manual, parte eligiendo al anfitrión.
	Game.instance.configure_roles(activado, multiplayer.get_unique_id())


func _on_jefatura_elegida(indice: int) -> void:
	Game.instance.configure_roles(false, _selector.get_item_id(indice))


func _on_iniciar_pressed() -> void:
	start_requested.emit()
