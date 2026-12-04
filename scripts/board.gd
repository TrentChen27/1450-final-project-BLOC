extends Node3D

signal placement_confirmed
signal changed
signal bloc_fell(owner: int, data: Dictionary, action_id: int)
signal defeated(owner: int)
signal instruction(text: String)

const BlocScene = preload("res://scenes/blocs/Bloc.tscn")
const TowerScene = preload("res://scenes/board/Tower.tscn")
@export var player_colors: Array[Color] = [Color("53c5c0"), Color("efbd62"), Color("a399ee"), Color("ec8298")]
@export var stable_duration := 0.75
@export var linear_threshold := 0.08
@export var angular_threshold := 0.08
@export var settle_failsafe := 10.0
@export var drop_yaw := 0.75
@export var drop_pitch := 0.92
@export var framing_padding := 1.18
var view_rect := Rect2()
var camera_mode := "drop"
var rotation_input_mode := "click"
var ui_blocked := false
var menu_active := true
var inspected_owner := 0
var drop_owner := 0
var landing_available := false
var landing_distance := 0.0
var origins: Array[Vector3] = []
var tower_visuals: Array = []
var blocs: Array = []
var fallen_counts: Array[int] = []
var last_actions: Array[int] = []
var action_falls: Array[int] = []
var last_fall_tick: Array[int] = []
var action_serial := 0
var settling := false
var ended := false
var preview = null
var preview_owner := 0
var preview_minimum := -INF
var grid := Vector3i.ZERO
var rotation_basis := Basis.IDENTITY
var valid_preview := false
var preview_reason := ""
var camera: Camera3D
var focus := Vector3(2, 2, 2)
var yaw := 0.75
var pitch := 0.7
var distance := 12.0
var zoom_factor := 1.0
var rotating := false

func _ready() -> void:
	# Saved examples are for editor composition only, never the finite supply.
	var examples := get_node_or_null("EditorBlocPreviews")
	if examples != null:
		examples.free()
	camera = $Camera3D
	yaw = drop_yaw
	pitch = drop_pitch
	_update_camera()

func setup(count: int) -> void:
	menu_active = false
	$MenuTower.hide()
	for tower in $Towers.get_children():
		tower.get_node("PlayerLabel").show()
	var towers := $Towers
	while towers.get_child_count() > count:
		towers.get_child(towers.get_child_count() - 1).free()
	for i in range(count):
		var tower: Node3D
		var generated := i >= towers.get_child_count()
		if i < towers.get_child_count():
			tower = towers.get_child(i)
		else:
			tower = TowerScene.instantiate()
			tower.name = "Player%d" % (i + 1)
			tower.position = Vector3((i % 2) * 14, 0, (i / 2) * 14)
			towers.add_child(tower)
		# Saved tower transforms and materials are authoritative.
		origins.append(to_local(tower.global_position))
		tower_visuals.append([tower])
		fallen_counts.append(0)
		last_actions.append(0)
		action_falls.append(0)
		last_fall_tick.append(0)
		var label: Label3D = tower.get_node("PlayerLabel")
		label.text = "PLAYER %d" % (i + 1)
		label.modulate = player_colors[i]
		if generated:
			var mesh: MeshInstance3D = tower.get_node("Foundation/Mesh")
			mesh.material_override = mesh.material_override.duplicate()
			mesh.material_override.albedo_color = player_colors[i].darkened(0.65)
	focus_tower(0)

func focus_tower(owner: int) -> void:
	if origins.is_empty():
		return
	drop_owner = owner
	inspected_owner = owner
	set_camera_mode("drop")

func set_camera_mode(mode: String) -> void:
	if mode not in ["drop", "free"]:
		return
	camera_mode = mode
	rotating = false
	zoom_factor = 1.0
	if mode == "drop":
		yaw = drop_yaw
		pitch = drop_pitch
		inspected_owner = preview_owner if preview != null else drop_owner
		_set_tower_visibility(inspected_owner if preview != null or settling else -1)
	else:
		_set_tower_visibility(-1)
	_refresh_focus()
	_update_camera()
	_update_landing()

func inspect_tower(owner: int) -> void:
	if camera_mode != "free" or owner < 0 or owner >= origins.size():
		return
	inspected_owner = owner
	rotating = false
	zoom_factor = 1.0
	_refresh_focus()
	_update_camera()

func _refresh_focus() -> void:
	if origins.is_empty():
		return
	var owner := inspected_owner
	var top := maxf(origins[owner].y, height(owner))
	if camera_mode == "drop" and preview != null:
		top = maxf(top, preview.max_height())
	focus = Vector3(origins[owner].x + 2, (origins[owner].y + top) * 0.5 + 0.35, origins[owner].z + 2)

func can_manipulate() -> bool:
	return preview != null and not settling and not ended and camera_mode == "drop" and not ui_blocked

func rotate_preview(axis: String, direction: int) -> void:
	if not can_manipulate() or direction not in [-1, 1]:
		return
	var vector: Vector3
	match axis:
		"turn": vector = Vector3.UP
		"forward": vector = Vector3.RIGHT
		"side": vector = Vector3.BACK
		_: return
	rotation_basis = Basis(vector, direction * PI / 2) * rotation_basis
	_update_preview()

func reset_rotation() -> void:
	if can_manipulate():
		rotation_basis = Basis.IDENTITY
		_update_preview()

func _update_landing() -> void:
	landing_available = false
	$LandingPreview.hide()
	if not can_manipulate() or not valid_preview:
		return
	var travel := maxf(1.0, preview.max_height() - origins[preview_owner].y + 2.0)
	var fraction := 1.0
	for collider in preview.collision_nodes:
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = collider.shape
		query.transform = collider.global_transform
		query.motion = Vector3.DOWN * travel
		query.exclude = [preview.get_rid()]
		query.collision_mask = 1
		query.margin = 0.001
		var hit = get_world_3d().direct_space_state.cast_motion(query)
		fraction = minf(fraction, hit[0])
	if fraction < 1.0:
		landing_available = true
		landing_distance = travel * fraction
		$LandingPreview.show_landing(preview, landing_distance)

func _set_tower_visibility(owner: int) -> void:
	# Rendering only: hidden towers still simulate and report late falls.
	for i in range(tower_visuals.size()):
		for visual in tower_visuals[i]:
			visual.visible = owner < 0 or i == owner
	for bloc in blocs:
		bloc.visible = not bloc.fallen and (bloc.placed or bloc == preview) and (owner < 0 or bloc.owner_id == owner)

func _camera_grid_step(forward: bool) -> Vector3i:
	# Use the nearest grid direction; keep W/D perpendicular at diagonal views.
	var direction := Vector3(-sin(yaw), 0, -cos(yaw))
	var step := Vector3i.ZERO
	if absf(direction.x) > absf(direction.z):
		step.x = 1 if direction.x > 0 else -1
	else:
		step.z = 1 if direction.z > 0 else -1
	return step if forward else Vector3i(-step.z, 0, step.x)

func _update_camera() -> void:
	if camera == null:
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var stage := view_rect if view_rect.has_area() else Rect2(Vector2.ZERO, viewport_size)
	var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	camera.position = focus + direction * 10.0
	camera.look_at(focus)
	var half_tan := tan(deg_to_rad(camera.fov) * 0.5)
	var vertical_limit := half_tan * stage.size.y / maxf(viewport_size.y, 1.0) / framing_padding
	var horizontal_limit := half_tan * stage.size.x / maxf(viewport_size.y, 1.0) / framing_padding
	var points: Array[Vector3] = []
	if not origins.is_empty():
		var origin := origins[inspected_owner]
		for x in [0.0, 4.0]:
			for z in [0.0, 4.0]:
				points.append(origin + Vector3(x, 0, z))
		for body in owned(inspected_owner):
			points.append_array(body.corners())
		if camera_mode == "drop" and preview != null:
			points.append_array(preview.corners())
	distance = 8.0
	for point in points:
		var relative := camera.basis.inverse() * (point - focus)
		distance = maxf(distance, absf(relative.y) / maxf(vertical_limit, 0.01) + relative.z)
		distance = maxf(distance, absf(relative.x) / maxf(horizontal_limit, 0.01) + relative.z)
	distance *= zoom_factor
	camera.position = focus + direction * distance
	var center := stage.get_center()
	var image_height := distance * half_tan * 2.0
	camera.position += camera.basis.x * (viewport_size.x * 0.5 - center.x) * image_height / maxf(viewport_size.y, 1.0)
	camera.position += camera.basis.y * (center.y - viewport_size.y * 0.5) * image_height / maxf(viewport_size.y, 1.0)

func owned(owner: int) -> Array:
	return blocs.filter(func(b): return b.owner_id == owner and b.placed and not b.fallen)

func score(owner: int) -> int:
	var total := 0
	for bloc in owned(owner):
		if bloc.linear_velocity.y > -0.5:
			total += bloc.data.value
	return total

func height(owner: int) -> float:
	var maximum := 0.0
	for bloc in owned(owner):
		maximum = maxf(maximum, bloc.max_height())
	return maximum

func create_bloc(data: Dictionary):
	var packed: PackedScene = BlocScene
	if data.card != 0:
		packed = preload("res://scenes/blocs/PhysicalCard.tscn")
	elif data.has("scene_path"):
		packed = load(data.scene_path)
	var bloc = packed.instantiate()
	bloc.build(data, player_colors[maxi(0, data.get("color_owner", 0)) % 4])
	bloc.collision_layer = 0
	bloc.collision_mask = 0
	add_child(bloc)
	blocs.append(bloc)
	return bloc

func place(item, owner: int, controller: int, minimum_height := -INF) -> bool:
	if ended:
		return false
	preview = create_bloc(item) if item is Dictionary else item
	preview.owner_id = owner
	preview.placed = false
	preview.freeze = true
	preview.sleeping = false
	preview.linear_velocity = Vector3.ZERO
	preview.angular_velocity = Vector3.ZERO
	preview.collision_layer = 0
	preview.collision_mask = 0
	preview_owner = owner
	preview_minimum = minimum_height
	rotation_basis = Basis.IDENTITY
	grid = Vector3i(1, ceili(height(owner)) + 1, 1)
	focus_tower(owner)
	_set_tower_visibility(owner)
	_update_preview()
	instruction.emit("P%d places %s (%+d) on P%d’s tower" % [controller + 1, preview.data.shape, preview.data.value, owner + 1])
	await placement_confirmed
	if ended:
		return false
	var released = preview
	preview = null
	landing_available = false
	$LandingPreview.hide()
	if not begin_action(owner):
		return false
	released.set_tint(player_colors[owner])
	released.collision_layer = 1
	released.collision_mask = 1
	released.placed = true
	released.freeze = false
	released.sleeping = false
	await settle(owner)
	_set_tower_visibility(-1)
	changed.emit()
	return not ended

func confirm_placement() -> void:
	if can_manipulate():
		_update_preview()
		if valid_preview:
			placement_confirmed.emit()

func _update_preview() -> void:
	if preview == null:
		return
	preview.basis = rotation_basis
	preview.position = origins[preview_owner] + Vector3(grid) + Vector3.ONE * 0.5 + rotation_basis * preview.center
	valid_preview = placement_valid(preview, preview_owner, preview_minimum)
	preview.set_tint(Color("56e6b2") if valid_preview else Color("ef6565"))
	_refresh_focus()
	_update_camera()
	_update_landing()

func placement_valid(bloc, owner: int, minimum_height := -INF) -> bool:
	preview_reason = "Ready to drop"
	for point in bloc.corners():
		var relative: Vector3 = point - origins[owner]
		if relative.x < -0.001 or relative.x > 4.001 or relative.z < -0.001 or relative.z > 4.001 or relative.y < -0.001:
			preview_reason = "Keep the entire piece above and inside the 4 × 4 mat"
			return false
	if bloc.max_height() <= minimum_height + 0.01:
		preview_reason = "Collapse: some part must be higher than its former top"
		return false
	for collider in bloc.collision_nodes:
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = collider.shape
		query.transform = collider.global_transform
		query.exclude = [bloc.get_rid()]
		query.collision_mask = 1
		query.margin = 0.0
		if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			preview_reason = "Overlaps a solid piece — move or raise it"
			return false
	return true

func remove_bloc(bloc) -> bool:
	if ended or bloc.fallen or not bloc.placed:
		return false
	var owner: int = bloc.owner_id
	if not begin_action(owner):
		return false
	bloc.placed = false
	bloc.freeze = true
	bloc.collision_layer = 0
	bloc.collision_mask = 0
	bloc.position.y = -100.0
	# Removing support must wake bodies that previously went to sleep.
	for other in owned(owner):
		other.sleeping = false
	await settle(owner)
	changed.emit()
	return not ended

func begin_action(owner: int) -> bool:
	# Account for the previous physics step before assigning a new action.
	scan_falls()
	if ended:
		return false
	action_serial += 1
	last_actions[owner] = action_serial
	action_falls[owner] = 0
	last_fall_tick[owner] = 0
	return true

func settle(owner: int) -> void:
	settling = true
	instruction.emit("P%d tower settling… controls locked" % (owner + 1))
	var stable := 0.0
	var duration := 0.0
	var previous_falls: int = fallen_counts[owner]
	while not ended and duration < settle_failsafe:
		await get_tree().physics_frame
		var delta := get_physics_process_delta_time()
		duration += delta
		scan_falls()
		var slow := true
		for bloc in owned(owner):
			if not bloc.sleeping and (bloc.linear_velocity.length() > linear_threshold or bloc.angular_velocity.length() > angular_threshold):
				slow = false
		if previous_falls != fallen_counts[owner]:
			slow = false
			previous_falls = fallen_counts[owner]
		stable = stable + delta if slow else 0.0
		if stable >= stable_duration:
			break
	if duration >= settle_failsafe:
		scan_falls()
		for bloc in owned(owner):
			bloc.linear_velocity = Vector3.ZERO
			bloc.angular_velocity = Vector3.ZERO
			bloc.sleeping = true
	settling = false
	changed.emit()

func scan_falls() -> void:
	if ended:
		return
	for bloc in blocs:
		if not bloc.placed or bloc.fallen:
			continue
		var owner: int = bloc.owner_id
		var relative: Vector3 = bloc.position - origins[owner]
		if relative.y < -0.3 or relative.x < -3.0 or relative.x > 7.0 or relative.z < -3.0 or relative.z > 7.0:
			bloc.fallen = true
			bloc.placed = false
			bloc.freeze = true
			bloc.hide()
			bloc.collision_layer = 0
			bloc.collision_mask = 0
			fallen_counts[owner] += 1
			action_falls[owner] += 1
			bloc_fell.emit(owner, bloc.data, last_actions[owner])
			changed.emit()
			if action_falls[owner] >= 4:
				ended = true
				defeated.emit(owner)
				return

func _physics_process(_delta: float) -> void:
	scan_falls()
	if preview != null:
		_update_preview()

func _input(event: InputEvent) -> void:
	# GUI controls may consume the release after a drag crosses the sidebar.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		rotating = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		rotating = false

func _unhandled_input(event: InputEvent) -> void:
	if menu_active or ui_blocked:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			rotating = event.pressed
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_factor = maxf(0.4, zoom_factor * 0.9)
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_factor = minf(4.0, zoom_factor / 0.9)
		_update_camera()
	if event is InputEventMouseMotion and rotating:
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			rotating = false
			return
		yaw -= event.relative.x * 0.008
		pitch = clampf(pitch + event.relative.y * 0.008, 0.15, 1.4)
		_update_camera()
	if not can_manipulate() or not event is InputEventKey or not event.pressed:
		return
	match event.physical_keycode:
		KEY_W: grid += _camera_grid_step(true)
		KEY_S: grid -= _camera_grid_step(true)
		KEY_A: grid -= _camera_grid_step(false)
		KEY_D: grid += _camera_grid_step(false)
		KEY_R: grid.y += 1
		KEY_F: grid.y = maxi(0, grid.y - 1)
		KEY_Q, KEY_E, KEY_Z, KEY_X, KEY_C, KEY_V:
			if event.echo or rotation_input_mode != "keyboard": return
			var axis: String = {KEY_Q: "turn", KEY_E: "turn", KEY_Z: "forward", KEY_X: "forward", KEY_C: "side", KEY_V: "side"}[event.physical_keycode]
			rotate_preview(axis, 1 if event.physical_keycode in [KEY_Q, KEY_Z, KEY_C] else -1)
			return
		KEY_SPACE:
			if not event.echo:
				confirm_placement()
	_update_preview()

func animate_menu(delta: float) -> void:
	if not menu_active: return
	yaw += delta * 0.12
	pitch = 0.40
	focus = Vector3(2, 2.0, 2)
	zoom_factor = 1.5
	for tower in $Towers.get_children():
		tower.get_node("PlayerLabel").hide()
	_update_camera()
