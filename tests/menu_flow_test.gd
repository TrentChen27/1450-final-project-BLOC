extends SceneTree
var failures := 0
func _initialize(): call_deferred("run_checks")
func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)
func frames():
	for i in range(3): await process_frame
func run_checks():
	root.size = Vector2i(1280, 800)
	var scene = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	await frames()
	var hud = scene.hud
	var board = scene.board
	var menu = hud.get_node("Root/MainMenu")
	check(menu.visible and not hud.get_node("Root/TopBar").visible, "Title menu has no game top bar")
	check(menu.get_node("%Home").visible and not menu.get_node("%Options").visible, "Start menu precedes player selection")
	var before_yaw: float = board.yaw
	board.animate_menu(1.0)
	check(board.yaw != before_yaw and board.get_node("MenuTower").visible, "Menu background orbits a saved display tower")
	menu.get_node("%HowToPlay").pressed.emit()
	check(hud.get_node("Root/MenuPage").visible and hud.get_node("Root/MenuPage/%Body").text.contains("Four or more"), "How to play shows current loss rule")
	hud.get_node("Root/MenuPage/%Back").pressed.emit()
	menu.get_node("%Legislation").pressed.emit()
	var library: String = hud.get_node("Root/MenuPage/%Body").text
	check(library.contains("L05") and library.contains("L15") and not library.contains("L03"), "Library contains current legislation only")
	hud._close_page()
	menu.get_node("%Settings").pressed.emit()
	hud.get_node("Root/OptionsMenu/%RotationMode").item_selected.emit(1)
	check(board.rotation_input_mode == "keyboard", "Options selects keyboard rotation")
	hud._close_options()
	menu.get_node("%Start").pressed.emit()
	check(not menu.get_node("%Home").visible and menu.get_node("%Options").visible, "Start opens player selection")
	menu.get_node("%Options").get_child(0).pressed.emit()
	await frames()
	check(scene.game != null and not menu.visible and not board.get_node("MenuTower").visible, "Player selection starts game and removes display tower")
	check(hud.modal.get_global_rect().position.y > 500, "Turn prompt stays at bottom edge")
	hud._show_options()
	var confirm := InputEventKey.new()
	confirm.keycode = KEY_SPACE
	confirm.physical_keycode = KEY_SPACE
	confirm.pressed = true
	Input.parse_input_event(confirm)
	await frames()
	confirm.pressed = false
	Input.parse_input_event(confirm)
	await frames()
	check(scene.game.checkpoint and hud.pending, "Options keyboard cannot advance underlying turn prompt")
	hud.choose("begin")
	check(scene.game.checkpoint, "Overlay guards underlying choice callbacks")
	# Space may open OptionButton's native popup; close it before resuming.
	hud.get_node("Root/OptionsMenu/%RotationMode").get_popup().hide()
	hud._close_options()
	scene.game.forced_card = 8
	hud.choose("begin")
	await frames()
	check(hud.modal.anchor_left == 1.0 and not hud.get_node("%CardsDock").visible, "Card decision occupies card area")
	hud.choose(0)
	await frames()
	var arrows = hud.get_node("Root/RotationControls")
	check(not arrows.visible, "Keyboard mode hides rotation arrows")
	hud._show_options()
	var basis_before: Basis = board.rotation_basis
	board.rotate_preview("turn", 1)
	check(board.rotation_basis.is_equal_approx(basis_before), "Options blocks placement input")
	hud.get_node("Root/OptionsMenu/%RotationMode").item_selected.emit(0)
	hud._close_options()
	await frames()
	check(arrows.visible, "Click mode reveals arrows around bloc")
	var arrow = arrows.get_node("%XZ")
	var before_positions: Array = arrows.get_children().map(func(a): return a.position)
	var world_paths: Array = arrows.get_children().map(func(a): return a.world_path.duplicate())
	board.rotate_preview("side", 1)
	await frames()
	check(arrows.get_children().map(func(a): return a.world_path) == world_paths, "Bloc rotation leaves every arrow point fixed in 3D")
	board.rotate_preview("side", -1)
	await frames()
	board.yaw += 1.1
	board.pitch = 0.5
	board.zoom_factor = 0.75
	board._update_camera()
	await frames()
	check(arrows.get_children().map(func(a): return a.world_path) == world_paths, "Orbit and zoom leave every arrow point fixed in 3D")
	check(arrows.get_children().map(func(a): return a.position) != before_positions, "Camera changes only the projection of world anchors")
	board.grid += Vector3i(1, 0, 0)
	board._update_preview()
	await frames()
	for i in range(3):
		check(arrows.get_child(i).world_path[0].is_equal_approx(world_paths[i][0] + board.global_basis * Vector3.RIGHT), "Moving bloc translates each arrow equally")
	board.grid -= Vector3i(1, 0, 0)
	board._update_preview()
	await frames()
	check(arrows.get_children().size() == 3, "Exactly three plane arrows")
	var pos: Vector2 = arrow.position + arrow.path[16]
	var move := InputEventMouseMotion.new()
	move.position = pos
	Input.parse_input_event(move)
	await frames()
	var click := InputEventMouseButton.new()
	click.position = pos
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	await frames()
	click.pressed = false
	Input.parse_input_event(click)
	await frames()
	check(not board.rotation_basis.is_equal_approx(basis_before), "Pointer click reaches the on-bloc rotation arrow")
	check(not board.rotating, "Arrow click does not start camera drag")
	check(arrow.animation_phase > 0.0, "Hover and click animate the directional arrow")
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_E
	var clicked: Basis = board.rotation_basis
	board._unhandled_input(key)
	check(board.rotation_basis.is_equal_approx(clicked), "Click mode does not also accept keyboard rotation")
	for viewport_size in [Vector2i(1920, 1080), Vector2i(1280, 800)]:
		root.size = viewport_size
		await frames()
		check(board.camera.unproject_position(board.focus).distance_to(board.view_rect.get_center()) < 2, "Camera stays centered after resize")
		check(arrows.get_children().all(func(a): return board.view_rect.encloses(a.get_global_rect())), "Rotation controls remain visible after resize")
	board.ended = true
	board.placement_confirmed.emit()
	scene.queue_free()
	await frames()
	print("%s menu flow, library, options and pointer arrows" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)
