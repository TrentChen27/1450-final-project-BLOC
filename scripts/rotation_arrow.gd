@tool
extends Button
## A clickable arc projected from the held bloc's local 3D rotation plane.
@export_range(0.2, 3.0) var animation_speed := 0.8
var animation_phase := 0.0
var click_feedback := 0.0
var path := PackedVector2Array()
var world_path := PackedVector3Array()

func _ready() -> void:
	for state in ["normal", "hover", "pressed", "focus"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	button_down.connect(func():
		click_feedback = 0.6
		queue_redraw())
	button_up.connect(queue_redraw)

func set_path(screen_points: PackedVector2Array, world_points: PackedVector3Array) -> void:
	world_path = world_points
	var bounds := Rect2(screen_points[0], Vector2.ZERO)
	for point in screen_points: bounds = bounds.expand(point)
	bounds = bounds.grow(14)
	position = bounds.position
	size = bounds.size
	path.clear()
	for point in screen_points: path.append(point - position)
	queue_redraw()

func _has_point(point: Vector2) -> bool:
	# Only the visible arc is clickable, not the empty box around it.
	for i in range(1, path.size()):
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, path[i - 1], path[i])) <= 12:
			return true
	return false

func _process(delta: float) -> void:
	if Engine.is_editor_hint(): return
	click_feedback = maxf(0.0, click_feedback - delta)
	if is_visible_in_tree() and (is_hovered() or click_feedback > 0.0):
		animation_phase = fposmod(animation_phase + delta * animation_speed, 1.0)
		queue_redraw()
	elif animation_phase != 0.0:
		animation_phase = 0.0
		queue_redraw()

func _draw_head(tip: Vector2, direction: Vector2, tint: Color) -> void:
	var wing := direction.orthogonal() * 5
	draw_colored_polygon(PackedVector2Array([tip + direction * 3, tip - direction * 8 + wing, tip - direction * 8 - wing]), tint)

func _draw() -> void:
	if path.size() < 3: return
	var tint := Color("ffdc91") if is_hovered() or click_feedback > 0 else Color("fff2d2")
	draw_polyline(path, Color(0.04, 0.03, 0.02, 0.85), 5.0, true)
	draw_polyline(path, tint, 2.5, true)
	_draw_head(path[-1], (path[-1] - path[-3]).normalized(), tint)
	if is_hovered() or click_feedback > 0:
		# A travelling chevron traces the same direction as the actual rotation.
		var progress := animation_phase * (path.size() - 1)
		var i := mini(int(progress), path.size() - 2)
		_draw_head(path[i].lerp(path[i + 1], progress - i), (path[i + 1] - path[i]).normalized(), Color.WHITE)
