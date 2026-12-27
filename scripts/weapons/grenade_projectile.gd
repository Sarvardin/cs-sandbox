class_name GrenadeProjectile
extends RigidBody3D
## Physics grenade projectile supporting Flashbang (LOS + view-angle blind),
## Smoke (GPUParticles3D + vision-blocking SmokeVolume), and HE (radius falloff + shake).

const GRENADE_MODEL_SCENE: PackedScene = preload("res://assets/weapons/fps_pack/Grenade/Grenade.fbx")
const SFX_BOUNCE: AudioStream = preload("res://assets/audio/grenade_bounce.wav")
const SFX_FLASH_BOOM: AudioStream = preload("res://assets/audio/flashbang_explode.wav")
const SFX_FLASH_RING: AudioStream = preload("res://assets/audio/flash_ring.wav")
const SFX_SMOKE_HISS: AudioStream = preload("res://assets/audio/smoke_hiss.wav")
const SFX_HE_BOOM: AudioStream = preload("res://assets/audio/he_explode.wav")

static var _transient_effects: Array[Node] = []

var grenade_kind: int = WeaponData.GrenadeKind.HE
var thrower_is_player: bool = true
var weapon_ref: WeaponData

var _fuse_timer: float = 1.5
var _detonated: bool = false
var _has_bounced: bool = false
var _bounce_cooldown: float = 0.0
var _stop_check_timer: float = 0.0
var _sfx_player: AudioStreamPlayer3D


func _ready() -> void:
	collision_layer = 16 # Layer 5: DroppedItem
	collision_mask = 1   # Layer 1: World
	mass = 0.45
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4

	var phys := PhysicsMaterial.new()
	phys.bounce = 0.35 if grenade_kind == WeaponData.GrenadeKind.SMOKE else 0.45
	phys.friction = 0.85 if grenade_kind == WeaponData.GrenadeKind.SMOKE else 0.65
	physics_material_override = phys
	if grenade_kind == WeaponData.GrenadeKind.SMOKE:
		linear_damp = 0.7
		angular_damp = 1.2

	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.09
	col.shape = sph
	add_child(col)

	_sfx_player = AudioStreamPlayer3D.new()
	_sfx_player.unit_size = 6.0
	_sfx_player.max_db = 2.0
	add_child(_sfx_player)

	_build_visual()
	body_entered.connect(_on_body_entered)

	match grenade_kind:
		WeaponData.GrenadeKind.FLASHBANG:
			_fuse_timer = 1.5
		WeaponData.GrenadeKind.SMOKE:
			_fuse_timer = 2.4
		WeaponData.GrenadeKind.HE:
			_fuse_timer = 1.6


func _process(delta: float) -> void:
	if _detonated:
		return

	if _bounce_cooldown > 0.0:
		_bounce_cooldown = maxf(_bounce_cooldown - delta, 0.0)

	_fuse_timer -= delta
	if grenade_kind == WeaponData.GrenadeKind.SMOKE:
		_stop_check_timer += delta
		if _stop_check_timer > 0.45 and linear_velocity.length() < 0.55:
			_detonate()
			return

	if _fuse_timer <= 0.0:
		_detonate()


func _physics_process(_delta: float) -> void:
	if _detonated:
		return

	# Full long-range arc before first impact; natural deceleration after bounce.
	if _has_bounced:
		linear_damp = 2.4
		angular_damp = 3.0
	else:
		linear_damp = 0.12
		angular_damp = 0.5


static func clear_all_effects() -> void:
	for node in _transient_effects:
		if is_instance_valid(node):
			node.queue_free()
	_transient_effects.clear()


func _build_visual() -> void:
	var inst := GRENADE_MODEL_SCENE.instantiate()
	if inst is Node3D:
		var n3 := inst as Node3D
		n3.scale = Vector3(0.11, 0.11, 0.11)
		add_child(n3)
		var mat := StandardMaterial3D.new()
		match grenade_kind:
			WeaponData.GrenadeKind.FLASHBANG:
				mat.albedo_color = Color(0.84, 0.88, 0.96)
			WeaponData.GrenadeKind.SMOKE:
				mat.albedo_color = Color(0.28, 0.36, 0.32)
			_:
				mat.albedo_color = Color(0.24, 0.30, 0.20)
		mat.metallic = 0.35
		mat.roughness = 0.4
		_tint_meshes(n3, mat)


func _tint_meshes(node: Node, mat: StandardMaterial3D) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for child in node.get_children():
		_tint_meshes(child, mat)


func _on_body_entered(_body: Node) -> void:
	if not _has_bounced:
		_has_bounced = true
		linear_velocity *= Vector3(0.6, 0.7, 0.6)
	if _bounce_cooldown <= 0.0 and linear_velocity.length() > 1.2:
		_bounce_cooldown = 0.14
		if _sfx_player != null:
			_sfx_player.stream = SFX_BOUNCE
			_sfx_player.pitch_scale = randf_range(0.92, 1.08)
			_sfx_player.play()


func _detonate() -> void:
	if _detonated:
		return
	_detonated = true

	var origin := global_position
	var world_root := get_tree().current_scene
	if world_root == null:
		world_root = get_parent()

	match grenade_kind:
		WeaponData.GrenadeKind.FLASHBANG:
			_detonate_flashbang(world_root, origin)
		WeaponData.GrenadeKind.SMOKE:
			_detonate_smoke(world_root, origin)
		WeaponData.GrenadeKind.HE:
			_detonate_he(world_root, origin)

	queue_free()


func _detonate_flashbang(world_root: Node, origin: Vector3) -> void:
	_spawn_audio_burst(world_root, origin, SFX_FLASH_BOOM, 14.0, 4.0)
	_spawn_flash_burst_light(world_root, origin, Color(1.0, 1.0, 1.0), 8.0, 0.16)

	var space := get_world_3d().direct_space_state
	for player in get_tree().get_nodes_in_group("player"):
		if player is FPSController:
			var p := player as FPSController
			var eye_pos := p.camera.global_position if p.camera != null else p.global_position + Vector3.UP * 1.6
			var dist := origin.distance_to(eye_pos)
			if dist <= 28.0 and _has_los(space, origin, eye_pos, [self, p], 1 | 64):
				var cam_fwd := -p.camera.global_transform.basis.z.normalized() if p.camera != null else -p.global_transform.basis.z.normalized()
				var dir_to_flash := (origin - eye_pos).normalized()
				var view_dot := cam_fwd.dot(dir_to_flash)
				var dist_factor := clampf(1.0 - dist / 28.0, 0.15, 1.0)
				var angle_factor := clampf((view_dot + 0.35) / 1.35, 0.2, 1.0)
				var intensity := clampf(dist_factor * angle_factor * 1.2, 0.18, 1.0)
				var hud := p.get_node_or_null("HUD") as HUD
				if hud != null:
					hud.trigger_flashbang(intensity)
				_spawn_flash_ring_on_player(p, intensity)

	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is TargetBot:
			var b := bot as TargetBot
			if not b._is_alive:
				continue
			var b_eye := b.global_position + Vector3.UP * 1.55
			var dist := origin.distance_to(b_eye)
			if dist <= 18.0 and _has_los(space, origin, b_eye, [self, b], 1 | 64):
				b.apply_flash(clampf(3.0 * (1.0 - dist / 22.0), 1.0, 3.0))


func _spawn_flash_ring_on_player(player: Node, intensity: float) -> void:
	var asp := AudioStreamPlayer.new()
	asp.stream = SFX_FLASH_RING
	asp.volume_db = lerpf(-16.0, -3.0, intensity)
	player.add_child(asp)
	asp.play()
	asp.finished.connect(asp.queue_free)


func _detonate_smoke(world_root: Node, origin: Vector3) -> void:
	if world_root == null:
		return
	var cloud := Node3D.new()
	cloud.name = "SmokeCloud"
	world_root.add_child(cloud)
	cloud.global_position = origin + Vector3(0.0, 0.4, 0.0)
	_transient_effects.append(cloud)

	var asp := AudioStreamPlayer3D.new()
	asp.stream = SFX_SMOKE_HISS
	asp.unit_size = 10.0
	asp.max_db = 2.0
	cloud.add_child(asp)
	asp.play()

	# Vision-blocking volume on Layer 7 (SmokeVolume) for Bot & Flash LOS checks.
	var occluder := StaticBody3D.new()
	occluder.name = "SmokeOccluder"
	occluder.collision_layer = 64 # Layer 7: SmokeVolume
	occluder.collision_mask = 0
	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 3.4
	col.shape = sph
	occluder.add_child(col)
	cloud.add_child(occluder)

	var particles := GPUParticles3D.new()
	particles.amount = 96
	particles.lifetime = 3.5
	particles.preprocess = 0.6
	particles.explosiveness = 0.1
	particles.randomness = 0.35

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 1.6
	pmat.direction = Vector3(0, 1, 0)
	pmat.spread = 48.0
	pmat.initial_velocity_min = 0.5
	pmat.initial_velocity_max = 1.4
	pmat.gravity = Vector3(0, 0.15, 0)
	pmat.damping_min = 0.5
	pmat.damping_max = 1.0
	pmat.scale_min = 2.2
	pmat.scale_max = 3.6
	particles.process_material = pmat

	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 0.85
	sphere_mesh.height = 1.7
	sphere_mesh.radial_segments = 10
	sphere_mesh.rings = 6

	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.albedo_color = Color(0.76, 0.78, 0.80, 0.78)
	smoke_mat.roughness = 0.95
	sphere_mesh.material = smoke_mat
	particles.draw_pass_1 = sphere_mesh
	cloud.add_child(particles)
	particles.emitting = true

	var timer := cloud.get_tree().create_timer(14.0)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(cloud):
			_transient_effects.erase(cloud)
			cloud.queue_free()
	)


func _detonate_he(world_root: Node, origin: Vector3) -> void:
	_spawn_audio_burst(world_root, origin, SFX_HE_BOOM, 18.0, 5.0)
	_spawn_flash_burst_light(world_root, origin, Color(1.0, 0.6, 0.2), 10.0, 0.22)
	_spawn_he_explosion_particles(world_root, origin)

	var space := get_world_3d().direct_space_state
	var los_origin := origin + Vector3.UP * 0.2
	var max_radius := 7.8
	var max_dmg := weapon_ref.damage if weapon_ref != null else 98.0

	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is TargetBot:
			var b := bot as TargetBot
			if not b._is_alive:
				continue
			var b_pos := b.global_position + Vector3.UP * 1.0
			var dist := origin.distance_to(b_pos)
			if dist <= max_radius and _has_los(space, los_origin, b_pos, [self, b], 1):
				var dmg := max_dmg * clampf(1.0 - (dist / max_radius), 0.0, 1.0)
				if dmg >= 1.0:
					var dealt := b.apply_damage(dmg, false, weapon_ref, thrower_is_player)
					if thrower_is_player and dealt > 0:
						for player in get_tree().get_nodes_in_group("player"):
							var hud := player.get_node_or_null("HUD") as HUD
							if hud != null:
								hud.log_damage(dealt, false)

	for player in get_tree().get_nodes_in_group("player"):
		if player is FPSController:
			var p := player as FPSController
			var p_pos := p.global_position + Vector3.UP * 1.0
			var dist := origin.distance_to(p_pos)
			if dist <= 16.0:
				p.add_camera_shake(clampf(0.55 * (1.0 - dist / 16.0), 0.05, 0.55))
			if dist <= max_radius and _has_los(space, los_origin, p_pos, [self, p], 1):
				var dmg := max_dmg * 0.7 * clampf(1.0 - (dist / max_radius), 0.0, 1.0)
				if dmg >= 1.0:
					p.take_damage(dmg, origin, "HE Grenade", false, 0.6)


func _spawn_he_explosion_particles(world_root: Node, origin: Vector3) -> void:
	if world_root == null:
		return
	var holder := Node3D.new()
	world_root.add_child(holder)
	holder.global_position = origin
	_transient_effects.append(holder)

	var particles := GPUParticles3D.new()
	particles.amount = 48
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.lifetime = 0.75

	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0, 1, 0)
	pmat.spread = 85.0
	pmat.initial_velocity_min = 4.0
	pmat.initial_velocity_max = 11.0
	pmat.gravity = Vector3(0, -14.0, 0)
	pmat.scale_min = 0.25
	pmat.scale_max = 0.7
	particles.process_material = pmat

	var sphere := SphereMesh.new()
	sphere.radius = 0.35
	sphere.height = 0.7
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.55, 0.15)
	sphere.material = mat
	particles.draw_pass_1 = sphere
	holder.add_child(particles)
	particles.emitting = true

	var timer := holder.get_tree().create_timer(1.4)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(holder):
			_transient_effects.erase(holder)
			holder.queue_free()
	)


func _spawn_audio_burst(world_root: Node, origin: Vector3, stream: AudioStream, unit_sz: float, db: float) -> void:
	if world_root == null or stream == null:
		return
	var asp := AudioStreamPlayer3D.new()
	asp.stream = stream
	asp.unit_size = unit_sz
	asp.max_db = db
	world_root.add_child(asp)
	asp.global_position = origin
	asp.play()
	asp.finished.connect(asp.queue_free)


func _spawn_flash_burst_light(world_root: Node, origin: Vector3, col: Color, energy: float, dur: float) -> void:
	if world_root == null:
		return
	var light := OmniLight3D.new()
	light.light_color = col
	light.light_energy = energy
	light.omni_range = 16.0
	world_root.add_child(light)
	light.global_position = origin + Vector3.UP * 0.25
	var timer := light.get_tree().create_timer(dur)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(light):
			light.queue_free()
	)


func _has_los(space: PhysicsDirectSpaceState3D, from_pos: Vector3, to_pos: Vector3, excludes: Array, mask: int) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos, mask)
	var rid_excludes: Array[RID] = []
	for ex in excludes:
		if ex is CollisionObject3D:
			rid_excludes.append((ex as CollisionObject3D).get_rid())
	query.exclude = rid_excludes
	var hit := space.intersect_ray(query)
	return hit.is_empty()
