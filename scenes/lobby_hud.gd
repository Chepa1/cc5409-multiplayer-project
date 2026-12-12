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
var _tutorial_mode: bool = false


func _ready() -> void:
	layer = 10
	_tutorial_mode = Game.instance.tutorial_mode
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
	if _tutorial_mode:
		return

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
	panel.offset_top = 120.0 if _tutorial_mode else 16.0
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
	titulo.text = "Tutorial" if _tutorial_mode else "Lobby"
	titulo.add_theme_font_size_override("font_size", 24)
	caja.add_child(titulo)

	if _tutorial_mode:
		var jugador_tutorial: Statics.PlayerData = Game.instance.get_current_player()
		if jugador_tutorial == null:
			push_error("No se encontró el jugador del tutorial.")
			return
		titulo.text = "Tutorial: " + Statics.get_role_name(jugador_tutorial.role)

		var instrucciones: RichTextLabel = RichTextLabel.new()
		instrucciones.bbcode_enabled = true
		instrucciones.fit_content = true
		instrucciones.scroll_active = false
		instrucciones.text = "[b]W, A, S, D:[/b] moverse\n[b]Mouse:[/b] mirar alrededor\n[b]Espacio:[/b] saltar\n[b]C:[/b] sentarse o levantarse cerca de una silla\n[b]E:[/b] interactuar con objetos\n[b]Esc:[/b] liberar el mouse para usar los botones\n[b]V:[/b] cambiar perspectiva · [b]R:[/b] cambiar rol · [b]M:[/b] volver al menú"
		match jugador_tutorial.role:
			Statics.Role.EMPLOYEE:
				instrucciones.text += "\n[b]Empleado/a:[/b] Mantén E junto a la pala para completar el objetivo y ganar el ascenso. Puedes sentarte. en los escritorios y fingir ser un NPC para que no te descubran, pero recuerda que si pasas mucho tiempo sentado tu concentración bajará y alertarás al supervisor."
			Statics.Role.MANAGER:
				instrucciones.text += "\n[b]Clic izquierdo:[/b] lanzar cartas de despido. [b]Recargar:[/b] ve a tu oficina al medio del mapa e interactúa con los papeles para timbrarlos"
			_:
				push_error("El jugador del tutorial no tiene un rol válido.")
				return
		instrucciones.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		instrucciones.add_theme_font_size_override("normal_font_size", 16)
		instrucciones.add_theme_font_size_override("bold_font_size", 17)
		caja.add_child(instrucciones)
		return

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


func _unhandled_input(event: InputEvent) -> void:
	if not _tutorial_mode or not event is InputEventKey:
		return
	var key_event: InputEventKey = event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	match key_event.keycode:
		KEY_R:
			get_viewport().set_input_as_handled()
			_cambiar_rol()
		KEY_M:
			get_viewport().set_input_as_handled()
			_volver_al_menu()


func _cambiar_rol() -> void:
	Lobby.instance.call_deferred("go_to_tutorial")


func _volver_al_menu() -> void:
	Lobby.instance.call_deferred("go_to_menu")


func _on_player_updated(_id: int) -> void:
	refrescar()


func _on_azar_toggled(activado: bool) -> void:
	# Al pasar a selección manual, parte eligiendo al anfitrión.
	Game.instance.configure_roles(activado, multiplayer.get_unique_id())


func _on_jefatura_elegida(indice: int) -> void:
	Game.instance.configure_roles(false, _selector.get_item_id(indice))


func _on_iniciar_pressed() -> void:
	start_requested.emit()
