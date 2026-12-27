class_name WeaponManager
extends Node
## Manages slots (1 Primary, 2 Secondary, 3 Knife, 4 Grenades), Buy/Drop/Pickup,
## AWP 2-level zoom, procedural + FBX animations, shells, tracers, decals, and skins.

signal weapon_switched(weapon_name: String, mag_ammo: int, reserve_ammo: int, infinite_ammo: bool)
signal ammo_changed(mag_ammo: int, reserve_ammo: int, infinite_ammo: bool)
signal reload_state_changed(is_reloading: bool)
signal crosshair_updated(spread_radians: float)
signal hit_confirmed(damage: int, is_headshot: bool)
signal crit_hit_confirmed(damage: int, is_headshot: bool, is_backstab: bool)
signal grenades_updated(flash_cnt: int, smoke_cnt: int, he_cnt: int, active_kind: int)
signal slot_strip_updated(slots: Array, active_idx: int, active_nade: int, holding_nade: bool)

const MAX_DECALS := 50
const DECAL_LIFETIME := 10.0
const SFX_POOL_SIZE := 10

@export var weapons: Array[WeaponData] = [] # [0]=Primary, [1]=Secondary, [2]=Knife
@export var starting_grenades: Array[WeaponData] = [] # [Flash, Smoke, HE]
@export var player: FPSController
@export var camera: Camera3D
@export var raycast: RayCast3D
@export var viewmodel: Node3D
@export var animator: WeaponAnimator
@export var hud: HUD

var _current_index: int = 0
var _slot_weapons: Array[WeaponData] = [null, null, null]
var _slot_ammo: Array[Dictionary] = [{}, {}, {}]
var _slot_skins: Array[StandardMaterial3D] = [null, null, null]

var _grenade_catalog: Dictionary = {} # int(GrenadeKind) -> WeaponData
var _grenade_counts: Dictionary = {0: 1, 1: 1, 2: 1}
var _active_grenade_kind: int = WeaponData.GrenadeKind.FLASHBANG
var _holding_grenade: bool = false
var _grenade_windup: bool = false

var _fire_cooldown: float = 0.0
var _is_reloading: bool = false
var _reload_timer: float = 0.0
var _shots_in_burst: int = 0
var _recoil_offset_deg: Vector2 = Vector2.ZERO
var _camera_recoil_deg: Vector2 = Vector2.ZERO
var _scope_level: int = 0
var _bolt_cycle_timer: float = 0.0
var _knife_combo_step: int = 0

var _nearby_drops: Array[DroppedWeapon] = []
var _decals: Array[Dictionary] = []
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_pool_idx: int = 0

var _decal_mesh: BoxMesh
var _decal_material: StandardMaterial3D
var _fallback_skin: StandardMaterial3D
var _dark_accent_material: StandardMaterial3D

var _viewmodel_pivot: Node3D
var _procedural_fallback: Node3D
var _body_mesh: MeshInstance3D
var _barrel_mesh: MeshInstance3D
var _grip_mesh: MeshInstance3D
var _mag_mesh: MeshInstance3D
var _extra_procedural_parts: Array[MeshInstance3D] = []
var _muzzle_flash: MeshInstance3D
var _muzzle_light: OmniLight3D
var _custom_model_instance: Node3D

var _fbx_anim_player: AnimationPlayer
var _fbx_anim_idle: String = ""
var _fbx_anim_shoot: String = ""
var _fbx_anim_reload: String = ""


func _ready() -> void:
	_resolve_fallback_references()
	_resolve_viewmodel_parts()
	_init_shared_resources()
	_init_sfx_pool()
	_init_animator()
	_init_inventory()
	_connect_hud()

	if raycast != null and player != null:
		raycast.add_exception(player)

	equip_slot(0)


func _exit_tree() -> void:
	if animator != null:
		animator.cancel_animations()
	for asp in _sfx_pool:
		if is_instance_valid(asp):
			asp.stop()
			asp.stream = null
	ShellCasing.clear_all()
	DroppedWeapon.clear_all()
	GrenadeProjectile.clear_all_effects()
	SkinPresets.clear_cache()
	PBRMaterialLibrary.clear_cache()


func _process(delta: float) -> void:
	var active := get_active_weapon()
	if active == null:
		return

	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)

	if _bolt_cycle_timer > 0.0:
		_bolt_cycle_timer -= delta
		if _bolt_cycle_timer <= 0.0 and active.sfx_bolt != null:
			_play_sfx(active.sfx_bolt, 0.97, 1.03, -1.5)

	if animator != null and player != null:
		animator.update_movement(
			player.get_horizontal_speed(),
			player.get_effective_max_speed(),
			player.is_grounded(),
			player.is_walking(),
			player.get_lateral_speed_ratio()
		)

	_update_pickup_prompt()
	_handle_weapon_switch_input()
	_handle_drop_and_pickup_input()
	_handle_inspect_input()
	_handle_scope_or_heavy_rmb(active)
	_handle_reload_input(active)
	_process_reload_timer(delta, active)
	_handle_fire_input(active)
	_recover_recoil(delta, active)
	_update_decals(delta)
	_emit_crosshair_spread(active)


func get_active_weapon() -> WeaponData:
	if _holding_grenade:
		return _grenade_catalog.get(_active_grenade_kind, null) as WeaponData
	if _current_index >= 0 and _current_index < _slot_weapons.size():
		return _slot_weapons[_current_index]
	return null


func get_current_weapon_name() -> String:
	var w := get_active_weapon()
	return w.weapon_name if w != null else ""


func has_nearby_drop() -> bool:
	_prune_invalid_drops()
	return not _nearby_drops.is_empty()


func equip_weapon(index: int) -> void:
	equip_slot(index)


func equip_slot(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= _slot_weapons.size():
		return
	var weapon := _slot_weapons[slot_idx]
	if weapon == null:
		return

	_holding_grenade = false
	_grenade_windup = false
	_current_index = slot_idx
	_on_weapon_equipped(weapon)


func equip_grenade_slot(cycle: bool = true) -> void:
	var total := _total_grenades()
	if total <= 0:
		return

	if _holding_grenade and cycle:
		for offset: int in [1, 2, 3]:
			var candidate: int = (_active_grenade_kind + offset) % 3
			if (_grenade_counts.get(candidate, 0) as int) > 0:
				_active_grenade_kind = candidate
				break
	elif (_grenade_counts.get(_active_grenade_kind, 0) as int) <= 0:
		for k in [0, 1, 2]:
			if (_grenade_counts.get(k, 0) as int) > 0:
				_active_grenade_kind = k
				break

	_holding_grenade = true
	_grenade_windup = false
	var nade_data := get_active_weapon()
	if nade_data != null:
		_on_weapon_equipped(nade_data)
		_emit_grenade_hud()


func reset_scope() -> void:
	if _scope_level == 0:
		return
	_scope_level = 0
	if player != null:
		player.set_target_fov(player.default_fov, 1.0)
	if animator != null:
		animator.set_scoped_hidden(false)
	if hud != null:
		hud.set_scope_level(0)


func give_or_replace_weapon(new_weapon: WeaponData) -> void:
	if new_weapon == null:
		return
	var target_slot: int = 0 if new_weapon.slot_category == WeaponData.SlotCategory.PRIMARY else 1
	if _slot_weapons[target_slot] != null:
		_spawn_drop_from_slot(target_slot, false)

	_slot_weapons[target_slot] = new_weapon
	_slot_ammo[target_slot] = {
		"mag": new_weapon.mag_size,
		"reserve": new_weapon.reserve_ammo,
	}
	_slot_skins[target_slot] = null
	equip_slot(target_slot)


func add_grenade(nade_data: WeaponData) -> void:
	if nade_data == null or not nade_data.is_grenade:
		return
	var kind := int(nade_data.grenade_kind)
	_grenade_catalog[kind] = nade_data
	var cur := _grenade_counts.get(kind, 0) as int
	_grenade_counts[kind] = mini(cur + 1, 2)
	_emit_grenade_hud()
	_emit_slot_strip()


func apply_skin_to_current(preset_name: String, mat: StandardMaterial3D) -> void:
	var weapon := get_active_weapon()
	if weapon == null:
		return
	if not _holding_grenade:
		_slot_skins[_current_index] = mat if preset_name != "Default" else null
	_setup_weapon_visuals(weapon)


func notify_nearby_drop(drop: DroppedWeapon, entered: bool) -> void:
	if entered:
		if not _nearby_drops.has(drop):
			_nearby_drops.append(drop)
		if drop.can_pickup() and _can_auto_pickup(drop.weapon_data):
			_pickup_drop(drop)
	else:
		_nearby_drops.erase(drop)


func _on_weapon_equipped(weapon: WeaponData) -> void:
	reset_scope()
	_is_reloading = false
	_reload_timer = 0.0
	_bolt_cycle_timer = 0.0
	_fire_cooldown = 0.22 if weapon.is_melee else 0.18
	_shots_in_burst = 0
	_recoil_offset_deg = Vector2.ZERO
	_camera_recoil_deg = Vector2.ZERO
	reload_state_changed.emit(false)

	if player != null:
		player.set_speed_multiplier(weapon.move_speed_multiplier)
	if raycast != null:
		raycast.target_position = Vector3(0.0, 0.0, -maxf(weapon.raycast_range, 0.5))

	_setup_weapon_visuals(weapon)
	if animator != null:
		animator.set_melee_active(weapon.is_melee)
		if weapon.is_melee:
			animator.play_knife_equip()
		else:
			animator.play_equip()
	_play_sfx(weapon.sfx_equip, 0.97, 1.03, -2.0)

	if _holding_grenade:
		var cnt := _grenade_counts.get(_active_grenade_kind, 0) as int
		weapon_switched.emit(weapon.weapon_name, cnt, 0, false)
	else:
		var state := _slot_ammo[_current_index]
		weapon_switched.emit(weapon.weapon_name, state.get("mag", 0) as int, state.get("reserve", 0) as int, weapon.infinite_ammo)
	_emit_slot_strip()


func _handle_weapon_switch_input() -> void:
	if Input.is_action_just_pressed("slot_1") and (_holding_grenade or _current_index != 0):
		equip_slot(0)
	elif Input.is_action_just_pressed("slot_2") and (_holding_grenade or _current_index != 1):
		equip_slot(1)
	elif Input.is_action_just_pressed("slot_3") and (_holding_grenade or _current_index != 2):
		equip_slot(2)
	elif Input.is_action_just_pressed("slot_4"):
		equip_grenade_slot(true)


func _handle_drop_and_pickup_input() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or (player != null and player.is_any_menu_open()):
		return

	if Input.is_action_just_pressed("drop_weapon") and not _holding_grenade:
		if _current_index == 0 or _current_index == 1:
			_drop_current_weapon()

	if Input.is_action_just_pressed("use"):
		_prune_invalid_drops()
		if not _nearby_drops.is_empty():
			var drop := _nearby_drops[0]
			if is_instance_valid(drop) and drop.can_pickup():
				_pickup_drop(drop)


func _drop_current_weapon() -> void:
	if _current_index != 0 and _current_index != 1:
		return
	if _slot_weapons[_current_index] == null:
		return
	_spawn_drop_from_slot(_current_index, true)
	_slot_weapons[_current_index] = null
	_slot_ammo[_current_index] = {}
	_slot_skins[_current_index] = null

	if _current_index == 0 and _slot_weapons[1] != null:
		equip_slot(1)
	elif _current_index == 1 and _slot_weapons[0] != null:
		equip_slot(0)
	else:
		equip_slot(2)


func _spawn_drop_from_slot(slot_idx: int, throw_forward: bool) -> void:
	var data := _slot_weapons[slot_idx]
	if data == null or camera == null:
		return
	var scene_root := _get_world_root()
	if scene_root != null:
		var drop := DroppedWeapon.new()
		var state := _slot_ammo[slot_idx]
		var skin := _slot_skins[slot_idx]
		drop.setup(data, state.get("mag", data.mag_size) as int, state.get("reserve", data.reserve_ammo) as int, skin)
		scene_root.add_child(drop)

		var fwd := -camera.global_transform.basis.z.normalized()
		drop.global_position = camera.global_position + fwd * 0.85 + Vector3.DOWN * 0.2
		var throw_speed := 6.0 if throw_forward else 2.6
		drop.linear_velocity = (player.velocity if player != null else Vector3.ZERO) + fwd * throw_speed + Vector3.UP * 1.8
		drop.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-5, 5), randf_range(-4, 4))


func _can_auto_pickup(data: WeaponData) -> bool:
	if data == null:
		return false
	if data.slot_category == WeaponData.SlotCategory.PRIMARY:
		return _slot_weapons[0] == null
	if data.slot_category == WeaponData.SlotCategory.SECONDARY:
		return _slot_weapons[1] == null
	return false


func _pickup_drop(drop: DroppedWeapon) -> void:
	if not is_instance_valid(drop) or drop.weapon_data == null:
		return
	var data := drop.weapon_data
	var target_slot := 0 if data.slot_category == WeaponData.SlotCategory.PRIMARY else 1
	if _slot_weapons[target_slot] != null:
		_spawn_drop_from_slot(target_slot, false)

	_slot_weapons[target_slot] = data
	_slot_ammo[target_slot] = {
		"mag": drop.mag_ammo,
		"reserve": drop.reserve_ammo,
	}
	_slot_skins[target_slot] = drop.custom_skin
	_nearby_drops.erase(drop)
	drop.queue_free()
	equip_slot(target_slot)


func _update_pickup_prompt() -> void:
	_prune_invalid_drops()
	if hud == null:
		return
	if not _nearby_drops.is_empty():
		var d := _nearby_drops[0]
		if is_instance_valid(d) and d.weapon_data != null:
			hud.set_interaction_prompt("[E] Pick up %s" % d.weapon_data.weapon_name)
			return
	hud.clear_interaction_prompt_if_not_c4()


func _prune_invalid_drops() -> void:
	for i in range(_nearby_drops.size() - 1, -1, -1):
		if not is_instance_valid(_nearby_drops[i]):
			_nearby_drops.remove_at(i)


func _handle_inspect_input() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or _is_reloading:
		return
	if Input.is_action_just_pressed("inspect") and animator != null:
		animator.toggle_inspect()


func _handle_scope_or_heavy_rmb(weapon: WeaponData) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or (player != null and player.is_any_menu_open()):
		return
	var rmb_pressed := Input.is_action_just_pressed("secondary_attack") or Input.is_action_just_pressed("zoom")
	if not rmb_pressed:
		return

	if weapon.is_melee:
		if _fire_cooldown <= 0.0:
			_perform_melee_attack(weapon, true)
		return

	if weapon.can_scope and not _is_reloading and _bolt_cycle_timer <= 0.0:
		_scope_level = (_scope_level + 1) % 3
		_apply_scope_state(weapon)
		_play_sfx(weapon.sfx_scope, 0.96, 1.04, -3.0)


func _apply_scope_state(weapon: WeaponData) -> void:
	if _scope_level == 0:
		if player != null:
			player.set_target_fov(player.default_fov, 1.0)
		if animator != null:
			animator.set_scoped_hidden(false)
		if hud != null:
			hud.set_scope_level(0)
	elif _scope_level == 1:
		if player != null:
			player.set_target_fov(weapon.scope_fov_1, 0.55)
		if animator != null:
			animator.set_scoped_hidden(true)
		if hud != null:
			hud.set_scope_level(1)
	else:
		if player != null:
			player.set_target_fov(weapon.scope_fov_2, 0.28)
		if animator != null:
			animator.set_scoped_hidden(true)
		if hud != null:
			hud.set_scope_level(2)


func _handle_reload_input(weapon: WeaponData) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if Input.is_action_just_pressed("reload"):
		_start_reload(weapon)


func _start_reload(weapon: WeaponData) -> void:
	if _is_reloading or weapon.infinite_ammo or weapon.is_melee or weapon.is_grenade:
		return
	var state := _slot_ammo[_current_index]
	var mag: int = state["mag"] as int
	var reserve: int = state["reserve"] as int
	if mag >= weapon.mag_size or reserve <= 0:
		return

	reset_scope()
	_is_reloading = true
	_reload_timer = weapon.reload_time
	_shots_in_burst = 0
	reload_state_changed.emit(true)

	var use_skeletal_reload: bool = false
	if is_instance_valid(_fbx_anim_player) and _fbx_anim_reload != "":
		var anim_res := _fbx_anim_player.get_animation(_fbx_anim_reload)
		if anim_res != null:
			use_skeletal_reload = true
			_fbx_anim_player.stop()
			_fbx_anim_player.speed_scale = anim_res.length / maxf(weapon.reload_time, 0.1)
			_fbx_anim_player.play(_fbx_anim_reload)

	if animator != null:
		animator.play_reload(weapon.reload_time, use_skeletal_reload)
	else:
		_play_sfx(weapon.sfx_reload, 0.98, 1.02)


func _process_reload_timer(delta: float, weapon: WeaponData) -> void:
	if not _is_reloading:
		return

	_reload_timer -= delta
	if _reload_timer <= 0.0:
		_is_reloading = false
		_reload_timer = 0.0
		var state := _slot_ammo[_current_index]
		var mag: int = state["mag"] as int
		var reserve: int = state["reserve"] as int
		var needed: int = weapon.mag_size - mag
		var loaded: int = mini(needed, reserve)
		state["mag"] = mag + loaded
		state["reserve"] = reserve - loaded
		reload_state_changed.emit(false)
		ammo_changed.emit(state["mag"] as int, state["reserve"] as int, weapon.infinite_ammo)
		_play_fbx_idle()


func _handle_fire_input(weapon: WeaponData) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or _is_reloading:
		return
	if player != null and (not player.is_alive() or player.is_any_menu_open()):
		return

	if weapon.is_grenade:
		if Input.is_action_just_pressed("shoot") and not _grenade_windup:
			_grenade_windup = true
			if animator != null:
				animator.play_grenade_pull()
		elif _grenade_windup and Input.is_action_just_released("shoot"):
			_grenade_windup = false
			throw_active_grenade()
		return

	var wants_fire: bool = Input.is_action_pressed("shoot") if weapon.is_automatic else Input.is_action_just_pressed("shoot")
	if not wants_fire or _fire_cooldown > 0.0:
		return

	if weapon.is_melee:
		_perform_melee_attack(weapon, false)
		return

	var state := _slot_ammo[_current_index]
	if not weapon.infinite_ammo and (state["mag"] as int) <= 0:
		if Input.is_action_just_pressed("shoot"):
			_play_sfx(weapon.sfx_empty, 0.97, 1.03, -2.0)
			_fire_cooldown = 0.2
		if (state["reserve"] as int) > 0:
			_start_reload(weapon)
		return

	_fire_shot(weapon, state)


func throw_active_grenade() -> void:
	var nade_data := get_active_weapon()
	if nade_data == null or not nade_data.is_grenade or camera == null:
		return
	var count := _grenade_counts.get(_active_grenade_kind, 0) as int
	if count <= 0:
		return

	_grenade_counts[_active_grenade_kind] = count - 1
	_emit_grenade_hud()
	_emit_slot_strip()

	if animator != null:
		animator.play_grenade_throw()

	var scene_root := _get_world_root()
	if scene_root != null:
		var proj := GrenadeProjectile.new()
		proj.grenade_kind = _active_grenade_kind
		proj.thrower_is_player = true
		proj.weapon_ref = nade_data
		scene_root.add_child(proj)

		var fwd := -camera.global_transform.basis.z.normalized()
		proj.global_position = camera.global_position + fwd * 0.65 + Vector3.DOWN * 0.08
		proj.linear_velocity = (player.velocity * 0.45 if player != null else Vector3.ZERO) + fwd * 16.5 + Vector3.UP * 3.4
		proj.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))

	get_tree().create_timer(0.24).timeout.connect(func() -> void:
		if not is_instance_valid(self):
			return
		if _total_grenades() > 0:
			if (_grenade_counts.get(_active_grenade_kind, 0) as int) <= 0:
				equip_grenade_slot(true)
			else:
				var next_nade := get_active_weapon()
				if next_nade != null:
					weapon_switched.emit(next_nade.weapon_name, _grenade_counts[_active_grenade_kind] as int, 0, false)
		else:
			if _slot_weapons[0] != null:
				equip_slot(0)
			elif _slot_weapons[1] != null:
				equip_slot(1)
			else:
				equip_slot(2)
	)


func _perform_melee_attack(weapon: WeaponData, is_heavy: bool) -> void:
	if animator != null:
		animator.interrupt_inspect()
		if is_heavy:
			animator.play_knife_stab()
		else:
			animator.play_knife_slash(_knife_combo_step)
			_knife_combo_step = (_knife_combo_step + 1) % 2

	_fire_cooldown = 0.78 if is_heavy else weapon.get_fire_interval()
	var swing_sfx: AudioStream = weapon.sfx_stab if (is_heavy and weapon.sfx_stab != null) else weapon.sfx_shoot
	_play_sfx(swing_sfx, 0.93 if is_heavy else 0.96, 1.03 if is_heavy else 1.06, -1.0)
	_perform_melee_raycast(weapon, is_heavy)


func _perform_melee_raycast(weapon: WeaponData, is_heavy: bool) -> void:
	if raycast == null:
		return

	raycast.rotation = Vector3.ZERO
	raycast.force_raycast_update()
	if not raycast.is_colliding():
		return

	var collider := raycast.get_collider()
	var hit_point: Vector3 = raycast.get_collision_point()
	var hit_normal: Vector3 = raycast.get_collision_normal()

	if collider is Hitbox:
		var hitbox := collider as Hitbox
		var is_backstab := false
		if is_heavy and camera != null:
			var owner_bot := hitbox._resolve_owner() as TargetBot
			if owner_bot != null:
				var p_fwd := Vector3(-camera.global_transform.basis.z.x, 0.0, -camera.global_transform.basis.z.z).normalized()
				var b_fwd := owner_bot.get_facing_forward()
				is_backstab = p_fwd.dot(b_fwd) > 0.25

		var base_dmg := weapon.backstab_damage if is_backstab else (weapon.heavy_damage if is_heavy else weapon.damage)
		var dealt: int = hitbox.receive_hit(base_dmg, weapon, true)
		if dealt > 0:
			_play_sfx(weapon.sfx_hit_body if weapon.sfx_hit_body != null else weapon.sfx_shoot, 0.94, 1.06, 0.0)
			hit_confirmed.emit(dealt, hitbox.is_headshot)
			crit_hit_confirmed.emit(dealt, hitbox.is_headshot, is_backstab)
	else:
		_play_sfx(weapon.sfx_hit_wall if weapon.sfx_hit_wall != null else weapon.sfx_shoot, 0.92, 1.08, -2.0)
		_spawn_bullet_decal(hit_point, hit_normal)


func _fire_shot(weapon: WeaponData, state: Dictionary) -> void:
	if not weapon.infinite_ammo:
		state["mag"] = (state["mag"] as int) - 1
	_fire_cooldown = weapon.get_fire_interval()
	ammo_changed.emit(state["mag"] as int, state["reserve"] as int, weapon.infinite_ammo)

	var step := Vector2(0.0, 0.4)
	if not weapon.recoil_pattern.is_empty():
		var pattern_idx: int = clampi(_shots_in_burst, 0, weapon.recoil_pattern.size() - 1)
		step = weapon.recoil_pattern[pattern_idx]

	_shots_in_burst += 1
	_recoil_offset_deg += step
	_camera_recoil_deg += step * 0.5
	if animator != null:
		animator.interrupt_inspect()

	if player != null:
		player.set_camera_recoil(deg_to_rad(_camera_recoil_deg.y), deg_to_rad(-_camera_recoil_deg.x))

	var total_spread: float = _compute_current_spread(weapon)
	_perform_raycast(weapon, total_spread, weapon.damage)

	if weapon.bolt_action_delay > 0.0:
		reset_scope()
		_bolt_cycle_timer = 0.35

	if is_instance_valid(_fbx_anim_player) and _fbx_anim_shoot != "":
		_fbx_anim_player.stop()
		_fbx_anim_player.speed_scale = 1.6 if weapon.is_pistol else 1.25
		_fbx_anim_player.play(_fbx_anim_shoot)

	var kick_scale := 1.8 if weapon.procedural_style == "deagle" else (1.9 if weapon.procedural_style == "awp" else 1.0)
	if animator != null:
		animator.play_shoot(weapon.is_pistol, kick_scale)
	_play_sfx(weapon.sfx_shoot, 0.96, 1.04, -1.5)

	if weapon.eject_shells and camera != null:
		var scene_root := _get_world_root()
		if scene_root != null:
			var cam_xf := camera.global_transform
			var eject_pos := cam_xf.origin + cam_xf.basis.x * 0.16 - cam_xf.basis.y * 0.10 - cam_xf.basis.z * 0.36
			ShellCasing.spawn_shell(scene_root, eject_pos, cam_xf.basis, weapon.shell_mesh, weapon.shell_scale)

	_alert_bots_of_gunfire()


func _alert_bots_of_gunfire() -> void:
	if player == null:
		return
	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is TargetBot:
			(bot as TargetBot).notify_sound_heard(player.global_position, 26.0)


func _compute_current_spread(weapon: WeaponData) -> float:
	if weapon.is_melee or weapon.is_grenade:
		return 0.0
	var horiz_speed: float = player.get_horizontal_speed() if player != null else 0.0
	var crouch_factor: float = 0.65 if (player != null and player.is_crouching()) else 1.0
	var air_penalty: float = 0.055 if (player != null and not player.is_grounded()) else 0.0
	var recoil_spread: float = _recoil_offset_deg.length() * 0.0018

	var base := weapon.base_spread
	if weapon.can_scope and _scope_level == 0:
		base = weapon.unscoped_spread

	return base * crouch_factor + horiz_speed * weapon.move_inaccuracy + air_penalty + recoil_spread


func _perform_raycast(weapon: WeaponData, spread_radians: float, override_damage: float = -1.0) -> void:
	if raycast == null:
		return

	var dmg_to_use := override_damage if override_damage >= 0.0 else weapon.damage
	var rand_angle: float = randf() * TAU
	var rand_radius: float = sqrt(randf()) * spread_radians
	var spread_x: float = cos(rand_angle) * rand_radius
	var spread_y: float = sin(rand_angle) * rand_radius

	var extra_recoil_deg: Vector2 = _recoil_offset_deg - _camera_recoil_deg
	var yaw_rad: float = deg_to_rad(-extra_recoil_deg.x) + spread_x
	var pitch_rad: float = deg_to_rad(extra_recoil_deg.y) + spread_y

	raycast.rotation = Vector3(pitch_rad, yaw_rad, 0.0)
	raycast.force_raycast_update()

	var tracer_start := _get_muzzle_world_position()
	var tracer_end := raycast.to_global(raycast.target_position)

	if raycast.is_colliding():
		var collider := raycast.get_collider()
		var hit_point: Vector3 = raycast.get_collision_point()
		var hit_normal: Vector3 = raycast.get_collision_normal()
		tracer_end = hit_point

		if collider is Hitbox:
			var hitbox := collider as Hitbox
			var dealt: int = hitbox.receive_hit(dmg_to_use, weapon, true)
			if dealt > 0:
				hit_confirmed.emit(dealt, hitbox.is_headshot)
		else:
			_spawn_bullet_decal(hit_point, hit_normal)

	if not weapon.is_melee and not weapon.is_grenade:
		var scene_root := _get_world_root()
		if scene_root != null:
			BulletTracer.spawn_tracer(scene_root, tracer_start, tracer_end)


func _get_world_root() -> Node:
	var w := get_tree().current_scene
	if w == null and player != null:
		w = player.get_parent()
	if w == null:
		w = get_tree().root
	return w


func _get_muzzle_world_position() -> Vector3:
	if _scope_level == 0 and _muzzle_flash != null and _muzzle_flash.is_inside_tree():
		return _muzzle_flash.global_position
	if camera != null:
		return camera.global_position + camera.global_transform.basis.x * 0.14 - camera.global_transform.basis.y * 0.12 - camera.global_transform.basis.z * 0.55
	return Vector3.ZERO


func _spawn_bullet_decal(hit_point: Vector3, hit_normal: Vector3) -> void:
	var decal_parent: Node = _get_world_root()
	if decal_parent == null:
		return

	while _decals.size() >= MAX_DECALS:
		var oldest: Dictionary = _decals.pop_front()
		var oldest_mesh := oldest["mesh"] as MeshInstance3D
		if is_instance_valid(oldest_mesh):
			oldest_mesh.queue_free()

	var decal := MeshInstance3D.new()
	decal.mesh = _decal_mesh
	decal.material_override = _decal_material
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decal_parent.add_child(decal)

	var safe_normal: Vector3 = hit_normal.normalized()
	if safe_normal.length_squared() < 0.001:
		safe_normal = Vector3.UP

	decal.global_position = hit_point + safe_normal * 0.006
	var up_vec: Vector3 = Vector3.RIGHT if absf(safe_normal.dot(Vector3.UP)) > 0.99 else Vector3.UP
	decal.look_at(decal.global_position + safe_normal, up_vec)

	_decals.append({"mesh": decal, "ttl": DECAL_LIFETIME})


func _update_decals(delta: float) -> void:
	for i in range(_decals.size() - 1, -1, -1):
		var entry: Dictionary = _decals[i]
		var decal := entry["mesh"] as MeshInstance3D
		var ttl: float = (entry["ttl"] as float) - delta
		if not is_instance_valid(decal) or ttl <= 0.0:
			if is_instance_valid(decal):
				decal.queue_free()
			_decals.remove_at(i)
		else:
			entry["ttl"] = ttl


func _recover_recoil(delta: float, weapon: WeaponData) -> void:
	var is_firing_now: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed("shoot") and not _is_reloading
	var recovery_rate: float = weapon.recoil_recovery_speed * (0.35 if is_firing_now and weapon.is_automatic else 1.0)

	_recoil_offset_deg = _recoil_offset_deg.move_toward(Vector2.ZERO, recovery_rate * delta * 3.0)
	_camera_recoil_deg = _camera_recoil_deg.move_toward(Vector2.ZERO, recovery_rate * delta * 2.5)

	if _recoil_offset_deg.length_squared() < 0.05 and not is_firing_now:
		_shots_in_burst = 0

	if player != null:
		player.set_camera_recoil(deg_to_rad(_camera_recoil_deg.y), deg_to_rad(-_camera_recoil_deg.x))


func _emit_crosshair_spread(weapon: WeaponData) -> void:
	var spread: float = _compute_current_spread(weapon)
	crosshair_updated.emit(spread)


func _setup_weapon_visuals(weapon: WeaponData) -> void:
	if animator != null:
		animator.set_mag_node(null)

	_fbx_anim_player = null
	_fbx_anim_idle = ""
	_fbx_anim_shoot = ""
	_fbx_anim_reload = ""

	if is_instance_valid(_custom_model_instance):
		_custom_model_instance.queue_free()
		_custom_model_instance = null

	_clear_extra_procedural_parts()

	var active_skin: StandardMaterial3D = _slot_skins[_current_index] if (not _holding_grenade and _current_index < _slot_skins.size()) else null

	if weapon.model_scene != null and _viewmodel_pivot != null:
		if _procedural_fallback != null:
			_procedural_fallback.visible = false

		var raw_instance := weapon.model_scene.instantiate()
		var model_root: Node3D
		if raw_instance is Node3D:
			model_root = raw_instance as Node3D
		else:
			model_root = Node3D.new()
			model_root.add_child(raw_instance)

		model_root.name = "CustomWeaponModel"
		model_root.position = weapon.model_position_offset
		model_root.rotation = Vector3(
			deg_to_rad(weapon.model_rotation_offset.x),
			deg_to_rad(weapon.model_rotation_offset.y),
			deg_to_rad(weapon.model_rotation_offset.z)
		)
		model_root.scale = weapon.model_scale if weapon.model_scale != Vector3.ZERO else Vector3.ONE
		_viewmodel_pivot.add_child(model_root)
		_custom_model_instance = model_root

		var override_mat: StandardMaterial3D = active_skin
		if override_mat == null and weapon.override_skin and weapon.skin_material != null:
			override_mat = weapon.skin_material
		var folder_hint := weapon.model_scene.resource_path.get_base_dir()
		_configure_model_subtree(model_root, override_mat, folder_hint)
		_bind_fbx_animations(model_root)

		var mag_node: Node3D = _find_magazine_node(model_root)
		if animator != null:
			animator.set_mag_node(mag_node)
			animator.set_muzzle_position(weapon.muzzle_offset)
		return

	# Procedural styled fallback with rich PBR textures + dark gunmetal accents.
	if _procedural_fallback != null:
		_procedural_fallback.visible = true

	var base_pbr := weapon.skin_material if weapon.skin_material != null else PBRMaterialLibrary.get_weapon_pbr_material(weapon.procedural_style)
	var skin_mat: StandardMaterial3D = active_skin if active_skin != null else base_pbr
	_build_procedural_style(weapon, skin_mat)

	if animator != null:
		animator.set_mag_node(_mag_mesh if (_mag_mesh != null and _mag_mesh.visible) else null)
		animator.set_muzzle_position(weapon.muzzle_offset)


func _build_procedural_style(weapon: WeaponData, skin_mat: StandardMaterial3D) -> void:
	var style := weapon.procedural_style
	var steel_mat := _dark_accent_material
	var grip_polymer := PBRMaterialLibrary.get_weapon_pbr_material("m4a1s")
	if _body_mesh != null:
		_body_mesh.material_override = skin_mat
	if _barrel_mesh != null:
		_barrel_mesh.material_override = steel_mat
	if _grip_mesh != null:
		_grip_mesh.material_override = skin_mat
	if _mag_mesh != null:
		_mag_mesh.material_override = steel_mat

	match style:
		"awp":
			_body_mesh.scale = Vector3(1.12, 1.18, 1.48)
			_body_mesh.position = Vector3(0, 0, 0.04)
			_barrel_mesh.scale = Vector3(1.05, 1.72, 1.05)
			_barrel_mesh.position = Vector3(0, 0.025, -0.47)
			_grip_mesh.scale = Vector3(0.95, 1.0, 1.0)
			_grip_mesh.position = Vector3(0, -0.075, 0.14)
			_mag_mesh.visible = true
			_mag_mesh.scale = Vector3(1.0, 0.65, 1.1)
			_mag_mesh.position = Vector3(0, -0.07, -0.05)
			_add_extra_part("Buttstock", BoxMesh.new(), skin_mat, Vector3(0, -0.01, 0.28), Vector3.ZERO, Vector3(0.058, 0.095, 0.22))
			_add_extra_part("CheekRest", BoxMesh.new(), grip_polymer, Vector3(0, 0.042, 0.27), Vector3.ZERO, Vector3(0.052, 0.024, 0.14))
			_add_extra_part("MuzzleBrake", CylinderMesh.new(), steel_mat, Vector3(0, 0.025, -0.71), Vector3(90, 0, 0), Vector3(0.030, 0.055, 0.030))
			_add_extra_part("ScopeTube", CylinderMesh.new(), steel_mat, Vector3(0, 0.095, -0.04), Vector3(90, 0, 0), Vector3(0.036, 0.25, 0.036))
			_add_extra_part("ScopeBell", CylinderMesh.new(), steel_mat, Vector3(0, 0.095, -0.18), Vector3(90, 0, 0), Vector3(0.050, 0.065, 0.050))
			_add_extra_part("ScopeTurret", CylinderMesh.new(), steel_mat, Vector3(0, 0.122, -0.03), Vector3.ZERO, Vector3(0.022, 0.024, 0.022))
			_add_extra_part("BoltHandle", BoxMesh.new(), steel_mat, Vector3(-0.048, 0.03, 0.08), Vector3.ZERO, Vector3(0.055, 0.015, 0.018))
			_add_extra_part("BipodLeft", CylinderMesh.new(), steel_mat, Vector3(-0.038, -0.055, -0.32), Vector3(-28, 0, 12), Vector3(0.012, 0.14, 0.012))
			_add_extra_part("BipodRight", CylinderMesh.new(), steel_mat, Vector3(0.038, -0.055, -0.32), Vector3(-28, 0, -12), Vector3(0.012, 0.14, 0.012))
		"m4a1s":
			_body_mesh.scale = Vector3(0.95, 1.0, 1.02)
			_body_mesh.position = Vector3(0, 0, 0.0)
			_barrel_mesh.scale = Vector3(1.15, 1.15, 1.15)
			_barrel_mesh.position = Vector3(0, 0.015, -0.27)
			_grip_mesh.scale = Vector3(0.92, 1.0, 0.98)
			_grip_mesh.position = Vector3(0, -0.075, 0.11)
			_grip_mesh.material_override = grip_polymer
			_mag_mesh.visible = true
			_mag_mesh.scale = Vector3(0.88, 0.85, 0.9)
			_mag_mesh.position = Vector3(0, -0.095, -0.04)
			_add_extra_part("Handguard", BoxMesh.new(), skin_mat, Vector3(0, 0.016, -0.17), Vector3.ZERO, Vector3(0.052, 0.052, 0.18))
			_add_extra_part("Suppressor", CylinderMesh.new(), grip_polymer, Vector3(0, 0.015, -0.47), Vector3(90, 0, 0), Vector3(0.044, 0.23, 0.044))
			_add_extra_part("SuppressorCollar", CylinderMesh.new(), steel_mat, Vector3(0, 0.015, -0.36), Vector3(90, 0, 0), Vector3(0.048, 0.03, 0.048))
			_add_extra_part("CarryRail", BoxMesh.new(), steel_mat, Vector3(0, 0.062, -0.03), Vector3.ZERO, Vector3(0.032, 0.028, 0.23))
			_add_extra_part("FrontSight", BoxMesh.new(), steel_mat, Vector3(0, 0.055, -0.24), Vector3.ZERO, Vector3(0.018, 0.044, 0.028))
			_add_extra_part("CarbineStock", BoxMesh.new(), grip_polymer, Vector3(0, -0.006, 0.24), Vector3.ZERO, Vector3(0.048, 0.088, 0.18))
		"deagle":
			_body_mesh.scale = Vector3(0.74, 0.90, 0.64)
			_body_mesh.position = Vector3(0, 0.01, -0.01)
			_barrel_mesh.scale = Vector3(1.22, 0.58, 1.22)
			_barrel_mesh.position = Vector3(0, 0.015, -0.18)
			_barrel_mesh.material_override = skin_mat
			_grip_mesh.scale = Vector3(0.86, 1.0, 0.96)
			_grip_mesh.position = Vector3(0, -0.065, 0.09)
			_grip_mesh.material_override = grip_polymer
			_mag_mesh.visible = false
			_add_extra_part("DeagleRib", BoxMesh.new(), skin_mat, Vector3(0, 0.048, -0.11), Vector3.ZERO, Vector3(0.046, 0.030, 0.23))
			_add_extra_part("FrontSight", BoxMesh.new(), steel_mat, Vector3(0, 0.066, -0.21), Vector3.ZERO, Vector3(0.010, 0.016, 0.018))
			_add_extra_part("UnderLug", BoxMesh.new(), skin_mat, Vector3(0, -0.005, -0.16), Vector3.ZERO, Vector3(0.038, 0.028, 0.14))
			_add_extra_part("TriggerGuard", BoxMesh.new(), steel_mat, Vector3(0, -0.040, 0.02), Vector3.ZERO, Vector3(0.020, 0.028, 0.055))
		_:
			if weapon.is_pistol:
				_body_mesh.scale = Vector3(0.55, 0.65, 0.42)
				_body_mesh.position = Vector3(0, 0, 0.04)
				_barrel_mesh.scale = Vector3(0.9, 0.48, 0.9)
				_barrel_mesh.position = Vector3(0, 0.012, -0.15)
				_grip_mesh.scale = Vector3(0.7, 0.9, 0.85)
				_grip_mesh.position = Vector3(0, -0.06, 0.08)
				_mag_mesh.visible = false
			else:
				_body_mesh.scale = Vector3.ONE
				_body_mesh.position = Vector3.ZERO
				_barrel_mesh.scale = Vector3.ONE
				_barrel_mesh.position = Vector3(0, 0.015, -0.28)
				_grip_mesh.scale = Vector3.ONE
				_grip_mesh.position = Vector3(0, -0.075, 0.12)
				_mag_mesh.visible = true
				_mag_mesh.scale = Vector3.ONE
				_mag_mesh.position = Vector3(0, -0.1, -0.03)


func _add_extra_part(part_name: String, mesh_res: Mesh, mat: StandardMaterial3D, pos: Vector3, rot_deg: Vector3, scl: Vector3) -> void:
	if _procedural_fallback == null:
		return
	if mesh_res is CylinderMesh:
		var cm := mesh_res as CylinderMesh
		cm.top_radius = 0.5
		cm.bottom_radius = 0.5
		cm.height = 1.0
	elif mesh_res is BoxMesh:
		(mesh_res as BoxMesh).size = Vector3.ONE
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh_res
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	_procedural_fallback.add_child(mi)
	_extra_procedural_parts.append(mi)


func _clear_extra_procedural_parts() -> void:
	for p in _extra_procedural_parts:
		if is_instance_valid(p):
			p.queue_free()
	_extra_procedural_parts.clear()


func _bind_fbx_animations(model_root: Node) -> void:
	_fbx_anim_player = _find_animation_player(model_root)
	if _fbx_anim_player == null:
		return

	for anim_name in _fbx_anim_player.get_animation_list():
		var lower := anim_name.to_lower()
		if _fbx_anim_idle == "" and lower.contains("idle"):
			_fbx_anim_idle = anim_name
			var idle_anim := _fbx_anim_player.get_animation(anim_name)
			if idle_anim != null:
				idle_anim.loop_mode = Animation.LOOP_LINEAR
		elif _fbx_anim_shoot == "" and (lower.contains("shoot") or lower.contains("fire") or lower.contains("attack")):
			_fbx_anim_shoot = anim_name
		elif _fbx_anim_reload == "" and lower.contains("reload"):
			_fbx_anim_reload = anim_name

	if not _fbx_anim_player.animation_finished.is_connected(_on_fbx_animation_finished):
		_fbx_anim_player.animation_finished.connect(_on_fbx_animation_finished)
	_play_fbx_idle()


func _play_fbx_idle() -> void:
	if is_instance_valid(_fbx_anim_player) and _fbx_anim_idle != "":
		_fbx_anim_player.speed_scale = 1.0
		_fbx_anim_player.play(_fbx_anim_idle)


func _on_fbx_animation_finished(anim_name: StringName) -> void:
	if _is_reloading:
		return
	if String(anim_name) == _fbx_anim_shoot:
		_play_fbx_idle()


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _configure_model_subtree(node: Node, override_mat: StandardMaterial3D, folder_hint: String = "") -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var lower := mi.name.to_lower()
		var is_arm := lower.contains("arm") or lower.contains("hand") or lower.contains("glove") or lower.contains("sleeve")
		if is_arm:
			mi.material_override = null
			PBRMaterialLibrary.enhance_fbx_mesh_surfaces(mi, folder_hint)
		elif override_mat != null:
			if mi.mesh != null:
				for s in range(mi.mesh.get_surface_count()):
					mi.set_surface_override_material(s, null)
			mi.material_override = override_mat
		else:
			mi.material_override = null
			PBRMaterialLibrary.enhance_fbx_mesh_surfaces(mi, folder_hint)
	for child in node.get_children():
		_configure_model_subtree(child, override_mat, folder_hint)


func _find_magazine_node(node: Node) -> Node3D:
	for child in node.get_children():
		if child is Node3D:
			var lower_name: String = child.name.to_lower()
			if lower_name.contains("magazine") or lower_name.contains("mag"):
				return child as Node3D
		var nested := _find_magazine_node(child)
		if nested != null:
			return nested
	return null


func _on_reload_stage_mag_out() -> void:
	var w := get_active_weapon()
	if w != null:
		_play_sfx(w.sfx_reload, 0.96, 1.04, -2.0)


func _on_reload_stage_mag_in() -> void:
	var w := get_active_weapon()
	if w != null:
		var stream: AudioStream = w.sfx_reload_mag_in if w.sfx_reload_mag_in != null else w.sfx_reload
		_play_sfx(stream, 0.96, 1.04, -1.5)


func _on_reload_stage_bolt() -> void:
	var w := get_active_weapon()
	if w != null:
		var stream: AudioStream = w.sfx_reload_bolt if w.sfx_reload_bolt != null else w.sfx_reload
		_play_sfx(stream, 0.97, 1.03, -1.5)


func _init_sfx_pool() -> void:
	for i in range(SFX_POOL_SIZE):
		var asp := AudioStreamPlayer.new()
		asp.name = "WeaponSFX_%d" % i
		add_child(asp)
		_sfx_pool.append(asp)


func _play_sfx(stream: AudioStream, pitch_min: float = 1.0, pitch_max: float = 1.0, volume_db: float = 0.0) -> void:
	if stream == null or _sfx_pool.is_empty():
		return
	var chosen: AudioStreamPlayer = null
	for asp in _sfx_pool:
		if not asp.playing:
			chosen = asp
			break
	if chosen == null:
		chosen = _sfx_pool[_sfx_pool_idx]
		_sfx_pool_idx = (_sfx_pool_idx + 1) % _sfx_pool.size()
	chosen.stream = stream
	chosen.pitch_scale = randf_range(pitch_min, pitch_max)
	chosen.volume_db = volume_db
	chosen.play()


func _init_shared_resources() -> void:
	_decal_mesh = BoxMesh.new()
	_decal_mesh.size = Vector3(0.045, 0.045, 0.008)

	_decal_material = StandardMaterial3D.new()
	_decal_material.albedo_color = Color(0.07, 0.07, 0.08)
	_decal_material.roughness = 0.95

	_fallback_skin = StandardMaterial3D.new()
	_fallback_skin.albedo_color = Color(0.35, 0.35, 0.38)
	_fallback_skin.metallic = 0.4
	_fallback_skin.roughness = 0.45

	_dark_accent_material = PBRMaterialLibrary.get_weapon_pbr_material("default_steel")


func _init_inventory() -> void:
	_slot_weapons = [null, null, null]
	_slot_ammo = [{}, {}, {}]
	_slot_skins = [null, null, null]

	for i in range(mini(weapons.size(), 3)):
		var w := weapons[i]
		_slot_weapons[i] = w
		if w != null:
			_slot_ammo[i] = {
				"mag": w.mag_size,
				"reserve": w.reserve_ammo,
			}

	for g in starting_grenades:
		if g != null and g.is_grenade:
			_grenade_catalog[int(g.grenade_kind)] = g
			if not _grenade_counts.has(int(g.grenade_kind)):
				_grenade_counts[int(g.grenade_kind)] = 1


func _total_grenades() -> int:
	return (_grenade_counts.get(0, 0) as int) + (_grenade_counts.get(1, 0) as int) + (_grenade_counts.get(2, 0) as int)


func _emit_grenade_hud() -> void:
	grenades_updated.emit(
		_grenade_counts.get(0, 0) as int,
		_grenade_counts.get(1, 0) as int,
		_grenade_counts.get(2, 0) as int,
		_active_grenade_kind if _holding_grenade else -1
	)


func _resolve_fallback_references() -> void:
	if player == null:
		player = get_parent() as FPSController
	if camera == null and player != null:
		camera = player.get_node_or_null("Head/Camera3D") as Camera3D
	if raycast == null and camera != null:
		raycast = camera.get_node_or_null("RayCast3D") as RayCast3D
	if viewmodel == null and camera != null:
		viewmodel = camera.get_node_or_null("Viewmodel") as Node3D
	if animator == null:
		animator = get_node_or_null("WeaponAnimator") as WeaponAnimator
	if hud == null and player != null:
		hud = player.get_node_or_null("HUD") as HUD


func _resolve_viewmodel_parts() -> void:
	if viewmodel == null:
		return
	_viewmodel_pivot = viewmodel.get_node_or_null("ViewmodelPivot") as Node3D
	if _viewmodel_pivot == null:
		_viewmodel_pivot = viewmodel
	_procedural_fallback = _viewmodel_pivot.get_node_or_null("ProceduralFallback") as Node3D
	if _procedural_fallback != null:
		_body_mesh = _procedural_fallback.get_node_or_null("BodyMesh") as MeshInstance3D
		_barrel_mesh = _procedural_fallback.get_node_or_null("BarrelMesh") as MeshInstance3D
		_grip_mesh = _procedural_fallback.get_node_or_null("GripMesh") as MeshInstance3D
		_mag_mesh = _procedural_fallback.get_node_or_null("MagMesh") as MeshInstance3D
	_muzzle_flash = _viewmodel_pivot.get_node_or_null("MuzzleFlash") as MeshInstance3D
	_muzzle_light = _viewmodel_pivot.get_node_or_null("MuzzleLight") as OmniLight3D


func _init_animator() -> void:
	if animator == null:
		animator = WeaponAnimator.new()
		animator.name = "WeaponAnimator"
		add_child(animator)
	animator.setup(_viewmodel_pivot, _muzzle_flash, _muzzle_light)
	if not animator.reload_stage_mag_out.is_connected(_on_reload_stage_mag_out):
		animator.reload_stage_mag_out.connect(_on_reload_stage_mag_out)
	if not animator.reload_stage_mag_in.is_connected(_on_reload_stage_mag_in):
		animator.reload_stage_mag_in.connect(_on_reload_stage_mag_in)
	if not animator.reload_stage_bolt.is_connected(_on_reload_stage_bolt):
		animator.reload_stage_bolt.connect(_on_reload_stage_bolt)
	if not animator.camera_punch_requested.is_connected(_on_camera_punch_requested):
		animator.camera_punch_requested.connect(_on_camera_punch_requested)


func _on_camera_punch_requested(pitch_deg: float, yaw_deg: float) -> void:
	if player != null:
		player.add_camera_punch(pitch_deg, yaw_deg)


func get_slot_strip_data() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for i in range(3):
		var w := _slot_weapons[i]
		items.append({
			"slot": i + 1,
			"name": w.weapon_name if w != null else "—",
			"present": w != null,
		})
	var n_cnt := _total_grenades()
	items.append({
		"slot": 4,
		"name": "Nades x%d" % n_cnt if n_cnt > 0 else "—",
		"present": n_cnt > 0,
	})
	return items


func _emit_slot_strip() -> void:
	slot_strip_updated.emit(get_slot_strip_data(), _current_index, _active_grenade_kind, _holding_grenade)


func _connect_hud() -> void:
	if hud == null:
		return
	if player != null and not player.health_changed.is_connected(hud.update_health):
		player.health_changed.connect(hud.update_health)
		hud.update_health(player.current_hp, player.max_hp)
	weapon_switched.connect(hud.update_weapon)
	ammo_changed.connect(hud.update_ammo)
	reload_state_changed.connect(hud.set_reloading)
	crosshair_updated.connect(hud.set_crosshair_spread)
	hit_confirmed.connect(hud.log_damage)
	crit_hit_confirmed.connect(hud.show_hitmarker_feedback)
	grenades_updated.connect(hud.update_grenades)
	slot_strip_updated.connect(hud.update_slot_strip)
	_emit_grenade_hud()
	_emit_slot_strip()
