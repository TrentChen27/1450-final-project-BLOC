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
	check(menu.get_node("%Home").get_child_count() == 4, "Menu has only Start, How to play, Legislation cards and Exit")
	check(not hud.has_node("Root/OptionsMenu") and not hud.has_node("Root/RotationControls"), "Options and rotation arrow UI removed")
	menu.get_node("%Start").pressed.emit()
	check(not menu.get_node("%Home").visible and menu.get_node("%Options").visible, "Start opens player selection")
	menu.get_node("%Options").get_child(0).pressed.emit()
	await frames()
	check(scene.game != null and not menu.visible and not board.get_node("MenuTower").visible, "Player selection starts game and removes display tower")
	check(hud.modal.get_global_rect().position.y > 500, "Turn prompt stays at bottom edge")
	scene.game.forced_card = 8
	hud.choose("begin")
	await frames()
	check(hud.modal.anchor_left == 1.0 and not hud.get_node("%CardsDock").visible, "Card decision occupies card area")
	hud.choose(0)
	await frames()
	var before: Basis = board.rotation_basis
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_Q
	board._unhandled_input(key)
	check(not board.rotation_basis.is_equal_approx(before), "Keyboard rotation is enabled without changing settings")
	for viewport_size in [Vector2i(1920, 1080), Vector2i(1280, 800)]:
		root.size = viewport_size
		await frames()
		check(board.camera.unproject_position(board.focus).distance_to(board.view_rect.get_center()) < 2, "Camera stays centered after resize")
	board.ended = true
	board.placement_confirmed.emit()
	scene.queue_free()
	await frames()
	print("%s menu flow, library and default keyboard controls" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)
