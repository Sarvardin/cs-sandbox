class_name WeaponData
extends Resource
## Configuration data resource for firearms, knives, and grenades:
## stats, economy, scope, recoil, procedural/FBX visuals, drop model, shells, and SFX.

enum SlotCategory {
	PRIMARY = 0,
	SECONDARY = 1,
	MELEE = 2,
	GRENADE = 3,
}

enum GrenadeKind {
	NONE = -1,
	FLASHBANG = 0,
	SMOKE = 1,
	HE = 2,
}

@export var weapon_name: String = "Weapon"
@export var slot_category: SlotCategory = SlotCategory.PRIMARY
@export var damage: float = 36.0
@export var heavy_damage: float = 65.0 ## Used by melee RMB strong attack.
@export var backstab_damage: float = 180.0 ## Used by melee RMB backstab.
@export var fire_rate: float = 10.0 ## Shots or swings per second.
@export var is_automatic: bool = true
@export var mag_size: int = 30
@export var reserve_ammo: int = 90
@export var reload_time: float = 2.2
@export var recoil_pattern: Array[Vector2] = [] ## Per-shot recoil kick in degrees (x = horizontal, y = vertical).
@export var move_inaccuracy: float = 0.012 ## Additional spread per m/s of horizontal velocity.
@export var base_spread: float = 0.002 ## Base standing inaccuracy in radians.
@export var recoil_recovery_speed: float = 8.0
@export var armor_penetration: float = 0.775
@export var skin_material: StandardMaterial3D

@export_group("Economy")
@export var price: int = 2700
@export var kill_reward: int = 300

@export_group("Scope & Bolt Action")
@export var can_scope: bool = false
@export var scope_fov_1: float = 40.0
@export var scope_fov_2: float = 15.0
@export var unscoped_spread: float = 0.06
@export var bolt_action_delay: float = 0.0

@export_group("Melee, Grenade & Mobility")
@export var is_melee: bool = false
@export var is_grenade: bool = false
@export var grenade_kind: GrenadeKind = GrenadeKind.NONE
@export var infinite_ammo: bool = false
@export var raycast_range: float = 250.0
@export var move_speed_multiplier: float = 1.0

@export_group("3D Model (.glb / .fbx)")
@export var model_scene: PackedScene
@export var model_position_offset: Vector3 = Vector3.ZERO
@export var model_rotation_offset: Vector3 = Vector3.ZERO ## Rotation offset in degrees.
@export var model_scale: Vector3 = Vector3.ONE
@export var override_skin: bool = false
@export var muzzle_offset: Vector3 = Vector3(0.0, 0.015, -0.48)
@export var drop_model_scene: PackedScene
@export var drop_model_scale: Vector3 = Vector3(0.13, 0.13, 0.13)

@export_group("Shell Casing & Procedural Style")
@export var eject_shells: bool = true
@export var shell_mesh: Mesh
@export var shell_scale: float = 0.08
@export var procedural_style: String = "rifle" ## rifle, pistol, awp, m4a1s, deagle, grenade
@export var is_pistol: bool = false

@export_group("Audio (SFX)")
@export var sfx_shoot: AudioStream
@export var sfx_reload: AudioStream
@export var sfx_reload_mag_in: AudioStream
@export var sfx_reload_bolt: AudioStream
@export var sfx_equip: AudioStream
@export var sfx_empty: AudioStream
@export var sfx_bolt: AudioStream
@export var sfx_scope: AudioStream
@export var sfx_stab: AudioStream
@export var sfx_hit_body: AudioStream
@export var sfx_hit_wall: AudioStream


func get_fire_interval() -> float:
	return 1.0 / maxf(fire_rate, 0.1)
