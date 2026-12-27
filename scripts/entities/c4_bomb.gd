class_name C4Bomb
extends Node3D
## Planted C4 explosive using C4.fbx, accelerating beep timer, blinking LED, defuse progress, and blast.

signal bomb_exploded(origin: Vector3)
signal bomb_defused

const SFX_BEEP: AudioStream = preload("res://assets/audio/c4_beep.wav")
const SFX_EXPLODE: AudioStream = preload("res://assets/audio/c4_explode.wav")

@export var fuse_duration: float = 40.0
@export var blast_radius: float = 18.0
@export var max_blast_damage: float = 160.0

var time_remaining: float = 40.0
var is_defused: bool = false
var is_exploded: bool = false

var _beep_timer: float = 0.0
var _led_flash_timer: float = 0.0

@onready var beep_player: AudioStreamPlayer3D = $BeepPlayer
@onready var led_mesh: MeshInstance3D = $LedMesh
@onready var led_light: OmniLight3D = $LedLight
@onready var defuse_area: Area3D = $DefuseArea


func _ready() -> void:
	time_remaining = fuse_duration
	add_to_group("c4_bomb")
	if beep_player != null:
		beep_player.stream = SFX_BEEP
	_set_led(false)


func _process(delta: float) -> void:
	if is_defused or is_exploded:
		return

	time_remaining = maxf(time_remaining - delta, 0.0)
	if time_remaining <= 0.0:
		_explode()
		return

	_beep_timer -= delta
	if _beep_timer <= 0.0:
		var ratio := clampf(time_remaining / fuse_duration, 0.0, 1.0)
		var next_interval := lerpf(0.11, 1.0, ratio * ratio)
		_beep_timer = next_interval
		_trigger_beep()

	if _led_flash_timer > 0.0:
		_led_flash_timer -= delta
		if _led_flash_timer <= 0.0:
			_set_led(false)


func defuse() -> void:
	if is_defused or is_exploded:
		return
	is_defused = true
	_set_led(false)
	bomb_defused.emit()


func _trigger_beep() -> void:
	_set_led(true)
	_led_flash_timer = 0.08
	if beep_player != null:
		beep_player.play()


func _set_led(on: bool) -> void:
	if led_mesh != null:
		led_mesh.visible = on
	if led_light != null:
		led_light.visible = on


func _explode() -> void:
	if is_exploded or is_defused:
		return
	is_exploded = true
	_set_led(false)

	var origin := global_position
	var world_root := get_tree().current_scene
	if world_root == null:
		world_root = get_parent()

	if world_root != null:
		var asp := AudioStreamPlayer3D.new()
		asp.stream = SFX_EXPLODE
		asp.unit_size = 24.0
		asp.max_db = 6.0
		world_root.add_child(asp)
		asp.global_position = origin
		asp.play()
		asp.finished.connect(asp.queue_free)

		var blast := GPUParticles3D.new()
		blast.amount = 64
		blast.one_shot = true
		blast.explosiveness = 0.95
		blast.lifetime = 1.1
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0, 1, 0)
		pmat.spread = 80.0
		pmat.initial_velocity_min = 6.0
		pmat.initial_velocity_max = 16.0
		pmat.gravity = Vector3(0, -12.0, 0)
		pmat.scale_min = 0.4
		pmat.scale_max = 1.2
		blast.process_material = pmat
		var sphere := SphereMesh.new()
		sphere.radius = 0.45
		sphere.height = 0.9
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.45, 0.1)
		sphere.material = mat
		blast.draw_pass_1 = sphere
		world_root.add_child(blast)
		blast.global_position = origin + Vector3.UP * 0.3
		blast.emitting = true
		blast.get_tree().create_timer(1.8).timeout.connect(func() -> void:
			if is_instance_valid(blast):
				blast.queue_free()
		)

	for player in get_tree().get_nodes_in_group("player"):
		if player is FPSController:
			var p := player as FPSController
			var dist := origin.distance_to(p.global_position)
			p.add_camera_shake(1.0)
			if dist <= blast_radius:
				var dmg := max_blast_damage * clampf(1.0 - dist / blast_radius, 0.1, 1.0)
				p.take_damage(dmg, origin, "C4", false, 1.0)

	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is TargetBot:
			var b := bot as TargetBot
			if b._is_alive and origin.distance_to(b.global_position) <= blast_radius:
				b.apply_damage(max_blast_damage, false, null, false)

	bomb_exploded.emit(origin)
	queue_free()
