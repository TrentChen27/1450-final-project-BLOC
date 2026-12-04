extends Control
## Board-space arrow anchors follow placement translation, never camera or bloc rotation.
var body_id := 0
var anchor_world := Vector3.ZERO
var last_grid := Vector3i.ZERO
@export var arrow_radius := 0.30
@export var yz_offset := Vector3(-1.3, 0, 0.9)
@export var xy_offset := Vector3(0, 1.5, 0)
@export var xz_offset := Vector3(1.1, 0, 1.1)

func connect_board(board) -> void:
	%YZ.pressed.connect(board.rotate_preview.bind("forward", 1))
	%XZ.pressed.connect(board.rotate_preview.bind("turn", 1))
	%XY.pressed.connect(board.rotate_preview.bind("side", 1))

func update_for(board, _stage: Rect2) -> void:
	if body_id != board.preview.get_instance_id():
		body_id = board.preview.get_instance_id()
		anchor_world = board.preview.global_position
		last_grid = board.grid
	if last_grid != board.grid:
		anchor_world += board.global_basis * Vector3(board.grid - last_grid)
		last_grid = board.grid
	for plane in ["YZ", "XZ", "XY"]:
		var offset: Vector3 = {"YZ": yz_offset, "XY": xy_offset, "XZ": xz_offset}[plane]
		var axis: Vector3 = {"YZ": Vector3.RIGHT, "XZ": Vector3.UP, "XY": Vector3.BACK}[plane]
		var radial: Vector3 = {"YZ": Vector3.BACK, "XZ": Vector3.RIGHT, "XY": Vector3.UP}[plane]
		var points := PackedVector2Array()
		var world_points := PackedVector3Array()
		for i in range(33):
			var angle := lerpf(0.3, 5.2, i / 32.0)
			var world: Vector3 = anchor_world + board.global_basis * (offset + Basis(axis, angle) * radial * arrow_radius)
			world_points.append(world)
			# Projection changes the view of a fixed 3D path, never the path itself.
			points.append(board.camera.unproject_position(world))
		get_node("%" + plane).set_path(points, world_points)
