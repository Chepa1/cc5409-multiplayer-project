extends Control

var viewer: Player
var shovel: Node3D
var bounds: Rect2
var floors: Array[Rect2] = []
var walls: Array[Rect2] = []


func configure(office: Node3D, local_player: Player, shovel_node: Node3D) -> void:
	viewer = local_player
	shovel = shovel_node
	for module: Node in office.get_children():
		if not module.name.begins_with("OfficeModule"):
			continue
		var floor_mesh: MeshInstance3D = module.get_node("StaticBody3D/MeshFloor")
		var floor_rect: Rect2 = _footprint(floor_mesh.global_transform * floor_mesh.get_aabb())
		bounds = floor_rect if floors.is_empty() else bounds.merge(floor_rect)
		floors.append(floor_rect)
		for box: CSGBox3D in module.find_children("*", "CSGBox3D", true, false):
			if box.operation == CSGShape3D.OPERATION_UNION and box.size.y > minf(box.size.x, box.size.z):
				walls.append(_footprint(box.global_transform * AABB(-box.size / 2.0, box.size)))
	queue_redraw()


func _footprint(box: AABB) -> Rect2:
	return Rect2(box.position.x, box.position.z, box.size.x, box.size.z)


func _process(_delta: float) -> void:
	if is_instance_valid(viewer):
		queue_redraw()


func _draw() -> void:
	if not is_instance_valid(viewer) or not bounds.has_area():
		return
	var scale_factor: float = minf((size.x - 16) / bounds.size.x, (size.y - 16) / bounds.size.y)
	var origin: Vector2 = (size - bounds.size * scale_factor) / 2.0 - bounds.position * scale_factor
	draw_rect(Rect2(Vector2.ZERO, size), Color("#12191fe8"))
	for floor_rect: Rect2 in floors:
		draw_rect(Rect2(origin + floor_rect.position * scale_factor, floor_rect.size * scale_factor), Color("#37464f"))
	for wall: Rect2 in walls:
		draw_rect(Rect2(origin + wall.position * scale_factor, wall.size * scale_factor), Color("#94a1a6"))
	var pos: Vector3 = viewer.global_position
	var here: Vector2 = origin + Vector2(pos.x, pos.z) * scale_factor
	var forward: Vector3 = -viewer.head.global_basis.z
	var heading := Vector2(forward.x, forward.z).normalized()
	draw_circle(here, 3.5, Color.AQUA)
	draw_line(here, here + heading * 8.0, Color.AQUA, 2.0, true)
	if viewer.rol == Statics.Role.MANAGER:
		pos = shovel.global_position
		var marker: Vector2 = origin + Vector2(pos.x, pos.z) * scale_factor
		draw_circle(marker, 4.0, Color.GOLD, false, 2.0, true)
		draw_string(ThemeDB.fallback_font, marker + Vector2(-10, -7), "Pala", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.GOLD)
