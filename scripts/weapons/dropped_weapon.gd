class_name DroppedWeapon
extends RigidBody3D
## World physical pickup representing a dropped weapon with preserved ammo and skin material.

const MAX_DROPS := 20

static var _active_drops: Array[DroppedWeapon] = []

var weapon_data: WeaponData
var mag_ammo: int = 0
var reserve_ammo: int = 0
var custom_skin: StandardMaterial3D
var _pickup_cooldown: float = 0.45

var _visual_root: Node3D
var _pickup_area: Area3D


func _ready() -> void:
	collision_layer = 16 # Layer 5: DroppedItem
	collision_mask = 1   # Layer 1: World
	mass = 2.4

	var phys := PhysicsMaterial.new()
	phys.bounce = 0.2
	phys.friction = 0.8
	physics_material_override = phys

	_ensure_collider_and_area()
	_rebuild_visual()

	while _active_drops.size() >= MAX_DROPS:
		var oldest := _active_drops.pop_front() as DroppedWeapon
		if is_instance_valid(oldest):
			oldest.queue_free()
	_active_drops.append(self)


func _exit_tree() -> void:
	_active_drops.erase(self)


func _process(delta: float) -> void:
	if _pickup_cooldown > 0.0:
		_pickup_cooldown = maxf(_pickup_cooldown - delta, 0.0)


func setup(data: WeaponData, mag: int, reserve: int, skin_override: StandardMaterial3D = null) -> void:
	weapon_data = data
	mag_ammo = mag
	reserve_ammo = reserve
	custom_skin = skin_override
	if is_inside_tree():
		_rebuild_visual()


func can_pickup() -> bool:
	return _pickup_cooldown <= 0.0 and weapon_data != null


static func clear_all() -> void:
	for d in _active_drops:
		if is_instance_valid(d):
			d.queue_free()
	_active_drops.clear()


func _ensure_collider_and_area() -> void:
	if get_node_or_null("WorldShape") == null:
		var col := CollisionShape3D.new()
		col.name = "WorldShape"
		var box := BoxShape3D.new()
		box.size = Vector3(0.22, 0.16, 0.65)
		col.shape = box
		add_child(col)

	_pickup_area = get_node_or_null("PickupArea") as Area3D
	if _pickup_area == null:
		_pickup_area = Area3D.new()
		_pickup_area.name = "PickupArea"
		add_child(_pickup_area)

		var area_col := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 1.65
		area_col.shape = sphere
		_pickup_area.add_child(area_col)

	_pickup_area.collision_layer = 32 # Layer 6: PickupArea
	_pickup_area.collision_mask = 2   # Layer 2: Player
	if not _pickup_area.body_entered.is_connected(_on_body_entered):
		_pickup_area.body_entered.connect(_on_body_entered)
	if not _pickup_area.body_exited.is_connected(_on_body_exited):
		_pickup_area.body_exited.connect(_on_body_exited)


func _rebuild_visual() -> void:
	if is_instance_valid(_visual_root):
		_visual_root.queue_free()
		_visual_root = null

	_visual_root = Node3D.new()
	_visual_root.name = "Visual"
	add_child(_visual_root)

	if weapon_data == null:
		return

	var mat: StandardMaterial3D = custom_skin if custom_skin != null else weapon_data.skin_material

	if weapon_data.drop_model_scene != null:
		var inst := weapon_data.drop_model_scene.instantiate()
		if inst is Node3D:
			var n3 := inst as Node3D
			n3.scale = weapon_data.drop_model_scale
			_visual_root.add_child(n3)
			if custom_skin != null or weapon_data.override_skin:
				_apply_skin_recursive(n3, mat)
			else:
				_enhance_pbr_recursive(n3, weapon_data.drop_model_scene.resource_path.get_base_dir())
			return

	# Clean procedural world pickup mesh for weapons without standalone drop .fbx.
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	if weapon_data.is_pistol:
		box.size = Vector3(0.05, 0.08, 0.28)
	elif weapon_data.procedural_style == "awp":
		box.size = Vector3(0.06, 0.11, 0.92)
	else:
		box.size = Vector3(0.06, 0.10, 0.68)
	body.mesh = box
	if mat != null:
		body.material_override = mat
	_visual_root.add_child(body)

	var grip := MeshInstance3D.new()
	var gbox := BoxMesh.new()
	gbox.size = Vector3(0.04, 0.11, 0.06)
	grip.mesh = gbox
	grip.position = Vector3(0.0, -0.07, 0.08)
	if mat != null:
		grip.material_override = mat
	_visual_root.add_child(grip)


func _apply_skin_recursive(node: Node, mat: StandardMaterial3D) -> void:
	if mat == null:
		return
	if node is MeshInstance3D:
		var lower := node.name.to_lower()
		if not lower.contains("arm") and not lower.contains("hand"):
			(node as MeshInstance3D).material_override = mat
	for child in node.get_children():
		_apply_skin_recursive(child, mat)


func _enhance_pbr_recursive(node: Node, folder_hint: String) -> void:
	if node is MeshInstance3D:
		PBRMaterialLibrary.enhance_fbx_mesh_surfaces(node as MeshInstance3D, folder_hint)
	for child in node.get_children():
		_enhance_pbr_recursive(child, folder_hint)


func _on_body_entered(body: Node3D) -> void:
	if body is FPSController:
		var wm := body.get_node_or_null("WeaponManager") as WeaponManager
		if wm != null:
			wm.notify_nearby_drop(self, true)


func _on_body_exited(body: Node3D) -> void:
	if body is FPSController:
		var wm := body.get_node_or_null("WeaponManager") as WeaponManager
		if wm != null:
			wm.notify_nearby_drop(self, false)
