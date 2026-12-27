class_name BulletTracer
extends MeshInstance3D
## Fast fading 3D bullet tracer line spawned between muzzle and raycast impact point.

const TRACER_LIFETIME := 0.085

var _ttl: float = TRACER_LIFETIME
var _mat: StandardMaterial3D


static func spawn_tracer(parent: Node, start_pos: Vector3, end_pos: Vector3, color: Color = Color(1.0, 0.88, 0.48, 0.9)) -> void:
	if parent == null:
		return
	var dist := start_pos.distance_to(end_pos)
	if dist < 0.25:
		return

	var tracer := BulletTracer.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.014, 0.014, dist)
	tracer.mesh = box
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	tracer._mat = mat
	tracer.material_override = mat

	parent.add_child(tracer)
	var mid := (start_pos + end_pos) * 0.5
	tracer.global_position = mid
	var dir := (end_pos - start_pos).normalized()
	var up_vec := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.99 else Vector3.UP
	tracer.look_at(end_pos, up_vec)


func _process(delta: float) -> void:
	_ttl -= delta
	if _ttl <= 0.0:
		queue_free()
		return
	var alpha := clampf(_ttl / TRACER_LIFETIME, 0.0, 1.0)
	if _mat != null:
		_mat.albedo_color.a = alpha * 0.85
	scale.x = alpha
	scale.y = alpha
