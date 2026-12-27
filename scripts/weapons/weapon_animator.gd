class_name WeaponAnimator
extends Node
## Multi-layered spring-damper first-person weapon animator:
## mouse sway, figure-8 walk bobbing, alive idle breathing, strafe & sprint tilt,
## spring recoil kick, muzzle flash + light, multi-stage reload, inspect (F),
## CS2 knife draw/combo/stab/inspect, and grenade windup/throw.

signal reload_stage_mag_out
signal reload_stage_mag_in
signal reload_stage_bolt
signal camera_punch_requested(pitch_deg: float, yaw_deg: float)

@export var viewmodel_pivot: Node3D
@export var muzzle_flash: MeshInstance3D
@export var muzzle_light: OmniLight3D

@export_group("Weapon Sway & Strafe Tilt")
@export var sway_pos_amount: float = 0.00018
@export var sway_rot_amount_deg: float = 0.13
@export var sway_max_pos: float = 0.032
@export var sway_max_rot_deg: float = 6.5
@export var sway_smooth: float = 12.0
@export var strafe_tilt_deg: float = 3.4

@export_group("Walk Bobbing & Breathing")
@export var bob_frequency: float = 9.8
@export var bob_amp_x: float = 0.015
@export var bob_amp_y: float = 0.013
@export var bob_rot_z_deg: float = 1.5

@export_group("Spring-Damper Recoil")
@export var spring_stiffness: float = 280.0
@export var spring_damping: float = 22.0
@export var muzzle_flash_duration: float = 0.035

var _base_pos: Vector3 = Vector3.ZERO
var _base_rot: Vector3 = Vector3.ZERO

var _mouse_delta: Vector2 = Vector2.ZERO
var _sway_pos: Vector3 = Vector3.ZERO
var _sway_rot_deg: Vector3 = Vector3.ZERO
var _strafe_roll_deg: float = 0.0
var _sprint_pos: Vector3 = Vector3.ZERO
var _sprint_rot_deg: Vector3 = Vector3.ZERO

var _idle_time: float = 0.0
var _bob_time: float = 0.0
var _bob_pos: Vector3 = Vector3.ZERO
var _bob_rot_deg: Vector3 = Vector3.ZERO

var _spring_pos: Vector3 = Vector3.ZERO
var _spring_pos_vel: Vector3 = Vector3.ZERO
var _spring_rot_deg: Vector3 = Vector3.ZERO
var _spring_rot_vel: Vector3 = Vector3.ZERO

var _anim_pos_offset: Vector3 = Vector3.ZERO
var _anim_rot_offset_deg: Vector3 = Vector3.ZERO

var _mag_node: Node3D
var _mag_base_pos: Vector3 = Vector3.ZERO

var _active_tween: Tween
var _is_reloading: bool = false
var _is_inspecting: bool = false
var _is_scoped_hidden: bool = false
var _is_melee_active: bool = false
var _muzzle_timer: float = 0.0

var _move_speed_ratio: float = 0.0
var _lateral_ratio: float = 0.0
var _is_grounded: bool = true
var _is_walking: bool = false


func _ready() -> void:
	if viewmodel_pivot != null:
		_base_pos = viewmodel_pivot.position
		_base_rot = viewmodel_pivot.rotation
	set_muzzle_visible(false)


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event is InputEventMouseMotion:
		_mouse_delta += (event as InputEventMouseMotion).relative


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	_idle_time += dt
	_update_muzzle_flash(dt)
	_update_sway_and_strafe(dt)
	_update_walk_bob(dt)
	_update_sprint_tilt(dt)
	_update_spring_damper(dt)
	_update_idle_anim_recovery(dt)
	_apply_final_transform()


func setup(pivot: Node3D, flash: MeshInstance3D, light: OmniLight3D) -> void:
	viewmodel_pivot = pivot
	muzzle_flash = flash
	muzzle_light = light
	if viewmodel_pivot != null:
		_base_pos = viewmodel_pivot.position
		_base_rot = viewmodel_pivot.rotation
	set_muzzle_visible(false)


func set_melee_active(enabled: bool) -> void:
	_is_melee_active = enabled


func set_mag_node(mag: Node3D) -> void:
	_mag_node = mag
	if is_instance_valid(_mag_node):
		_mag_base_pos = _mag_node.position
	else:
		_mag_base_pos = Vector3.ZERO


func set_muzzle_position(local_pos: Vector3) -> void:
	if muzzle_flash != null:
		muzzle_flash.position = local_pos
	if muzzle_light != null:
		muzzle_light.position = local_pos


func set_scoped_hidden(hidden: bool) -> void:
	_is_scoped_hidden = hidden
	if viewmodel_pivot != null:
		viewmodel_pivot.visible = not hidden


func update_movement(horiz_speed: float, max_speed: float, grounded: bool, walking: bool, lateral_ratio: float = 0.0) -> void:
	_move_speed_ratio = clampf(horiz_speed / maxf(max_speed, 0.1), 0.0, 1.25)
	_lateral_ratio = clampf(lateral_ratio, -1.2, 1.2)
	_is_grounded = grounded
	_is_walking = walking


func add_landing_dip(strength: float = 1.0) -> void:
	_spring_pos_vel.y -= 0.48 * clampf(strength, 0.2, 2.0)
	_spring_rot_vel.x -= 16.0 * clampf(strength, 0.2, 2.0)


func play_shoot(is_pistol: bool, kick_scale: float = 1.0) -> void:
	interrupt_inspect()

	var kick_z: float = (0.045 if is_pistol else 0.068) * kick_scale
	var kick_y: float = (0.010 if is_pistol else 0.014) * kick_scale
	var pitch_deg: float = (7.2 if is_pistol else 5.5) * kick_scale
	var roll_deg: float = randf_range(-3.6, 3.6) * kick_scale
	var yaw_deg: float = randf_range(-1.2, 1.2) * kick_scale

	_spring_pos += Vector3(0.0, kick_y, kick_z)
	_spring_pos.z = minf(_spring_pos.z, 0.16)
	_spring_pos_vel += Vector3(0.0, kick_y * 6.0, kick_z * 14.0)
	_spring_rot_deg += Vector3(pitch_deg, yaw_deg, roll_deg)
	_spring_rot_deg.x = minf(_spring_rot_deg.x, 22.0)
	_spring_rot_vel += Vector3(pitch_deg * 10.0, yaw_deg * 8.0, roll_deg * 10.0)

	if not _is_scoped_hidden:
		if muzzle_flash != null:
			muzzle_flash.rotation.z = randf() * TAU
			muzzle_flash.scale = Vector3.ONE * randf_range(0.85, 1.25)
		set_muzzle_visible(true)
		_muzzle_timer = muzzle_flash_duration


func play_knife_equip() -> void:
	cancel_animations()
	set_muzzle_visible(false)
	_anim_pos_offset = Vector3(0.14, -0.34, 0.16)
	_anim_rot_offset_deg = Vector3(-38.0, 36.0, -360.0)

	_active_tween = create_tween()
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, 0.42).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)
	_spring_rot_vel.z += 45.0


func play_knife_slash(combo_step: int) -> void:
	cancel_animations()
	set_muzzle_visible(false)

	_active_tween = create_tween()
	if combo_step % 2 == 0:
		# 1st slash: snappy diagonal right-to-left sweep with wrist twist.
		camera_punch_requested.emit(-1.2, -1.6)
		_active_tween.set_parallel(true)
		_active_tween.tween_property(self, "_anim_pos_offset", Vector3(-0.22, -0.06, -0.22), 0.085).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(-24.0, 56.0, 62.0), 0.085).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_active_tween.set_parallel(false)

		_active_tween.set_parallel(true)
		_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, 0.19).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, 0.19).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_active_tween.set_parallel(false)
	else:
		# 2nd slash: reverse backhand sweep left-to-right.
		camera_punch_requested.emit(0.9, 1.8)
		_anim_pos_offset = Vector3(-0.14, -0.03, -0.10)
		_anim_rot_offset_deg = Vector3(-16.0, 32.0, 36.0)
		_active_tween.set_parallel(true)
		_active_tween.tween_property(self, "_anim_pos_offset", Vector3(0.14, 0.05, -0.21), 0.085).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(-14.0, -48.0, -56.0), 0.085).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		_active_tween.set_parallel(false)

		_active_tween.set_parallel(true)
		_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, 0.20).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, 0.20).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_active_tween.set_parallel(false)


func play_knife_stab() -> void:
	cancel_animations()
	set_muzzle_visible(false)

	_active_tween = create_tween()
	# Stage 1: short coil back.
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(0.07, 0.02, 0.13), 0.09).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(16.0, -14.0, -12.0), 0.09).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)

	# Stage 2: explosive forward lunge with blade rotation.
	_active_tween.tween_callback(func() -> void:
		camera_punch_requested.emit(2.4, -0.8)
		_spring_pos_vel.z -= 1.2
	)
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(-0.10, -0.01, -0.34), 0.10).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(-28.0, 14.0, 86.0), 0.10).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)

	# Stage 3: smooth recovery.
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)


func play_knife_inspect() -> void:
	if _is_reloading:
		return
	if _is_inspecting:
		interrupt_inspect()
		return

	cancel_animations()
	_is_inspecting = true

	_active_tween = create_tween()
	# Lift and turn one face of the blade toward camera.
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(-0.15, 0.06, -0.08), 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(18.0, -48.0, -28.0), 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)

	_active_tween.tween_interval(0.35)

	# Flip the blade over to inspect the opposite edge.
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(-0.13, 0.07, -0.07), 0.48).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(14.0, -22.0, 158.0), 0.48).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)

	_active_tween.tween_interval(1.0)

	# Return cleanly to combat grip.
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_active_tween.set_parallel(false)
	_active_tween.tween_callback(func() -> void: _is_inspecting = false)


func play_melee_slash(is_heavy: bool = false) -> void:
	if is_heavy:
		play_knife_stab()
	else:
		play_knife_slash(0)


func play_grenade_pull() -> void:
	cancel_animations()
	set_muzzle_visible(false)
	_active_tween = create_tween()
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(0.08, -0.04, 0.11), 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(22.0, -14.0, -18.0), 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)


func play_grenade_throw() -> void:
	cancel_animations()
	set_muzzle_visible(false)
	_active_tween = create_tween()
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(-0.08, 0.04, -0.24), 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(-34.0, 12.0, 14.0), 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)

	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)


func play_equip() -> void:
	if _is_melee_active:
		play_knife_equip()
		return
	cancel_animations()
	_anim_pos_offset = Vector3(0.02, -0.26, 0.08)
	_anim_rot_offset_deg = Vector3(-28.0, 14.0, -16.0)

	_active_tween = create_tween()
	_active_tween.set_parallel(true)
	_active_tween.set_trans(Tween.TRANS_CUBIC)
	_active_tween.set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, 0.28)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, 0.28)


func play_reload(reload_time: float, use_skeletal_reload: bool = false) -> void:
	cancel_animations()
	_is_reloading = true

	var t1: float = reload_time * 0.22
	var t2_out: float = reload_time * 0.22
	var t2_pause: float = reload_time * 0.08
	var t2_in: float = reload_time * 0.18
	var t3_rack: float = reload_time * 0.14
	var t3_return: float = reload_time * 0.16

	_active_tween = create_tween()

	if use_skeletal_reload:
		_active_tween.tween_interval(t1)
		_active_tween.tween_callback(func() -> void: reload_stage_mag_out.emit())
		_active_tween.tween_interval(t2_out + t2_pause + t2_in)
		_active_tween.tween_callback(func() -> void: reload_stage_mag_in.emit())
		_active_tween.tween_interval(t3_rack)
		_active_tween.tween_callback(func() -> void: reload_stage_bolt.emit())
		_active_tween.tween_interval(t3_return)
		_active_tween.tween_callback(func() -> void: _is_reloading = false)
		return

	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(0.04, -0.13, 0.03), t1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(-16.0, 14.0, 32.0), t1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)

	_active_tween.tween_callback(func() -> void: reload_stage_mag_out.emit())
	if is_instance_valid(_mag_node):
		_active_tween.tween_property(_mag_node, "position", _mag_base_pos + Vector3(0.0, -0.22, 0.0), t2_out).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_active_tween.tween_interval(t2_pause)
		_active_tween.tween_property(_mag_node, "position", _mag_base_pos, t2_in).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_active_tween.tween_callback(func() -> void:
			reload_stage_mag_in.emit()
			_spring_pos_vel.y += 0.25
			_spring_rot_vel.x += 22.0
		)
	else:
		_active_tween.tween_property(self, "_anim_pos_offset", Vector3(0.05, -0.18, 0.04), t2_out).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		_active_tween.tween_interval(t2_pause)
		_active_tween.tween_property(self, "_anim_pos_offset", Vector3(0.03, -0.11, 0.02), t2_in).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_active_tween.tween_callback(func() -> void:
			reload_stage_mag_in.emit()
			_spring_pos_vel.y += 0.28
			_spring_rot_vel.x += 26.0
		)

	_active_tween.tween_callback(func() -> void: reload_stage_bolt.emit())
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(0.0, -0.04, 0.055), t3_rack).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(7.0, -6.0, 12.0), t3_rack).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)

	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, t3_return).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, t3_return).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)
	_active_tween.tween_callback(func() -> void: _is_reloading = false)


func toggle_inspect() -> void:
	if _is_melee_active:
		play_knife_inspect()
		return
	if _is_reloading or _is_scoped_hidden:
		return
	if _is_inspecting:
		interrupt_inspect()
		return

	cancel_animations()
	_is_inspecting = true

	_active_tween = create_tween()
	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(-0.14, 0.05, -0.04), 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(10.0, -56.0, -24.0), 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.set_parallel(false)

	_active_tween.tween_interval(1.1)

	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3(-0.12, 0.03, -0.03), 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3(5.0, -40.0, -12.0), 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_active_tween.set_parallel(false)

	_active_tween.tween_interval(0.55)

	_active_tween.set_parallel(true)
	_active_tween.tween_property(self, "_anim_pos_offset", Vector3.ZERO, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_active_tween.tween_property(self, "_anim_rot_offset_deg", Vector3.ZERO, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_active_tween.set_parallel(false)
	_active_tween.tween_callback(func() -> void: _is_inspecting = false)


func interrupt_inspect() -> void:
	if not _is_inspecting:
		return
	_is_inspecting = false
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
		_active_tween = null


func cancel_animations() -> void:
	_is_reloading = false
	_is_inspecting = false
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
		_active_tween = null
	if is_instance_valid(_mag_node):
		_mag_node.position = _mag_base_pos


func is_inspecting() -> bool:
	return _is_inspecting


func is_reloading() -> bool:
	return _is_reloading


func set_muzzle_visible(enabled: bool) -> void:
	if muzzle_flash != null:
		muzzle_flash.visible = enabled
	if muzzle_light != null:
		muzzle_light.visible = enabled


func _update_muzzle_flash(delta: float) -> void:
	if _muzzle_timer > 0.0:
		_muzzle_timer -= delta
		if _muzzle_timer <= 0.0:
			set_muzzle_visible(false)


func _update_sway_and_strafe(delta: float) -> void:
	var target_pos := Vector3(
		clampf(-_mouse_delta.x * sway_pos_amount, -sway_max_pos, sway_max_pos),
		clampf(_mouse_delta.y * sway_pos_amount, -sway_max_pos, sway_max_pos),
		0.0
	)
	var target_rot_deg := Vector3(
		clampf(-_mouse_delta.y * sway_rot_amount_deg, -sway_max_rot_deg, sway_max_rot_deg),
		clampf(-_mouse_delta.x * sway_rot_amount_deg, -sway_max_rot_deg, sway_max_rot_deg),
		clampf(-_mouse_delta.x * sway_rot_amount_deg * 0.65, -sway_max_rot_deg, sway_max_rot_deg)
	)
	_mouse_delta = Vector2.ZERO

	var t: float = 1.0 - exp(-sway_smooth * delta)
	_sway_pos = _sway_pos.lerp(target_pos, t)
	_sway_rot_deg = _sway_rot_deg.lerp(target_rot_deg, t)

	var target_strafe_roll := -_lateral_ratio * strafe_tilt_deg
	_strafe_roll_deg = lerpf(_strafe_roll_deg, target_strafe_roll, 1.0 - exp(-10.0 * delta))


func _update_walk_bob(delta: float) -> void:
	# Alive idle breathing micro-motion even when stationary.
	var breath_pos := Vector3(0.0, sin(_idle_time * 2.1) * 0.0022, 0.0)
	var breath_rot := Vector3(cos(_idle_time * 2.1) * 0.35, 0.0, 0.0)

	var target_pos := breath_pos
	var target_rot_deg := breath_rot

	if _is_grounded and _move_speed_ratio > 0.08:
		var walk_attenuation: float = 0.25 if _is_walking else 1.0
		var intensity: float = clampf(_move_speed_ratio, 0.0, 1.2) * walk_attenuation
		_bob_time += delta * bob_frequency * lerpf(0.65, 1.15, intensity)

		var bx: float = sin(_bob_time) * bob_amp_x * intensity
		var by: float = sin(_bob_time * 2.0) * bob_amp_y * intensity
		var rz: float = -sin(_bob_time) * bob_rot_z_deg * intensity
		var rx: float = cos(_bob_time * 2.0) * bob_rot_z_deg * 0.45 * intensity
		target_pos += Vector3(bx, by, 0.0)
		target_rot_deg += Vector3(rx, 0.0, rz)
	else:
		_bob_time = 0.0

	var t: float = 1.0 - exp(-10.0 * delta)
	_bob_pos = _bob_pos.lerp(target_pos, t)
	_bob_rot_deg = _bob_rot_deg.lerp(target_rot_deg, t)


func _update_sprint_tilt(delta: float) -> void:
	var target_pos := Vector3.ZERO
	var target_rot := Vector3.ZERO
	if _is_melee_active and _is_grounded and _move_speed_ratio > 0.72 and not _is_walking and not _is_inspecting:
		target_pos = Vector3(-0.04, -0.02, -0.03)
		target_rot = Vector3(-16.0, 18.0, 16.0)
	var t: float = 1.0 - exp(-8.0 * delta)
	_sprint_pos = _sprint_pos.lerp(target_pos, t)
	_sprint_rot_deg = _sprint_rot_deg.lerp(target_rot, t)


func _update_spring_damper(delta: float) -> void:
	var force_pos := -spring_stiffness * _spring_pos - spring_damping * _spring_pos_vel
	_spring_pos_vel += force_pos * delta
	_spring_pos += _spring_pos_vel * delta

	var force_rot := -spring_stiffness * _spring_rot_deg - spring_damping * _spring_rot_vel
	_spring_rot_vel += force_rot * delta
	_spring_rot_deg += _spring_rot_vel * delta


func _update_idle_anim_recovery(delta: float) -> void:
	if _active_tween == null or not _active_tween.is_valid() or not _active_tween.is_running():
		if not _is_reloading and not _is_inspecting:
			var t: float = 1.0 - exp(-26.0 * delta)
			_anim_pos_offset = _anim_pos_offset.lerp(Vector3.ZERO, t)
			_anim_rot_offset_deg = _anim_rot_offset_deg.lerp(Vector3.ZERO, t)


func _apply_final_transform() -> void:
	if viewmodel_pivot == null:
		return

	viewmodel_pivot.position = _base_pos + _sway_pos + _bob_pos + _sprint_pos + _spring_pos + _anim_pos_offset
	var total_rot_deg: Vector3 = _sway_rot_deg + _bob_rot_deg + _sprint_rot_deg + _spring_rot_deg + _anim_rot_offset_deg
	total_rot_deg.z += _strafe_roll_deg
	viewmodel_pivot.rotation = _base_rot + Vector3(
		deg_to_rad(total_rot_deg.x),
		deg_to_rad(total_rot_deg.y),
		deg_to_rad(total_rot_deg.z)
	)
