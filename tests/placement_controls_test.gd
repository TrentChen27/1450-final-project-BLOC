extends SceneTree
var failures := 0
func _initialize(): call_deferred("run_checks")
func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)
func run_checks():
	var board = load("res://scenes/board/Board.tscn").instantiate()
	root.add_child(board)
	board.setup(2)
	await physics_frame
	if not board.has_method("set_camera_mode"):
		check(false, "Board needs explicit Drop and Free look modes")
		quit(1)
		return
	board.place({"id": 100, "value": 1, "shape": "test", "cells": [Vector3i.ZERO, Vector3i(1, 0, 0)], "card": 0}, 1, 0)
	board.grid = Vector3i(0, 4, 0)
	board._update_preview()
	check(board.camera_mode == "drop", "Placement starts in destination view")
	var rotation: Basis = board.rotation_basis
	board.rotate_preview("turn", 1)
	check(not board.rotation_basis.is_equal_approx(rotation), "Button rotation turns piece")
	board.rotate_preview("turn", -1)
	check(board.rotation_basis.is_equal_approx(rotation), "Inverse rotation restores orientation")
	board.reset_rotation()
	var before: Vector3i = board.grid
	var fixed_yaw: float = board.yaw
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	board._unhandled_input(press)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(80, 20)
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	board._unhandled_input(drag)
	check(board.yaw != fixed_yaw, "Placement view allows orbit")
	check(board.landing_available, "Valid held piece has a landing estimate")
	check(absf(board.landing_distance - 4.01) < 0.04, "Ghost stops at foundation top")
	var support = board.create_bloc({"id": 101, "value": 1, "shape": "support", "cells": [Vector3i.ZERO], "card": 0})
	support.owner_id = 1
	support.placed = true
	support.position = board.origins[1] + Vector3(0.5, 0.5, 0.5)
	support.collision_layer = 1
	support.collision_mask = 1
	await physics_frame
	board._update_preview()
	check(absf(board.landing_distance - 3.02) < 0.05, "Compound sweep stops at highest first contact")
	board.set_camera_mode("free")
	board.inspect_tower(0)
	check(board.inspected_owner == 0 and board.preview_owner == 1, "Inspecting another tower does not retarget placement")
	check(not board.get_node("LandingPreview").visible, "Ghost hidden during inspection")
	board.rotate_preview("turn", 1)
	board.confirm_placement()
	check(board.preview != null and board.rotation_basis.is_equal_approx(rotation), "Free look blocks rotations and dropping")
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_W
	board._unhandled_input(key)
	check(board.grid == before, "Free look blocks movement")
	board._unhandled_input(press)
	board._unhandled_input(drag)
	check(board.yaw != fixed_yaw, "Free look can orbit")
	board.set_camera_mode("drop")
	check(board.inspected_owner == 1 and board.yaw == fixed_yaw, "Return restores destination and fixed angle")
	check(board.grid == before and board.rotation_basis.is_equal_approx(rotation), "Inspection preserves held position and orientation")
	board.grid.x = -8
	board._update_preview()
	check(not board.landing_available, "Invalid position hides misleading ghost")
	board.ended = true
	board.placement_confirmed.emit()
	board.queue_free()
	await process_frame
	print("%s placement controls" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)
