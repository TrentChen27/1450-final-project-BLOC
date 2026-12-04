extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run_tests")
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func frames(count := 2) -> void:
	for _i in range(count): await process_frame
func run_tests() -> void:
	change_scene_to_file("res://scenes/Main.tscn")
	await frames()
	var scene = current_scene
	scene.hud.options.get_child(0).pressed.emit()
	await frames()
	check(scene.game.players.size() == 2 and scene.game.checkpoint, "Setup buttons create actual game")
	scene.game._request_debug("give", 15, (scene.game.active + 1) % 2, 3)
	await frames()
	check(scene.game.checkpoint and scene.game.players[(scene.game.active + 1) % 2].hand.has(15), "Debug mutation resumes checkpoint")
	scene.game._request_debug("force", 8, 0, 3)
	await frames()
	scene.hud.options.get_child(0).pressed.emit()
	await frames()
	check(scene.hud.prompt_label.text.contains("Use a card?"), "Normal turn draws forced card and prompts voluntary play")
	scene.hud.options.get_child(0).pressed.emit()
	await frames()
	check(scene.board.preview != null and not scene.hud.modal.visible, "Placement opens and prompt hides")
	var controls = scene.hud.get_node("Root/RotationControls")
	var initial_basis: Basis = scene.board.rotation_basis
	for pair in [["XZ", KEY_Q], ["YZ", KEY_Z], ["XY", KEY_C]]:
		controls.get_node("%" + pair[0]).pressed.emit()
		var clicked_basis: Basis = scene.board.rotation_basis
		scene.board.reset_rotation()
		var rotation_key := InputEventKey.new()
		rotation_key.pressed = true
		rotation_key.physical_keycode = pair[1]
		scene.hud._set_rotation_mode(1)
		scene.board._unhandled_input(rotation_key)
		scene.hud._set_rotation_mode(0)
		check(scene.board.rotation_basis.is_equal_approx(clicked_basis), "Rotation button matches keyboard " + pair[0])
		scene.board.reset_rotation()
	var held_grid: Vector3i = scene.board.grid
	scene.hud.get_node("%FreeLook").pressed.emit()
	scene.hud.tower_buttons[(scene.board.preview_owner + 1) % 2].pressed.emit()
	await frames()
	check(scene.hud.get_node("%DropBloc").disabled and not controls.visible, "Inspection disables placement UI")
	scene.hud.get_node("%DropView").pressed.emit()
	await frames()
	check(scene.board.inspected_owner == scene.board.preview_owner and scene.board.grid == held_grid and scene.board.rotation_basis.is_equal_approx(initial_basis), "Return button restores destination and preserves placement")
	check(controls.visible and controls.get_children().all(func(arrow): return scene.board.view_rect.encloses(arrow.get_global_rect())), "Rotation arrows fit inside stage")
	check(scene.board.camera.unproject_position(scene.board.focus).distance_to(scene.board.view_rect.get_center()) < 2.0, "HUD stage centers camera")
	scene.board.grid = Vector3i.ZERO
	scene.board._update_preview()
	if not scene.board.valid_preview:
		print("INVALID ", scene.board.preview_reason, " ", scene.board.preview.data, " grid ", scene.board.grid, " corners ", scene.board.preview.corners())
	check(scene.board.valid_preview, "Drawn piece has a valid foundation position")
	var discard_button = scene.hud.root.find_children("*", "Button", true, false).filter(func(button): return button.text == "Discard pile")[0]
	if discard_button.focus_mode != Control.FOCUS_NONE:
		discard_button.grab_focus()
	discard_button.pressed.emit()
	await frames()
	var dialog = scene.hud.root.get_children().filter(func(node): return node is AcceptDialog)[0]
	dialog.confirmed.emit()
	await frames()
	scene.hud.debug_panel.show()
	if scene.hud.pause_after.focus_mode != Control.FOCUS_NONE:
		scene.hud.pause_after.grab_focus()
	var key := InputEventKey.new()
	key.physical_keycode = KEY_SPACE
	key.keycode = KEY_SPACE
	key.pressed = true
	Input.parse_input_event(key)
	await frames()
	key.pressed = false
	Input.parse_input_event(key)
	var guard := 0
	while scene.board.settling and guard < 900:
		await physics_frame
		guard += 1
	await frames()
	check(scene.board.preview == null and scene.board.owned(scene.game.active).size() == 1, "Space releases real body and settlement completes")
	check(scene.hud.prompt_label.text.contains("END OF TURN"), "Actual UI opens extra-turn reaction")
	scene.hud.choose(15)
	await frames()
	scene.hud.choose(true)
	await frames()
	check(scene.game.checkpoint and scene.game.extra_turn, "Extra turn returns to checkpoint")
	scene.game.forced_card = 8
	scene.hud.choose("begin")
	await frames()
	scene.hud.choose(8)
	await frames()
	scene.hud.choose((scene.game.active + 1) % 2)
	await frames()
	check(scene.board.preview != null and scene.board.preview.data.value == -2, "Harmful physical card can be placed through real UI")
	var old_scene = weakref(scene)
	reload_current_scene()
	await frames(4)
	check(old_scene.get_ref() == null and current_scene.game == null and current_scene.hud.pending, "Restart during preview clears old game and returns to setup")
	current_scene.hud.choose(4)
	await frames()
	check(current_scene.game.players.size() == 4 and current_scene.board.origins.size() == 4, "Four-player setup works after restart")
	print("%s integration: setup, debug, UI prompts, Space input, settling, extra turn, card object, pending restart, four players" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)
