class_name ShellCasing
extends RigidBody3D
## Physical ejected shell casing that tumbles and bounces off world geometry before expiring.

const MAX_SHELLS := 35
const SHELL_LIFETIME := 4.0

static var _active_shells: Array[ShellCasing] = []
static var _fallback_mesh: CylinderMesh
static var _brass_material: StandardMaterial3D

var _ttl: float = SHELL_LIFETIME


static func spawn_shell(parent: Node, origin: Vector3, basis_ref: Basis, custom_mesh: Mesh = null, mesh_scale: float = 0.08) -> void:
	if parent == null:
		return
	_ensure_shared_resources()

	while _active_shells.size() >= MAX_SHELLS:
		var oldest := _active_shells.pop_front() as ShellCasing
		if is_instance_valid(oldest):
			oldest.queue_free()

	var shell := ShellCasing.new()
	shell.collision_layer = 0
	shell.collision_mask = 1
	shell.mass = 0.02
	shell.gravity_scale = 1.15
	shell.continuous_cd = false

	var phys_mat := PhysicsMaterial.new()
	phys_mat.bounce = 0.38
	phys_mat.friction = 0.5
	shell.physics_material_override = phys_mat

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.015, 0.038, 0.015)
	col.shape = box
	shell.add_child(col)

	var mi := MeshInstance3D.new()
	mi.mesh = custom_mesh if custom_mesh != null else _fallback_mesh
	if custom_mesh != null:
		mi.scale = Vector3.ONE * mesh_scale
	mi.material_override = _brass_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.add_child(mi)

	parent.add_child(shell)
	shell.global_position = origin
	shell.global_basis = basis_ref

	var right_dir := basis_ref.x.normalized()
	var up_dir := basis_ref.y.normalized()
	var back_dir := basis_ref.z.normalized()
	var eject_vel := right_dir * randf_range(2.2, 3.3) + up_dir * randf_range(1.4, 2.3) + back_dir * randf_range(0.3, 1.0)
	shell.linear_velocity = eject_vel
	shell.angular_velocity = Vector3(
		randf_range(-18.0, 18.0),
		randf_range(-14.0, 14.0),
		randf_range(-20.0, 20.0)
	)
	_active_shells.append(shell)


func _process(delta: float) -> void:
	_ttl -= delta
	if _ttl <= 0.0:
		_active_shells.erase(self)
		queue_free()


static func clear_all() -> void:
	for s in _active_shells:
		if is_instance_valid(s):
			s.queue_free()
	_active_shells.clear()
	_fallback_mesh = null
	_brass_material = null


static func _ensure_shared_resources() -> void:
	if _fallback_mesh == null:
		_fallback_mesh = CylinderMesh.new()
		_fallback_mesh.top_radius = 0.006
		_fallback_mesh.bottom_radius = 0.007
		_fallback_mesh.height = 0.032
		_fallback_mesh.radial_segments = 8
	if _brass_material == null:
		_brass_material = StandardMaterial3D.new()
		_brass_material.albedo_color = Color(0.86, 0.67, 0.25)
		_brass_material.metallic = 0.88
		_brass_material.roughness = 0.25
