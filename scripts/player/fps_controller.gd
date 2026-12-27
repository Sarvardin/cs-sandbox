class_name FPSController
extends CharacterBody3D
## Source / CS2-style first-person controller with ground friction, counter-strafing,
## air-strafing, crouch-jump tucking, slow walk, camera shake/FOV zoom, damage/death, and UI toggles.

signal health_changed(current_hp: int, max_hp: int)

@export var max_hp: int = 100
@export var mouse_sensitivity: float = 0.0022
@export var default_fov: float = 85.0

@export_group("Movement")
@export var max_speed: float = 6.5
@export var walk_speed: float = 3.4
@export var crouch_speed: float = 2.4
@export var ground_accel: float = 10.0
@export var air_accel: float = 14.0
@export var air_speed_cap: float = 1.1
@export var friction: float = 5.5
@export var stop_speed: float = 2.2
@export var jump_velocity: float = 5.6
@export var gravity_multiplier: float = 1.6

@export_group("Crouch")
@export var stand_height: float = 1.8
@export var crouch_height: float = 1.2
@export var stand_eye_height: float = 1.6
@export var crouch_eye_height: float = 1.0
@export var crouch_lerp_speed: float = 14.0

@export_group("Audio")
@export var sfx_footstep: AudioStream
@export var footstep_interval: float = 1.9

var current_hp: int = 100
var _is_alive: bool = true
var _pitch: float = 0.0
var _current_height: float = 1.8
var _is_crouched: bool = false
var _speed_multiplier: float = 1.0
var _sensitivity_multiplier: float = 1.0
var _target_fov: float = 85.0
var _shake_trauma: float = 0.0
var _recoil_pitch: float = 0.0
var _recoil_yaw: float = 0.0
var _punch_pitch: float = 0.0
var _punch_yaw: float = 0.0

var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
var _capsule: CapsuleShape3D
var _step_distance: float = 0.0
var _was_on_floor: bool = true
var _footstep_pool: Array[AudioStreamPlayer] = []
var _footstep_pool_idx: int = 0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var economy: EconomyManager = get_node_or_null("EconomyManager") as EconomyManager
@onready var hud: HUD = get_node_or_null("HUD") as HUD
@onready var buy_menu: BuyMenu = get_node_or_null("BuyMenu") as BuyMenu
@onready var skin_menu: SkinMenu = get_node_or_null("SkinMenu") as SkinMenu
@onready var scoreboard: Scoreboard = get_node_or_null("Scoreboard") as Scoreboard
@onready var pause_menu: PauseMenu = get_node_or_null("PauseMenu") as PauseMenu
@onready var weapon_manager: WeaponManager = get_node_or_null("WeaponManager") as WeaponManager


func _ready() -> void:
	add_to_group("player")
	current_hp = max_hp
	_target_fov = default_fov
	_current_height = stand_height

	if collision_shape != null and collision_shape.shape is CapsuleShape3D:
		_capsule = collision_shape.shape.duplicate() as CapsuleShape3D
		collision_shape.shape = _capsule
		_capsule.height = _current_height
		collision_shape.position.y = _current_height * 0.5

	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.2

	_init_footstep_pool()
	_wire_menus_and_economy()

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	health_changed.emit(current_hp, max_hp)


func _exit_tree() -> void:
	for asp in _footstep_pool:
		if is_instance_valid(asp):
			asp.stop()
			asp.stream = null


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_help") and hud != null and not is_any_menu_open():
		hud.toggle_controls_help()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("buy_menu") and buy_menu != null:
		if pause_menu != null and pause_menu.is_open():
			pause_menu.close_menu()
		if skin_menu != null and skin_menu.is_open():
			skin_menu.close_menu()
		var wname := weapon_manager.get_current_weapon_name() if weapon_manager != null else ""
		buy_menu.toggle_tab(0, wname)
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("skin_menu"):
		if pause_menu != null and pause_menu.is_open():
			pause_menu.close_menu()
		var wname := weapon_manager.get_current_weapon_name() if weapon_manager != null else ""
		if buy_menu != null:
			buy_menu.toggle_tab(1, wname)
		elif skin_menu != null:
			skin_menu.toggle_menu(wname)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if buy_menu != null and buy_menu.is_open():
			buy_menu.close_menu()
		elif skin_menu != null and skin_menu.is_open():
			skin_menu.close_menu()
		elif pause_menu != null:
			pause_menu.toggle_menu()
		elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
		return

	if is_any_menu_open():
		return

	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		return

	if not _is_alive:
		return

	if event is InputEventMouseMotion:
		var sens := mouse_sensitivity * _sensitivity_multiplier
		rotate_y(-event.relative.x * sens)
		_pitch = clampf(_pitch - event.relative.y * sens, deg_to_rad(-89.0), deg_to_rad(89.0))
		if head != null:
			head.rotation.x = _pitch


func _process(delta: float) -> void:
	if scoreboard != null:
		var show_tab := Input.is_action_pressed("scoreboard") and not is_any_menu_open()
		scoreboard.visible = show_tab
		if show_tab:
			var gm := get_tree().get_first_node_in_group("game_manager") as GameManager
			if gm != null:
				scoreboard.update_rows(gm.get_scoreboard_rows())

	if camera != null:
		camera.fov = lerpf(camera.fov, _target_fov, clampf(18.0 * delta, 0.0, 1.0))

	if _shake_trauma > 0.0:
		_shake_trauma = maxf(_shake_trauma - 1.8 * delta, 0.0)
	_punch_pitch = lerpf(_punch_pitch, 0.0, clampf(15.0 * delta, 0.0, 1.0))
	_punch_yaw = lerpf(_punch_yaw, 0.0, clampf(15.0 * delta, 0.0, 1.0))
	_apply_camera_orientation()


func _physics_process(delta: float) -> void:
	_update_crouch(delta)

	if not is_on_floor():
		velocity.y -= _gravity * gravity_multiplier * delta

	var can_control := _is_alive and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not is_any_menu_open()

	if is_on_floor() and can_control and Input.is_action_just_pressed("jump"):
		velocity.y = jump_velocity

	var input_dir := Vector2.ZERO
	if can_control:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	var wish_dir := (global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	var target_speed: float = max_speed * _speed_multiplier
	if _is_crouched:
		target_speed = crouch_speed * _speed_multiplier
	elif can_control and Input.is_action_pressed("walk"):
		target_speed = walk_speed * _speed_multiplier

	if is_on_floor():
		_apply_friction(delta)
		if wish_dir.length_squared() > 0.0001:
			_accelerate(wish_dir, target_speed, ground_accel, delta)
	else:
		if wish_dir.length_squared() > 0.0001:
			_accelerate(wish_dir, minf(target_speed, air_speed_cap), air_accel, delta)

	var pre_move_vy: float = velocity.y
	move_and_slide()
	_update_footsteps_and_landing(delta, pre_move_vy)


func is_any_menu_open() -> bool:
	var buy_open := buy_menu != null and buy_menu.is_open()
	var skin_open := skin_menu != null and skin_menu.is_open()
	var pause_open := pause_menu != null and pause_menu.is_open()
	return buy_open or skin_open or pause_open


func is_alive() -> bool:
	return _is_alive


func get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func get_lateral_speed_ratio() -> float:
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	var right := global_transform.basis.x.normalized()
	return horiz.dot(right) / maxf(get_effective_max_speed(), 0.1)


func set_speed_multiplier(mult: float) -> void:
	_speed_multiplier = clampf(mult, 0.4, 2.0)


func get_effective_max_speed() -> float:
	return max_speed * _speed_multiplier


func is_crouching() -> bool:
	return _is_crouched


func is_walking() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed("walk")


func is_grounded() -> bool:
	return is_on_floor()


func set_camera_recoil(pitch_rad: float, yaw_rad: float) -> void:
	_recoil_pitch = pitch_rad
	_recoil_yaw = yaw_rad
	_apply_camera_orientation()


func set_target_fov(fov_deg: float, sens_scale: float = 1.0) -> void:
	_target_fov = fov_deg
	_sensitivity_multiplier = sens_scale


func add_camera_shake(trauma: float) -> void:
	_shake_trauma = clampf(_shake_trauma + trauma, 0.0, 1.0)


func add_camera_punch(pitch_deg: float, yaw_deg: float) -> void:
	_punch_pitch = clampf(_punch_pitch + deg_to_rad(pitch_deg), -0.22, 0.22)
	_punch_yaw = clampf(_punch_yaw + deg_to_rad(yaw_deg), -0.22, 0.22)


func take_damage(raw_damage: float, attacker_pos: Vector3, weapon_name: String = "Enemy", is_headshot: bool = false, armor_penetration: float = 0.72, attacker_name: String = "Bot") -> void:
	if not _is_alive or raw_damage <= 0.0:
		return

	var final_dmg := roundi(raw_damage)
	if economy != null:
		final_dmg = economy.mitigate_damage(raw_damage, is_headshot, armor_penetration)

	current_hp = maxi(current_hp - final_dmg, 0)
	health_changed.emit(current_hp, max_hp)
	add_camera_shake(clampf(float(final_dmg) / 70.0, 0.12, 0.45))

	if hud != null:
		var local_dir := global_transform.basis.inverse() * (attacker_pos - global_position)
		var angle := atan2(local_dir.x, -local_dir.z)
		hud.show_damage_direction(angle)

	if current_hp <= 0:
		_die(attacker_name, weapon_name, is_headshot)


func respawn_at(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_is_alive = true
	current_hp = max_hp
	_shake_trauma = 0.0
	_recoil_pitch = 0.0
	_recoil_yaw = 0.0
	_punch_pitch = 0.0
	_punch_yaw = 0.0
	_target_fov = default_fov
	_sensitivity_multiplier = 1.0
	health_changed.emit(current_hp, max_hp)
	if weapon_manager != null:
		weapon_manager.reset_scope()


func _die(attacker_name: String, weapon_name: String, is_headshot: bool) -> void:
	_is_alive = false
	if weapon_manager != null:
		weapon_manager.reset_scope()
	var gm := get_tree().get_first_node_in_group("game_manager") as GameManager
	if gm != null:
		gm.report_player_killed(attacker_name, weapon_name, is_headshot)
	else:
		get_tree().create_timer(3.0).timeout.connect(func() -> void:
			if is_instance_valid(self):
				respawn_at(Vector3(0.0, 0.05, 10.0))
		)


func _apply_camera_orientation() -> void:
	if camera == null:
		return
	var shake_amt := _shake_trauma * _shake_trauma * 0.045
	var sx := randf_range(-shake_amt, shake_amt)
	var sy := randf_range(-shake_amt, shake_amt)
	var sz := randf_range(-shake_amt, shake_amt) * 1.4
	camera.rotation = Vector3(_recoil_pitch + _punch_pitch + sx, _recoil_yaw + _punch_yaw + sy, sz)


func _wire_menus_and_economy() -> void:
	if economy != null and hud != null:
		if not economy.money_changed.is_connected(hud.update_money):
			economy.money_changed.connect(hud.update_money)
		if not economy.money_rewarded.is_connected(hud.show_money_reward):
			economy.money_rewarded.connect(hud.show_money_reward)
		if not economy.armor_changed.is_connected(hud.update_armor):
			economy.armor_changed.connect(hud.update_armor)
		hud.update_money(economy.money)
		hud.update_armor(economy.armor, economy.has_helmet)

	if buy_menu != null:
		buy_menu.setup(economy)
		if weapon_manager != null:
			if not buy_menu.weapon_purchased.is_connected(weapon_manager.give_or_replace_weapon):
				buy_menu.weapon_purchased.connect(weapon_manager.give_or_replace_weapon)
			if not buy_menu.grenade_purchased.is_connected(weapon_manager.add_grenade):
				buy_menu.grenade_purchased.connect(weapon_manager.add_grenade)
			if not buy_menu.skin_selected.is_connected(weapon_manager.apply_skin_to_current):
				buy_menu.skin_selected.connect(weapon_manager.apply_skin_to_current)

	if skin_menu != null and weapon_manager != null:
		if not skin_menu.skin_selected.is_connected(weapon_manager.apply_skin_to_current):
			skin_menu.skin_selected.connect(weapon_manager.apply_skin_to_current)

	if pause_menu != null:
		pause_menu.set_initial_sensitivity(mouse_sensitivity)
		if not pause_menu.sensitivity_changed.is_connected(_on_pause_sensitivity_changed):
			pause_menu.sensitivity_changed.connect(_on_pause_sensitivity_changed)
		if not pause_menu.crosshair_style_changed.is_connected(_on_pause_crosshair_changed):
			pause_menu.crosshair_style_changed.connect(_on_pause_crosshair_changed)
		if not pause_menu.restart_round_requested.is_connected(_on_pause_restart_requested):
			pause_menu.restart_round_requested.connect(_on_pause_restart_requested)


func _on_pause_sensitivity_changed(new_sens: float) -> void:
	mouse_sensitivity = clampf(new_sens, 0.0004, 0.01)


func _on_pause_crosshair_changed(length_px: float, color: Color) -> void:
	if hud != null:
		hud.set_crosshair_style(length_px, color)


func _on_pause_restart_requested() -> void:
	var gm := get_tree().get_first_node_in_group("game_manager") as GameManager
	if gm != null:
		gm.restart_round_now()


func _update_crouch(delta: float) -> void:
	var wants_crouch: bool = _is_alive and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not is_any_menu_open() and Input.is_action_pressed("crouch")

	if wants_crouch:
		_is_crouched = true
	elif _is_crouched and _can_stand_up():
		_is_crouched = false

	var target_height: float = crouch_height if _is_crouched else stand_height
	var previous_height: float = _current_height
	_current_height = lerpf(_current_height, target_height, clampf(crouch_lerp_speed * delta, 0.0, 1.0))

	if absf(_current_height - target_height) < 0.002:
		_current_height = target_height

	var height_delta: float = _current_height - previous_height
	if not is_on_floor() and absf(height_delta) > 0.0001:
		if height_delta < 0.0:
			global_position.y -= height_delta
		elif not test_move(global_transform, Vector3.DOWN * height_delta):
			global_position.y -= height_delta

	if _capsule != null:
		_capsule.height = _current_height
	if collision_shape != null:
		collision_shape.position.y = _current_height * 0.5

	if head != null:
		var target_eye: float = crouch_eye_height if _is_crouched else stand_eye_height
		head.position.y = lerpf(head.position.y, target_eye, clampf(crouch_lerp_speed * delta, 0.0, 1.0))


func _can_stand_up() -> bool:
	var extra_height: float = stand_height - _current_height
	if extra_height <= 0.005:
		return true
	return not test_move(global_transform, Vector3.UP * extra_height)


func _apply_friction(delta: float) -> void:
	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	var speed: float = horiz_vel.length()
	if speed < 0.001:
		velocity.x = 0.0
		velocity.z = 0.0
		return

	var control: float = maxf(speed, stop_speed)
	var drop: float = control * friction * delta
	var new_speed: float = maxf(speed - drop, 0.0)
	if new_speed != speed:
		var scale_factor: float = new_speed / speed
		velocity.x *= scale_factor
		velocity.z *= scale_factor


func _accelerate(wish_dir: Vector3, wish_speed: float, accel: float, delta: float) -> void:
	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	var current_speed: float = horiz_vel.dot(wish_dir)
	var add_speed: float = wish_speed - current_speed
	if add_speed <= 0.0:
		return

	var accel_speed: float = minf(accel * wish_speed * delta, add_speed)
	velocity.x += accel_speed * wish_dir.x
	velocity.z += accel_speed * wish_dir.z


func _init_footstep_pool() -> void:
	for i in range(3):
		var asp := AudioStreamPlayer.new()
		asp.name = "FootstepSFX_%d" % i
		add_child(asp)
		_footstep_pool.append(asp)


func _update_footsteps_and_landing(delta: float, pre_move_vy: float) -> void:
	var grounded_now: bool = is_on_floor()
	var silent: bool = is_walking() or _is_crouched

	if not _was_on_floor and grounded_now and pre_move_vy < -3.2:
		if weapon_manager != null and weapon_manager.animator != null:
			weapon_manager.animator.add_landing_dip(clampf(absf(pre_move_vy) / 7.5, 0.4, 1.5))
		if not silent:
			_play_footstep(-2.0)
			_alert_bots_of_sound(16.0)
		_step_distance = 0.0
	elif grounded_now and not silent and _is_alive:
		var horiz_speed: float = get_horizontal_speed()
		if horiz_speed > 1.2:
			_step_distance += horiz_speed * delta
			if _step_distance >= footstep_interval:
				_step_distance = 0.0
				_play_footstep(-4.0)
				_alert_bots_of_sound(13.0)
		else:
			_step_distance = footstep_interval * 0.65
	else:
		_step_distance = 0.0

	_was_on_floor = grounded_now


func _alert_bots_of_sound(radius: float) -> void:
	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is TargetBot:
			(bot as TargetBot).notify_sound_heard(global_position, radius)


func _play_footstep(volume_db: float = -4.0) -> void:
	if sfx_footstep == null or _footstep_pool.is_empty():
		return

	var chosen: AudioStreamPlayer = null
	for asp in _footstep_pool:
		if not asp.playing:
			chosen = asp
			break
	if chosen == null:
		chosen = _footstep_pool[_footstep_pool_idx]
		_footstep_pool_idx = (_footstep_pool_idx + 1) % _footstep_pool.size()

	chosen.stream = sfx_footstep
	chosen.pitch_scale = randf_range(0.9, 1.1)
	chosen.volume_db = volume_db
	chosen.play()
