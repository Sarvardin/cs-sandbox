class_name TargetBot
extends CharacterBody3D
## Tactical AI bot with Mixamo skeletal animations, NavigationAgent3D patrol/combat FSM,
## smoke-aware LOS vision cone, strafe-burst combat, BoneAttachment3D hitboxes, and respawn.

enum State {
	PATROL,
	ALERT,
	COMBAT,
	FLASHED,
	DEAD,
}

@export var bot_display_name: String = "Bot"
@export var max_hp: float = 100.0
@export var respawn_time: float = 2.5
@export var flash_duration: float = 0.14

@export_group("AI & Combat")
@export var patrol_speed: float = 2.6
@export var chase_speed: float = 4.4
@export var strafe_speed: float = 2.4
@export var sight_range: float = 22.0
@export var sight_fov_deg: float = 95.0
@export var combat_preferred_range: float = 11.0
@export var burst_damage: float = 7.5
@export var bot_spread_rad: float = 0.085
@export var reaction_delay: float = 0.85
@export var round_start_grace: float = 3.0
@export var patrol_points: Array[Vector3] = []

@export_group("Mixamo Animations")
@export var anim_idle_scene: PackedScene
@export var anim_walk_scene: PackedScene
@export var anim_run_scene: PackedScene
@export var anim_strafe_left_scene: PackedScene
@export var anim_strafe_right_scene: PackedScene
@export var anim_shoot_scene: PackedScene
@export var anim_hit_scene: PackedScene
@export var anim_death_scene: PackedScene

@export_group("Audio")
@export var sfx_hit_body: AudioStream
@export var sfx_hit_headshot: AudioStream
@export var sfx_shoot: AudioStream

var current_state: State = State.PATROL
var _hp: float = 100.0
var _is_alive: bool = true
var _flash_timer: float = 0.0
var _blind_timer: float = 0.0
var _spawn_transform: Transform3D
var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))

var _patrol_idx: int = 0
var _alert_timer: float = 0.0
var _last_known_player_pos: Vector3 = Vector3.ZERO
var _strafe_dir: float = 1.0
var _strafe_timer: float = 1.2
var _burst_shots_left: int = 0
var _fire_cooldown: float = 0.0
var _burst_pause: float = 0.85
var _grace_timer: float = 3.0

var _hit_flash_material: StandardMaterial3D
var _meshes: Array[MeshInstance3D] = []
var _anim_player: AnimationPlayer
var _anim_available: Dictionary = {}
var _current_anim: String = ""

var _sfx_pool: Array[AudioStreamPlayer3D] = []
var _sfx_pool_idx: int = 0

const HIT_FLASH_COLOR := Color(0.95, 0.14, 0.14)

@onready var model_root: Node3D = $Model
@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var body_hitbox: Hitbox = get_node_or_null("Model/Skeleton3D/BodyAttachment/BodyHitbox") as Hitbox
@onready var head_hitbox: Hitbox = get_node_or_null("Model/Skeleton3D/HeadAttachment/HeadHitbox") as Hitbox
@onready var body_hitbox_shape: CollisionShape3D = get_node_or_null("Model/Skeleton3D/BodyAttachment/BodyHitbox/CollisionShape3D") as CollisionShape3D
@onready var head_hitbox_shape: CollisionShape3D = get_node_or_null("Model/Skeleton3D/HeadAttachment/HeadHitbox/CollisionShape3D") as CollisionShape3D
@onready var physical_shape: CollisionShape3D = $CollisionShape3D
@onready var muzzle_flash: MeshInstance3D = get_node_or_null("MuzzleFlash") as MeshInstance3D
@onready var respawn_timer: Timer = $RespawnTimer


func _ready() -> void:
	add_to_group("bots")
	_spawn_transform = global_transform
	_hp = max_hp

	_init_hit_flash_material()
	_collect_meshes(model_root if model_root != null else self)
	_setup_animations()
	_init_sfx_pool()
	_setup_default_patrol()

	if nav_agent != null:
		nav_agent.path_desired_distance = 0.8
		nav_agent.target_desired_distance = 1.0
		nav_agent.max_speed = chase_speed

	if muzzle_flash != null:
		muzzle_flash.visible = false

	respawn_timer.one_shot = true
	respawn_timer.wait_time = respawn_time
	respawn_timer.timeout.connect(_on_respawn_timer_timeout)
	_grace_timer = round_start_grace
	_play_anim("idle")


func _exit_tree() -> void:
	for asp in _sfx_pool:
		if is_instance_valid(asp):
			asp.stop()
			asp.stream = null


func _physics_process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			_reset_materials()

	if not is_on_floor():
		velocity.y -= _gravity * 1.6 * delta

	if not _is_alive:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	if current_state == State.FLASHED:
		_blind_timer -= delta
		velocity.x = lerpf(velocity.x, 0.0, 8.0 * delta)
		velocity.z = lerpf(velocity.z, 0.0, 8.0 * delta)
		move_and_slide()
		_play_anim("idle")
		if _blind_timer <= 0.0:
			current_state = State.ALERT
			_alert_timer = 3.0
		return

	var player := _get_player()
	if _grace_timer > 0.0:
		_grace_timer = maxf(_grace_timer - delta, 0.0)
	if player != null and player.is_any_menu_open():
		velocity.x = lerpf(velocity.x, 0.0, 8.0 * delta)
		velocity.z = lerpf(velocity.z, 0.0, 8.0 * delta)
		move_and_slide()
		_play_anim("idle")
		return

	var can_see_player := _grace_timer <= 0.0 and _can_see_player(player)

	if can_see_player and player != null:
		if current_state != State.COMBAT:
			_burst_shots_left = 0
			_burst_pause = reaction_delay
		_last_known_player_pos = player.global_position
		_alert_timer = 5.0
		current_state = State.COMBAT
	elif current_state == State.COMBAT:
		current_state = State.ALERT
		_alert_timer = 4.5

	match current_state:
		State.PATROL:
			_process_patrol(delta)
		State.ALERT:
			_process_alert(delta)
		State.COMBAT:
			_process_combat(delta, player)

	move_and_slide()


func apply_damage(amount: float, is_headshot: bool, weapon: WeaponData = null, by_player: bool = true) -> int:
	if not _is_alive or amount <= 0.0:
		return 0

	var dealt: int = maxi(roundi(amount), 1)
	_hp = maxf(_hp - amount, 0.0)
	_trigger_hit_flash()
	_play_3d_sfx(sfx_hit_headshot if is_headshot else sfx_hit_body, 1.5 if is_headshot else -1.0)

	if _hp <= 0.0:
		_die(weapon, is_headshot, by_player)
	else:
		_play_anim("hit", true)
		var player := _get_player()
		if player != null and current_state == State.PATROL:
			_last_known_player_pos = player.global_position
			_alert_timer = 6.0
			current_state = State.ALERT

	return dealt


func apply_flash(duration: float) -> void:
	if not _is_alive:
		return
	_blind_timer = maxf(_blind_timer, duration)
	current_state = State.FLASHED
	_play_anim("hit", true)


func notify_sound_heard(sound_pos: Vector3, radius: float = 22.0) -> void:
	if not _is_alive or _grace_timer > 0.0 or current_state == State.COMBAT or current_state == State.FLASHED:
		return
	if global_position.distance_to(sound_pos) <= radius:
		_last_known_player_pos = sound_pos
		_alert_timer = 4.0
		current_state = State.ALERT


func respawn_for_round() -> void:
	respawn_timer.stop()
	global_transform = _spawn_transform
	velocity = Vector3.ZERO
	_hp = max_hp
	_is_alive = true
	_flash_timer = 0.0
	_blind_timer = 0.0
	_burst_shots_left = 0
	_burst_pause = reaction_delay
	_grace_timer = round_start_grace
	_patrol_idx = 0
	current_state = State.PATROL
	_reset_materials()
	_set_collisions_enabled(true)
	visible = true
	_play_anim("idle", true)


func _process_patrol(delta: float) -> void:
	if patrol_points.is_empty():
		velocity.x = 0.0
		velocity.z = 0.0
		_play_anim("idle")
		return

	_patrol_idx = _patrol_idx % patrol_points.size()
	var target := patrol_points[_patrol_idx]
	if Vector2(global_position.x - target.x, global_position.z - target.z).length() < 1.1:
		_patrol_idx = (_patrol_idx + 1) % patrol_points.size()
		target = patrol_points[_patrol_idx]

	_move_toward_target(target, patrol_speed, delta)
	_play_anim("walk")


func _process_alert(delta: float) -> void:
	_alert_timer -= delta
	var dist := Vector2(global_position.x - _last_known_player_pos.x, global_position.z - _last_known_player_pos.z).length()
	if dist > 1.2:
		_move_toward_target(_last_known_player_pos, chase_speed, delta)
		_play_anim("run")
	else:
		velocity.x = lerpf(velocity.x, 0.0, 10.0 * delta)
		velocity.z = lerpf(velocity.z, 0.0, 10.0 * delta)
		rotation.y += 1.4 * delta
		_play_anim("idle")

	if _alert_timer <= 0.0:
		current_state = State.PATROL


func _process_combat(delta: float, player: FPSController) -> void:
	if player == null or not player.is_alive():
		current_state = State.PATROL
		return

	_face_position(player.global_position, delta, 10.0)

	_strafe_timer -= delta
	if _strafe_timer <= 0.0:
		_strafe_dir = -_strafe_dir if randf() < 0.7 else 0.0
		if is_zero_approx(_strafe_dir):
			_strafe_dir = 1.0 if randf() < 0.5 else -1.0
		_strafe_timer = randf_range(0.7, 1.5)

	var dist := global_position.distance_to(player.global_position)
	var to_player := (player.global_position - global_position)
	to_player.y = 0.0
	var fwd := to_player.normalized() if to_player.length_squared() > 0.001 else Vector3.FORWARD
	var right := fwd.cross(Vector3.UP).normalized()

	var move_vec := right * _strafe_dir
	if dist > combat_preferred_range + 4.0:
		move_vec = (move_vec * 0.5 + fwd * 0.85).normalized()
	elif dist < 5.0:
		move_vec = (move_vec * 0.6 - fwd * 0.7).normalized()

	velocity.x = lerpf(velocity.x, move_vec.x * strafe_speed, 8.0 * delta)
	velocity.z = lerpf(velocity.z, move_vec.z * strafe_speed, 8.0 * delta)

	if _fire_cooldown > 0.0:
		_fire_cooldown -= delta

	if _burst_shots_left > 0:
		if _fire_cooldown <= 0.0:
			_fire_at_player(player)
			_burst_shots_left -= 1
			_fire_cooldown = 0.16
			if _burst_shots_left == 0:
				_burst_pause = randf_range(1.1, 1.8)
	else:
		_burst_pause -= delta
		if _burst_pause <= 0.0:
			_burst_shots_left = randi_range(2, 4)

	if _burst_shots_left > 0:
		_play_anim("shoot")
	elif _strafe_dir > 0.0:
		_play_anim("strafe_right")
	else:
		_play_anim("strafe_left")


func _move_toward_target(target_pos: Vector3, speed: float, delta: float) -> void:
	var next_pos := target_pos
	if nav_agent != null:
		nav_agent.target_position = target_pos
		if not nav_agent.is_navigation_finished():
			next_pos = nav_agent.get_next_path_position()

	var dir := next_pos - global_position
	dir.y = 0.0
	if dir.length_squared() > 0.001:
		dir = dir.normalized()
		velocity.x = lerpf(velocity.x, dir.x * speed, 8.0 * delta)
		velocity.z = lerpf(velocity.z, dir.z * speed, 8.0 * delta)
		_face_position(global_position + dir, delta, 8.0)
	else:
		velocity.x = lerpf(velocity.x, 0.0, 10.0 * delta)
		velocity.z = lerpf(velocity.z, 0.0, 10.0 * delta)


func _face_position(target_pos: Vector3, delta: float, turn_speed: float) -> void:
	var delta_pos := target_pos - global_position
	delta_pos.y = 0.0
	if delta_pos.length_squared() < 0.001:
		return
	# Mixamo characters face +Z.
	var target_yaw := atan2(delta_pos.x, delta_pos.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(turn_speed * delta, 0.0, 1.0))


func get_facing_forward() -> Vector3:
	return Vector3(global_transform.basis.z.x, 0.0, global_transform.basis.z.z).normalized()


func _fire_at_player(player: FPSController) -> void:
	_play_3d_sfx(sfx_shoot, -4.0)

	var muzzle_world := global_position + Vector3.UP * 1.42 + global_transform.basis.z * 0.45
	if muzzle_flash != null:
		muzzle_flash.global_position = muzzle_world
		muzzle_flash.visible = true
		get_tree().create_timer(0.04).timeout.connect(func() -> void:
			if is_instance_valid(muzzle_flash):
				muzzle_flash.visible = false
		)

	var target_eye := player.global_position + Vector3.UP * 1.25
	var dir := (target_eye - muzzle_world).normalized()
	dir = (dir + Vector3(
		randf_range(-bot_spread_rad, bot_spread_rad),
		randf_range(-bot_spread_rad * 0.7, bot_spread_rad * 0.7),
		randf_range(-bot_spread_rad, bot_spread_rad)
	)).normalized()

	var ray_end := muzzle_world + dir * 45.0
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(muzzle_world, ray_end, 1 | 2 | 64)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)

	var tracer_end := ray_end
	if not hit.is_empty():
		tracer_end = hit["position"] as Vector3
		var collider = hit["collider"]
		if collider == player:
			var is_hs := tracer_end.y > player.global_position.y + 1.45
			var dmg := burst_damage * (1.6 if is_hs else 1.0)
			player.take_damage(dmg, global_position, "AK-47", is_hs, 0.775, bot_display_name)

	var scene_root := get_tree().current_scene
	if scene_root == null:
		scene_root = get_parent()
	if scene_root != null:
		BulletTracer.spawn_tracer(scene_root, muzzle_world, tracer_end, Color(1.0, 0.55, 0.25, 0.85))


func _can_see_player(player: FPSController) -> bool:
	if player == null or not player.is_alive():
		return false
	var eye_origin := global_position + Vector3.UP * 1.55
	var target_eye := player.camera.global_position if player.camera != null else player.global_position + Vector3.UP * 1.5
	var to_player := target_eye - eye_origin
	var dist := to_player.length()
	if dist > sight_range or dist < 0.05:
		return false

	var bot_fwd := global_transform.basis.z.normalized() # +Z forward for Mixamo.
	var half_fov_cos := cos(deg_to_rad(sight_fov_deg * 0.5))
	if bot_fwd.dot(to_player.normalized()) < half_fov_cos and dist > 3.5:
		return false

	var space := get_world_3d().direct_space_state
	# Mask: Layer 1 (World) + Layer 7 (SmokeVolume)
	var query := PhysicsRayQueryParameters3D.create(eye_origin, target_eye, 1 | 64)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	return hit.is_empty()


func _setup_default_patrol() -> void:
	if not patrol_points.is_empty():
		return
	var p0 := global_position
	patrol_points = [
		p0,
		p0 + Vector3(-2.5, 0.0, 2.2),
		p0 + Vector3(2.5, 0.0, -2.0),
	]


func _init_hit_flash_material() -> void:
	_hit_flash_material = StandardMaterial3D.new()
	_hit_flash_material.albedo_color = HIT_FLASH_COLOR
	_hit_flash_material.emission_enabled = true
	_hit_flash_material.emission = HIT_FLASH_COLOR
	_hit_flash_material.emission_energy_multiplier = 0.9
	_hit_flash_material.roughness = 0.5


func _collect_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		_meshes.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child)


func _setup_animations() -> void:
	if model_root == null:
		return
	_anim_player = _find_animation_player(model_root)
	if _anim_player == null:
		_anim_player = AnimationPlayer.new()
		_anim_player.name = "AnimationPlayer"
		model_root.add_child(_anim_player)

	var lib := AnimationLibrary.new()
	var map := {
		"idle": [anim_idle_scene, Animation.LOOP_LINEAR, true],
		"walk": [anim_walk_scene, Animation.LOOP_LINEAR, true],
		"run": [anim_run_scene, Animation.LOOP_LINEAR, true],
		"strafe_left": [anim_strafe_left_scene, Animation.LOOP_LINEAR, true],
		"strafe_right": [anim_strafe_right_scene, Animation.LOOP_LINEAR, true],
		"shoot": [anim_shoot_scene, Animation.LOOP_LINEAR, true],
		"hit": [anim_hit_scene, Animation.LOOP_NONE, false],
		"death": [anim_death_scene, Animation.LOOP_NONE, false],
	}
	for key in map.keys():
		var cfg: Array = map[key]
		var anim := _extract_mixamo_anim(cfg[0] as PackedScene, cfg[1] as Animation.LoopMode, cfg[2] as bool)
		if anim != null:
			lib.add_animation(key, anim)
			_anim_available[key] = true

	if _anim_player.has_animation_library("bot"):
		_anim_player.remove_animation_library("bot")
	_anim_player.add_animation_library("bot", lib)

	if not _anim_player.animation_finished.is_connected(_on_animation_finished):
		_anim_player.animation_finished.connect(_on_animation_finished)


func _extract_mixamo_anim(anim_scene: PackedScene, loop_mode: Animation.LoopMode, strip_xz_root: bool) -> Animation:
	if anim_scene == null:
		return null
	var inst := anim_scene.instantiate()
	var src_ap := _find_animation_player(inst)
	var picked: Animation = null
	if src_ap != null:
		if src_ap.has_animation("mixamo_com"):
			picked = src_ap.get_animation("mixamo_com")
		else:
			for anim_name in src_ap.get_animation_list():
				if anim_name != "Take 001":
					picked = src_ap.get_animation(anim_name)
					break
			if picked == null and not src_ap.get_animation_list().is_empty():
				picked = src_ap.get_animation(src_ap.get_animation_list()[0])

	var cloned: Animation = picked.duplicate() as Animation if picked != null else null
	if cloned != null:
		cloned.loop_mode = loop_mode
		if strip_xz_root:
			_strip_hips_xz(cloned)
	inst.free()
	return cloned


func _strip_hips_xz(anim: Animation) -> void:
	for t in range(anim.get_track_count()):
		if anim.track_get_type(t) == Animation.TYPE_POSITION_3D and str(anim.track_get_path(t)).ends_with("mixamorig_Hips"):
			var key_cnt := anim.track_get_key_count(t)
			if key_cnt <= 0:
				continue
			var first_pos: Vector3 = anim.track_get_key_value(t, 0)
			for k in range(key_cnt):
				var v: Vector3 = anim.track_get_key_value(t, k)
				anim.track_set_key_value(t, k, Vector3(first_pos.x, v.y, first_pos.z))


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _play_anim(key: String, force: bool = false) -> void:
	if _anim_player == null or not _anim_available.get(key, false):
		return
	if not force and _current_anim == "hit" and _anim_player.is_playing():
		return
	if not force and _current_anim == key and _anim_player.is_playing():
		return

	_current_anim = key
	match key:
		"hit":
			_anim_player.stop()
			_anim_player.speed_scale = 1.25
			_anim_player.play("bot/hit", 0.05)
		"death":
			_anim_player.stop()
			_anim_player.speed_scale = 1.75
			_anim_player.play("bot/death", 0.08)
		_:
			_anim_player.speed_scale = 1.0
			_anim_player.play("bot/" + key, 0.16)


func _on_animation_finished(anim_name: StringName) -> void:
	if _is_alive and String(anim_name) == "bot/hit":
		_current_anim = ""
		_play_anim("idle", true)


func _trigger_hit_flash() -> void:
	_flash_timer = flash_duration
	for mi in _meshes:
		if is_instance_valid(mi):
			mi.material_override = _hit_flash_material


func _reset_materials() -> void:
	for mi in _meshes:
		if is_instance_valid(mi):
			mi.material_override = null


func _die(weapon: WeaponData, is_headshot: bool, by_player: bool) -> void:
	_is_alive = false
	current_state = State.DEAD
	_set_collisions_enabled(false)
	_play_anim("death", true)

	var gm := get_tree().get_first_node_in_group("game_manager") as GameManager
	if gm != null:
		gm.report_bot_killed(self, weapon, is_headshot, by_player)
	else:
		# Fallback standalone respawn when running without GameManager.
		respawn_timer.start(respawn_time)


func _on_respawn_timer_timeout() -> void:
	respawn_for_round()


func _set_collisions_enabled(enabled: bool) -> void:
	if body_hitbox != null:
		body_hitbox.set_deferred("monitoring", enabled)
		body_hitbox.set_deferred("monitorable", enabled)
	if head_hitbox != null:
		head_hitbox.set_deferred("monitoring", enabled)
		head_hitbox.set_deferred("monitorable", enabled)
	if body_hitbox_shape != null:
		body_hitbox_shape.set_deferred("disabled", not enabled)
	if head_hitbox_shape != null:
		head_hitbox_shape.set_deferred("disabled", not enabled)
	if physical_shape != null:
		physical_shape.set_deferred("disabled", not enabled)


func _init_sfx_pool() -> void:
	for i in range(4):
		var asp := AudioStreamPlayer3D.new()
		asp.name = "BotSFX_%d" % i
		asp.position = Vector3(0.0, 1.4, 0.0)
		asp.unit_size = 8.0
		asp.max_db = 4.0
		asp.attenuation_filter_cutoff_hz = 20500.0
		add_child(asp)
		_sfx_pool.append(asp)


func _play_3d_sfx(stream: AudioStream, db: float = 0.0) -> void:
	if stream == null or _sfx_pool.is_empty():
		return
	var chosen: AudioStreamPlayer3D = null
	for asp in _sfx_pool:
		if not asp.playing:
			chosen = asp
			break
	if chosen == null:
		chosen = _sfx_pool[_sfx_pool_idx]
		_sfx_pool_idx = (_sfx_pool_idx + 1) % _sfx_pool.size()
	chosen.stream = stream
	chosen.pitch_scale = randf_range(0.95, 1.05)
	chosen.volume_db = db
	chosen.play()


func _get_player() -> FPSController:
	var nodes := get_tree().get_nodes_in_group("player")
	if nodes.is_empty():
		return null
	return nodes[0] as FPSController
