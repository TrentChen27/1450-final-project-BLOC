extends Node3D
# Visual only: never creates physics bodies or changes supply/scoring.
var source_id := 0
var tint := StandardMaterial3D.new()
func _ready() -> void:
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.albedo_color = Color(0.35, 1.0, 0.78, 0.32)
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.cull_mode = BaseMaterial3D.CULL_DISABLED
	$Guide.material_override = tint
func show_landing(body: Node3D, distance: float) -> void:
	if source_id != body.get_instance_id():
		for child in $Shape.get_children():
			child.free()
		for collider in body.collision_nodes:
			var original: MeshInstance3D = collider.get_node("Mesh")
			var mesh := MeshInstance3D.new()
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mesh.mesh = original.mesh
			mesh.transform = collider.transform * original.transform
			mesh.material_override = tint
			$Shape.add_child(mesh)
		source_id = body.get_instance_id()
	$Shape.transform = body.transform
	$Shape.position.y -= distance
	$Guide.position = body.position - Vector3(0, distance * 0.5, 0)
	$Guide.scale = Vector3(1, maxf(0.001, distance), 1)
	$Guide.visible = distance > 0.08
	show()
