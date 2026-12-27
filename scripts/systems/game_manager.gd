class_name GameManager
extends Node
## Round controller managing round timer, CT vs T score, C4 plant/defuse state,
## killfeed broadcasts, scoreboard stats, and round resets.

signal round_state_changed(ct_score: int, t_score: int, time_left: float, bomb_planted: bool)
signal killfeed_event(killer: String, weapon_name: String, is_headshot: bool, victim: String)
signal round_banner_requested(title: String, subtitle: String)
signal scoreboard_updated(rows: Array[Dictionary])

const C4_SCENE: PackedScene = preload("res://scenes/entities/c4_bomb.tscn")

@export var round_duration: float = 115.0
@export var round_end_delay: float = 3.5
@export var plant_defuse_duration: float = 4.0
@export var nav_region: NavigationRegion3D
@export var bombsite_area: Area3D
@export var player_spawn: Vector3 = Vector3(0.0, 0.05, 10.0)

var ct_score: int = 0
var t_score: int = 0
var time_remaining: float = 115.0
var is_round_active: bool = true
var is_bomb_planted: bool = false
var active_c4: C4Bomb = null

var _intermission_timer: float = 0.0
var _player_kills: int = 0
var _player_deaths: int = 0
var _player_assists: int = 0
var _bot_stats: Dictionary = {} # bot_name -> {kills, deaths, assists, alive, money}

var _player_in_bombsite: bool = false
var _interact_progress: float = 0.0
var _interact_mode: String = "" # "plant" or "defuse"


func _ready() -> void:
	add_to_group("game_manager")
	time_remaining = round_duration

	if bombsite_area != null:
		if not bombsite_area.body_entered.is_connected(_on_bombsite_entered):
			bombsite_area.body_entered.connect(_on_bombsite_entered)
		if not bombsite_area.body_exited.is_connected(_on_bombsite_exited):
			bombsite_area.body_exited.connect(_on_bombsite_exited)

	call_deferred("_post_ready_setup")


func _post_ready_setup() -> void:
	await get_tree().physics_frame
	_bake_navmesh_if_needed()
	_register_bots()
	_connect_player()
	_emit_scoreboard()
	round_state_changed.emit(ct_score, t_score, time_remaining, is_bomb_planted)


func _process(delta: float) -> void:
	if not is_round_active:
		_intermission_timer -= delta
		if _intermission_timer <= 0.0:
			_start_new_round()
		return

	if is_bomb_planted and is_instance_valid(active_c4):
		time_remaining = active_c4.time_remaining
	else:
		time_remaining = maxf(time_remaining - delta, 0.0)
		if time_remaining <= 0.0:
			_end_round("CT WIN", "Round time expired")
			ct_score += 1
			return

	_handle_c4_interaction(delta)
	round_state_changed.emit(ct_score, t_score, time_remaining, is_bomb_planted)


func report_bot_killed(bot: TargetBot, weapon: WeaponData, is_headshot: bool, by_player: bool) -> void:
	if bot == null:
		return
	var bname := bot.bot_display_name
	if _bot_stats.has(bname):
		_bot_stats[bname]["deaths"] = (_bot_stats[bname]["deaths"] as int) + 1
		_bot_stats[bname]["alive"] = false

	var killer_name := "Player (CT)" if by_player else "Environment"
	var wname := weapon.weapon_name if weapon != null else "Explosion"

	if by_player:
		_player_kills += 1
		var player := _get_player()
		if player != null:
			var econ := player.get_node_or_null("EconomyManager") as EconomyManager
			if econ != null:
				econ.award_kill(weapon)

	killfeed_event.emit(killer_name, wname, is_headshot, bname)
	_emit_scoreboard()

	if is_round_active and _count_alive_bots() == 0 and not is_bomb_planted:
		ct_score += 1
		_end_round("CT WIN", "All Terrorists eliminated")


func report_player_killed(attacker_name: String, weapon_name: String, is_headshot: bool) -> void:
	_player_deaths += 1
	if _bot_stats.has(attacker_name):
		_bot_stats[attacker_name]["kills"] = (_bot_stats[attacker_name]["kills"] as int) + 1
		_bot_stats[attacker_name]["money"] = mini((_bot_stats[attacker_name]["money"] as int) + 300, 16000)

	killfeed_event.emit(attacker_name, weapon_name, is_headshot, "Player (CT)")
	_emit_scoreboard()

	if is_round_active:
		t_score += 1
		_end_round("TERRORISTS WIN", "CT Eliminated")


func get_scoreboard_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var player := _get_player()
	var p_money := 16000
	var p_alive := true
	if player != null:
		p_alive = player.is_alive()
		var econ := player.get_node_or_null("EconomyManager") as EconomyManager
		if econ != null:
			p_money = econ.money

	rows.append({
		"name": "Player",
		"team": "CT",
		"kills": _player_kills,
		"deaths": _player_deaths,
		"assists": _player_assists,
		"money": p_money,
		"alive": p_alive,
	})

	for bname in _bot_stats.keys():
		var st: Dictionary = _bot_stats[bname]
		rows.append({
			"name": bname,
			"team": "T",
			"kills": st["kills"],
			"deaths": st["deaths"],
			"assists": st["assists"],
			"money": st["money"],
			"alive": st["alive"],
		})
	return rows


func plant_c4_at(world_pos: Vector3) -> C4Bomb:
	if is_bomb_planted or not is_round_active:
		return null
	var scene_root := get_tree().current_scene
	if scene_root == null:
		scene_root = get_parent()
	if scene_root == null:
		return null

	var bomb := C4_SCENE.instantiate() as C4Bomb
	scene_root.add_child(bomb)
	bomb.global_position = world_pos
	bomb.bomb_exploded.connect(_on_bomb_exploded)
	bomb.bomb_defused.connect(_on_bomb_defused)

	active_c4 = bomb
	is_bomb_planted = true
	time_remaining = bomb.fuse_duration
	round_banner_requested.emit("BOMB PLANTED", "40 seconds to detonation — Hold [E] near C4 to defuse")
	return bomb


func _handle_c4_interaction(delta: float) -> void:
	var player := _get_player()
	if player == null or not player.is_alive():
		_reset_c4_progress(player)
		return

	var hud := player.get_node_or_null("HUD") as HUD
	var wm := player.get_node_or_null("WeaponManager") as WeaponManager

	# Prioritize nearby weapon pickup prompt if not planting/defusing.
	var can_defuse := is_bomb_planted and is_instance_valid(active_c4) and player.global_position.distance_to(active_c4.global_position) <= 2.5
	var can_plant := not is_bomb_planted and _player_in_bombsite

	if not can_defuse and not can_plant:
		_reset_c4_progress(player)
		return

	var holding_use := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed("use")
	var has_nearby_drop := wm != null and wm.has_nearby_drop()

	if not holding_use:
		_interact_progress = 0.0
		_interact_mode = ""
		if hud != null:
			hud.set_c4_progress(false, "", 0.0)
			if not has_nearby_drop:
				if can_defuse:
					hud.set_interaction_prompt("[E] Hold to Defuse C4")
				elif can_plant:
					hud.set_interaction_prompt("[E] Hold to Plant C4")
		return

	if can_defuse:
		_interact_mode = "defuse"
	elif can_plant:
		_interact_mode = "plant"

	_interact_progress += delta
	var ratio := clampf(_interact_progress / plant_defuse_duration, 0.0, 1.0)
	if hud != null:
		var verb := "DEFUSING C4..." if _interact_mode == "defuse" else "PLANTING C4..."
		hud.set_c4_progress(true, verb, ratio)

	if _interact_progress >= plant_defuse_duration:
		_interact_progress = 0.0
		if hud != null:
			hud.set_c4_progress(false, "", 0.0)
		if _interact_mode == "defuse" and is_instance_valid(active_c4):
			active_c4.defuse()
		elif _interact_mode == "plant":
			plant_c4_at(Vector3(player.global_position.x, 0.02, player.global_position.z))
		_interact_mode = ""


func _reset_c4_progress(player: FPSController) -> void:
	_interact_progress = 0.0
	_interact_mode = ""
	if player != null:
		var hud := player.get_node_or_null("HUD") as HUD
		if hud != null:
			hud.set_c4_progress(false, "", 0.0)


func _on_bomb_exploded(_origin: Vector3) -> void:
	is_bomb_planted = false
	active_c4 = null
	if is_round_active:
		t_score += 1
		_end_round("TERRORISTS WIN", "Target destroyed by C4")


func _on_bomb_defused() -> void:
	is_bomb_planted = false
	if is_instance_valid(active_c4):
		active_c4.queue_free()
	active_c4 = null
	if is_round_active:
		ct_score += 1
		_end_round("CT WIN", "Bomb has been defused")


func _end_round(title: String, subtitle: String) -> void:
	is_round_active = false
	_intermission_timer = round_end_delay
	round_banner_requested.emit(title, subtitle)
	round_state_changed.emit(ct_score, t_score, time_remaining, is_bomb_planted)


func restart_round_now() -> void:
	_start_new_round()


func _start_new_round() -> void:
	is_round_active = true
	is_bomb_planted = false
	time_remaining = round_duration
	_interact_progress = 0.0
	_interact_mode = ""

	if is_instance_valid(active_c4):
		active_c4.queue_free()
		active_c4 = null

	GrenadeProjectile.clear_all_effects()
	ShellCasing.clear_all()

	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is TargetBot:
			var b := bot as TargetBot
			b.respawn_for_round()
			if _bot_stats.has(b.bot_display_name):
				_bot_stats[b.bot_display_name]["alive"] = true

	var player := _get_player()
	if player != null:
		player.respawn_at(player_spawn)
		var hud := player.get_node_or_null("HUD") as HUD
		if hud != null:
			hud.hide_round_banner()

	_emit_scoreboard()
	round_state_changed.emit(ct_score, t_score, time_remaining, is_bomb_planted)


func _bake_navmesh_if_needed() -> void:
	if nav_region == null or nav_region.navigation_mesh == null:
		return
	if nav_region.navigation_mesh.get_polygon_count() == 0:
		nav_region.bake_navigation_mesh(false)


func _register_bots() -> void:
	_bot_stats.clear()
	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is TargetBot:
			var b := bot as TargetBot
			_bot_stats[b.bot_display_name] = {
				"kills": 0,
				"deaths": 0,
				"assists": 0,
				"alive": b._is_alive,
				"money": 2400,
			}


func _connect_player() -> void:
	var player := _get_player()
	if player == null:
		return
	var hud := player.get_node_or_null("HUD") as HUD
	if hud != null:
		if not round_state_changed.is_connected(hud.update_round_state):
			round_state_changed.connect(hud.update_round_state)
		if not killfeed_event.is_connected(hud.add_killfeed_entry):
			killfeed_event.connect(hud.add_killfeed_entry)
		if not round_banner_requested.is_connected(hud.show_round_banner):
			round_banner_requested.connect(hud.show_round_banner)


func _emit_scoreboard() -> void:
	scoreboard_updated.emit(get_scoreboard_rows())


func _count_alive_bots() -> int:
	var cnt := 0
	for bot in get_tree().get_nodes_in_group("bots"):
		if bot is TargetBot and (bot as TargetBot)._is_alive:
			cnt += 1
	return cnt


func _get_player() -> FPSController:
	var nodes := get_tree().get_nodes_in_group("player")
	if nodes.is_empty():
		return null
	return nodes[0] as FPSController


func _on_bombsite_entered(body: Node3D) -> void:
	if body is FPSController:
		_player_in_bombsite = true


func _on_bombsite_exited(body: Node3D) -> void:
	if body is FPSController:
		_player_in_bombsite = false
		_reset_c4_progress(body as FPSController)
