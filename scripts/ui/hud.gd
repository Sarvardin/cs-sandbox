class_name HUD
extends CanvasLayer
## Pro Tactical CS2 HUD:
## - Top-center CT / Timer / T badges with pulsing C4 armed state
## - Bottom-left HP bar + Armor/Helmet status with low-HP pulse
## - Bottom-right Money + floating +$ reward popups, Vertical Slot Strip (1-4), Weapon/Ammo
## - Center outlined dynamic crosshair + body/crit hitmarker + directional damage indicators
## - Top-right sliding Killfeed cards & compact hit log
## - Top-left collapsible [H] Help badge

@export var base_crosshair_gap: float = 4.0
@export var max_crosshair_gap: float = 52.0
@export var crosshair_line_length: float = 10.0
@export var crosshair_line_thickness: float = 2.0
@export var crosshair_color: Color = Color(0.32, 0.96, 0.48, 0.95)
@export var crosshair_lerp_speed: float = 20.0
@export var max_damage_log_entries: int = 5
@export var damage_log_lifetime: float = 3.2
@export var max_killfeed_entries: int = 5
@export var killfeed_lifetime: float = 4.8

var _target_gap: float = 4.0
var _current_gap: float = 4.0
var _damage_entries: Array[Dictionary] = []
var _killfeed_entries: Array[Dictionary] = []
var _reward_popups: Array[Dictionary] = []

var _flash_alpha: float = 0.0
var _dmg_alpha_top: float = 0.0
var _dmg_alpha_bottom: float = 0.0
var _dmg_alpha_left: float = 0.0
var _dmg_alpha_right: float = 0.0
var _hitmarker_timer: float = 0.0
var _hitmarker_is_crit: bool = false
var _current_hp_val: int = 100
var _c4_planted_pulse: bool = false
var _pulse_time: float = 0.0
var _scope_level: int = 0
var _has_c4_prompt: bool = false
var _banner_timer: float = 0.0
var _help_expanded: bool = false

@onready var crosshair_root: Control = $Root/CrosshairRoot
@onready var top_line: ColorRect = $Root/CrosshairRoot/TopLine
@onready var bottom_line: ColorRect = $Root/CrosshairRoot/BottomLine
@onready var left_line: ColorRect = $Root/CrosshairRoot/LeftLine
@onready var right_line: ColorRect = $Root/CrosshairRoot/RightLine
@onready var hitmarker_root: Control = get_node_or_null("Root/HitmarkerRoot") as Control

@onready var scope_overlay: Control = get_node_or_null("Root/ScopeOverlay") as Control
@onready var flash_overlay: ColorRect = get_node_or_null("Root/FlashOverlay") as ColorRect
@onready var dmg_top: ColorRect = get_node_or_null("Root/DamageIndicators/Top") as ColorRect
@onready var dmg_bottom: ColorRect = get_node_or_null("Root/DamageIndicators/Bottom") as ColorRect
@onready var dmg_left: ColorRect = get_node_or_null("Root/DamageIndicators/Left") as ColorRect
@onready var dmg_right: ColorRect = get_node_or_null("Root/DamageIndicators/Right") as ColorRect

@onready var top_panel: PanelContainer = get_node_or_null("Root/TopBar/Panel") as PanelContainer
@onready var ct_badge: PanelContainer = get_node_or_null("Root/TopBar/Panel/Margin/HBox/CTBadge") as PanelContainer
@onready var t_badge: PanelContainer = get_node_or_null("Root/TopBar/Panel/Margin/HBox/TBadge") as PanelContainer
@onready var ct_score_label: Label = get_node_or_null("Root/TopBar/Panel/Margin/HBox/CTBadge/CTScore") as Label
@onready var timer_label: Label = get_node_or_null("Root/TopBar/Panel/Margin/HBox/TimerLabel") as Label
@onready var t_score_label: Label = get_node_or_null("Root/TopBar/Panel/Margin/HBox/TBadge/TScore") as Label
@onready var round_score_label: Label = get_node_or_null("Root/TopBar/Panel/Margin/RoundLabel") as Label

@onready var left_panel: PanelContainer = get_node_or_null("Root/BottomBar/HBox/LeftPanel") as PanelContainer
@onready var hp_label: Label = $Root/BottomBar/HBox/LeftPanel/Margin/VBox/HPRow/HPLabel
@onready var hp_bar: ProgressBar = get_node_or_null("Root/BottomBar/HBox/LeftPanel/Margin/VBox/HPBar") as ProgressBar
@onready var armor_label: Label = get_node_or_null("Root/BottomBar/HBox/LeftPanel/Margin/VBox/ArmorRow/ArmorLabel") as Label
@onready var helmet_badge: Label = get_node_or_null("Root/BottomBar/HBox/LeftPanel/Margin/VBox/ArmorRow/HelmetBadge") as Label

@onready var ammo_panel: PanelContainer = get_node_or_null("Root/BottomBar/HBox/RightCol/BottomRow/AmmoPanel") as PanelContainer
@onready var slot_strip_box: VBoxContainer = get_node_or_null("Root/BottomBar/HBox/RightCol/BottomRow/SlotStrip") as VBoxContainer
@onready var money_panel: PanelContainer = get_node_or_null("Root/BottomBar/HBox/RightCol/MoneyRow/MoneyPanel") as PanelContainer
@onready var money_label: Label = get_node_or_null("Root/BottomBar/HBox/RightCol/MoneyRow/MoneyPanel/MoneyLabel") as Label
@onready var reward_anchor: Control = get_node_or_null("Root/BottomBar/HBox/RightCol/MoneyRow/RewardAnchor") as Control
@onready var weapon_label: Label = $Root/BottomBar/HBox/RightCol/BottomRow/AmmoPanel/Margin/VBox/WeaponLabel
@onready var ammo_label: Label = $Root/BottomBar/HBox/RightCol/BottomRow/AmmoPanel/Margin/VBox/AmmoRow/AmmoLabel
@onready var reserve_label: Label = get_node_or_null("Root/BottomBar/HBox/RightCol/BottomRow/AmmoPanel/Margin/VBox/AmmoRow/ReserveLabel") as Label
@onready var grenade_label: Label = get_node_or_null("Root/BottomBar/HBox/RightCol/BottomRow/AmmoPanel/Margin/VBox/GrenadeLabel") as Label
@onready var reload_label: Label = $Root/BottomBar/HBox/RightCol/BottomRow/AmmoPanel/Margin/VBox/ReloadLabel

@onready var help_pill: PanelContainer = get_node_or_null("Root/HelpArea/HelpPill") as PanelContainer
@onready var help_panel: PanelContainer = get_node_or_null("Root/HelpArea/HelpPanel") as PanelContainer
@onready var killfeed_box: VBoxContainer = get_node_or_null("Root/TopRightBox/KillfeedBox") as VBoxContainer
@onready var damage_log_box: VBoxContainer = get_node_or_null("Root/TopRightBox/DamageLogBox") as VBoxContainer
@onready var mouse_hint_label: Label = $Root/MouseHintLabel
@onready var prompt_label: Label = get_node_or_null("Root/PromptPanel/PromptLabel") as Label
@onready var prompt_panel: PanelContainer = get_node_or_null("Root/PromptPanel") as PanelContainer
@onready var round_banner: PanelContainer = get_node_or_null("Root/RoundBanner") as PanelContainer
@onready var round_banner_title: Label = get_node_or_null("Root/RoundBanner/Margin/VBox/Title") as Label
@onready var round_banner_sub: Label = get_node_or_null("Root/RoundBanner/Margin/VBox/Subtitle") as Label
@onready var c4_box: VBoxContainer = get_node_or_null("Root/C4ProgressBox") as VBoxContainer
@onready var c4_label: Label = get_node_or_null("Root/C4ProgressBox/Label") as Label
@onready var c4_bar: ProgressBar = get_node_or_null("Root/C4ProgressBox/Bar") as ProgressBar


func _ready() -> void:
	_apply_tactical_panels()
	_apply_crosshair_style()
	_update_crosshair_geometry(_current_gap)
	_build_hitmarker_ticks()

	if reload_label != null:
		reload_label.visible = false
	if scope_overlay != null:
		scope_overlay.visible = false
	if round_banner != null:
		round_banner.visible = false
	if c4_box != null:
		c4_box.visible = false
	if prompt_panel != null:
		prompt_panel.visible = false
	elif prompt_label != null:
		prompt_label.visible = false
	if help_panel != null:
		help_panel.visible = false
	if hitmarker_root != null:
		hitmarker_root.visible = false


func _process(delta: float) -> void:
	_pulse_time += delta
	_current_gap = lerpf(_current_gap, _target_gap, clampf(crosshair_lerp_speed * delta, 0.0, 1.0))
	_update_crosshair_geometry(_current_gap)

	if mouse_hint_label != null:
		mouse_hint_label.visible = false

	# Low HP warning pulse
	if left_panel != null:
		if _current_hp_val > 0 and _current_hp_val <= 25:
			var pulse := 0.5 + 0.5 * sin(_pulse_time * 8.5)
			if hp_label != null:
				hp_label.modulate = Color(1.0, 0.30 + pulse * 0.25, 0.30 + pulse * 0.25)
			left_panel.modulate = Color(1.0, 0.85 + pulse * 0.15, 0.85 + pulse * 0.15)
		else:
			left_panel.modulate = Color.WHITE

	# C4 planted pulse
	if _c4_planted_pulse and timer_label != null:
		var cp := 0.5 + 0.5 * sin(_pulse_time * 9.0)
		timer_label.modulate = Color(1.0, 0.25 + cp * 0.45, 0.22 + cp * 0.25)

	# Hitmarker fade
	if _hitmarker_timer > 0.0:
		_hitmarker_timer -= delta
		if hitmarker_root != null:
			var ratio := clampf(_hitmarker_timer / 0.16, 0.0, 1.0)
			hitmarker_root.visible = ratio > 0.01
			hitmarker_root.modulate.a = ratio
			var sc := 1.0 + ratio * (0.35 if _hitmarker_is_crit else 0.18)
			hitmarker_root.scale = Vector2(sc, sc)
	elif hitmarker_root != null and hitmarker_root.visible:
		hitmarker_root.visible = false

	if _flash_alpha > 0.0:
		_flash_alpha = maxf(_flash_alpha - 0.36 * delta, 0.0)
	if flash_overlay != null:
		flash_overlay.color = Color(1.0, 1.0, 1.0, _flash_alpha)

	_dmg_alpha_top = maxf(_dmg_alpha_top - 1.3 * delta, 0.0)
	_dmg_alpha_bottom = maxf(_dmg_alpha_bottom - 1.3 * delta, 0.0)
	_dmg_alpha_left = maxf(_dmg_alpha_left - 1.3 * delta, 0.0)
	_dmg_alpha_right = maxf(_dmg_alpha_right - 1.3 * delta, 0.0)
	if dmg_top != null:
		dmg_top.color.a = _dmg_alpha_top
	if dmg_bottom != null:
		dmg_bottom.color.a = _dmg_alpha_bottom
	if dmg_left != null:
		dmg_left.color.a = _dmg_alpha_left
	if dmg_right != null:
		dmg_right.color.a = _dmg_alpha_right

	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and round_banner != null:
			round_banner.visible = false

	_update_timed_nodes(_damage_entries, delta)
	_update_timed_nodes(_killfeed_entries, delta)
	_update_reward_popups(delta)


func toggle_controls_help() -> void:
	_help_expanded = not _help_expanded
	if help_panel != null:
		help_panel.visible = _help_expanded


func set_crosshair_style(length_px: float, color: Color) -> void:
	crosshair_line_length = clampf(length_px, 4.0, 22.0)
	crosshair_color = color
	_apply_crosshair_style()
	_update_crosshair_geometry(_current_gap)


func update_health(current_hp: int, max_hp: int) -> void:
	_current_hp_val = current_hp
	if hp_label != null:
		hp_label.text = "%d" % current_hp
		if current_hp > 25:
			hp_label.modulate = Color.WHITE
	if hp_bar != null:
		hp_bar.max_value = float(maxi(max_hp, 1))
		hp_bar.value = float(current_hp)
		var fill_col := ProTacticalTheme.ACCENT_DANGER if current_hp <= 25 else Color(0.88, 0.93, 0.98)
		hp_bar.add_theme_stylebox_override("fill", ProTacticalTheme.make_panel_style(fill_col, Color(0, 0, 0, 0), 3, 0))


func update_armor(armor: int, has_helmet: bool) -> void:
	if armor_label != null:
		armor_label.text = "🛡 %d" % armor
		armor_label.modulate = ProTacticalTheme.ACCENT_CT if armor > 0 else ProTacticalTheme.TEXT_MUTED
	if helmet_badge != null:
		helmet_badge.visible = armor > 0
		helmet_badge.text = "+ HELMET" if has_helmet else "KEVLAR"
		helmet_badge.modulate = Color(0.55, 0.88, 1.0) if has_helmet else ProTacticalTheme.TEXT_MUTED


func update_money(amount: int) -> void:
	if money_label != null:
		money_label.text = "$%s" % _format_cash(amount)


func show_money_reward(amount: int) -> void:
	if reward_anchor == null or amount <= 0:
		return
	var lbl := Label.new()
	lbl.text = "+$%s" % _format_cash(amount)
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_MONEY)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.position = Vector2(0.0, 0.0)
	reward_anchor.add_child(lbl)
	_reward_popups.append({"node": lbl, "ttl": 1.35, "max_ttl": 1.35})


func update_weapon(weapon_name: String, mag_ammo: int, reserve_ammo: int, infinite_ammo: bool = false) -> void:
	if weapon_label != null:
		weapon_label.text = weapon_name.to_upper()
	update_ammo(mag_ammo, reserve_ammo, infinite_ammo)


func update_ammo(mag_ammo: int, reserve_ammo: int, infinite_ammo: bool = false) -> void:
	if ammo_label != null:
		if infinite_ammo:
			ammo_label.text = "∞"
			ammo_label.modulate = Color.WHITE
			if reserve_label != null:
				reserve_label.text = ""
		else:
			ammo_label.text = "%d" % mag_ammo
			ammo_label.modulate = ProTacticalTheme.ACCENT_DANGER if mag_ammo <= 0 else Color.WHITE
			if reserve_label != null:
				reserve_label.text = "|  %d" % reserve_ammo


func update_grenades(flash_cnt: int, smoke_cnt: int, he_cnt: int, active_kind: int) -> void:
	if grenade_label != null:
		var f_s := "[F:%d]" % flash_cnt if active_kind == 0 else "F:%d" % flash_cnt
		var s_s := "[S:%d]" % smoke_cnt if active_kind == 1 else "S:%d" % smoke_cnt
		var h_s := "[HE:%d]" % he_cnt if active_kind == 2 else "HE:%d" % he_cnt
		grenade_label.text = "4  %s  %s  %s" % [f_s, s_s, h_s]


func update_slot_strip(slots: Array, active_idx: int, _active_nade: int, holding_nade: bool) -> void:
	if slot_strip_box == null:
		return
	for child in slot_strip_box.get_children():
		child.queue_free()

	for entry_v in slots:
		var entry := entry_v as Dictionary
		var slot_num: int = entry.get("slot", 1) as int
		var wname: String = str(entry.get("name", "—"))
		var present: bool = entry.get("present", false) as bool
		var is_active: bool = (holding_nade and slot_num == 4) or (not holding_nade and (slot_num - 1) == active_idx)

		var row := PanelContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg := Color(0.11, 0.17, 0.25, 0.90) if is_active else Color(0.055, 0.071, 0.094, 0.68)
		var border := ProTacticalTheme.ACCENT_CT if is_active else ProTacticalTheme.BORDER_SUBTLE
		row.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(bg, border, 4, 1 if is_active else 1))

		var margin := MarginContainer.new()
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_left", 8)
		margin.add_theme_constant_override("margin_right", 8)
		margin.add_theme_constant_override("margin_top", 2)
		margin.add_theme_constant_override("margin_bottom", 2)
		row.add_child(margin)

		var hbox := HBoxContainer.new()
		hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_theme_constant_override("separation", 6)
		margin.add_child(hbox)

		var key_lbl := Label.new()
		key_lbl.text = "%d" % slot_num
		key_lbl.add_theme_font_size_override("font_size", 11)
		key_lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_CT if is_active else ProTacticalTheme.TEXT_MUTED)
		hbox.add_child(key_lbl)

		var name_lbl := Label.new()
		name_lbl.text = wname.to_upper()
		name_lbl.add_theme_font_size_override("font_size", 11)
		var col := Color.WHITE if is_active else (Color(0.75, 0.80, 0.88, 0.85) if present else Color(0.45, 0.48, 0.54, 0.55))
		name_lbl.add_theme_color_override("font_color", col)
		hbox.add_child(name_lbl)

		slot_strip_box.add_child(row)


func set_reloading(is_reloading: bool) -> void:
	if reload_label != null:
		reload_label.visible = is_reloading


func set_scope_level(level: int) -> void:
	_scope_level = level
	if scope_overlay != null:
		scope_overlay.visible = level > 0
	if crosshair_root != null:
		crosshair_root.visible = level == 0


func set_crosshair_spread(spread_radians: float) -> void:
	var pixel_expansion: float = spread_radians * 420.0
	_target_gap = clampf(base_crosshair_gap + pixel_expansion, base_crosshair_gap, max_crosshair_gap)


func trigger_flashbang(intensity: float) -> void:
	_flash_alpha = clampf(maxf(_flash_alpha, intensity), 0.0, 1.0)


func show_damage_direction(angle_rad: float) -> void:
	var fwd := cos(angle_rad)
	var right := sin(angle_rad)
	if fwd > 0.25:
		_dmg_alpha_top = clampf(maxf(_dmg_alpha_top, fwd * 0.72), 0.0, 0.75)
	if fwd < -0.25:
		_dmg_alpha_bottom = clampf(maxf(_dmg_alpha_bottom, -fwd * 0.72), 0.0, 0.75)
	if right > 0.25:
		_dmg_alpha_right = clampf(maxf(_dmg_alpha_right, right * 0.72), 0.0, 0.75)
	if right < -0.25:
		_dmg_alpha_left = clampf(maxf(_dmg_alpha_left, -right * 0.72), 0.0, 0.75)


func set_interaction_prompt(text: String) -> void:
	_has_c4_prompt = text.contains("C4")
	if prompt_label != null:
		prompt_label.text = text
		prompt_label.visible = text != ""
	if prompt_panel != null:
		prompt_panel.visible = text != ""


func clear_interaction_prompt_if_not_c4() -> void:
	if not _has_c4_prompt:
		if prompt_panel != null:
			prompt_panel.visible = false
		if prompt_label != null:
			prompt_label.visible = false


func set_c4_progress(active: bool, title: String, ratio: float) -> void:
	_has_c4_prompt = active
	if c4_box != null:
		c4_box.visible = active
	if c4_label != null:
		c4_label.text = title
	if c4_bar != null:
		c4_bar.value = clampf(ratio * 100.0, 0.0, 100.0)


func update_round_state(ct_score: int, t_score: int, time_left: float, bomb_planted: bool) -> void:
	_c4_planted_pulse = bomb_planted
	var secs := maxi(ceili(time_left), 0)
	var mins := secs / 60
	var rem := secs % 60
	if ct_score_label != null and t_score_label != null and timer_label != null:
		ct_score_label.text = "%d" % ct_score
		t_score_label.text = "%d" % t_score
		if bomb_planted:
			timer_label.text = "C4  %d:%02d" % [mins, rem]
		else:
			timer_label.text = "%d:%02d" % [mins, rem]
			timer_label.modulate = Color.WHITE
	elif round_score_label != null:
		round_score_label.text = "CT %d | %s%d:%02d | %d T" % [ct_score, "C4 " if bomb_planted else "", mins, rem, t_score]


func show_round_banner(title: String, subtitle: String) -> void:
	if round_banner != null:
		round_banner.visible = true
	if round_banner_title != null:
		round_banner_title.text = title
		if title.contains("CT"):
			round_banner_title.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_CT)
		elif title.contains("TERROR") or title.contains("PLANTED"):
			round_banner_title.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_T)
		else:
			round_banner_title.add_theme_color_override("font_color", Color.WHITE)
	if round_banner_sub != null:
		round_banner_sub.text = subtitle
	_banner_timer = 3.2


func hide_round_banner() -> void:
	_banner_timer = 0.0
	if round_banner != null:
		round_banner.visible = false


func add_killfeed_entry(killer: String, weapon_name: String, is_headshot: bool, victim: String) -> void:
	if killfeed_box == null:
		return

	while _killfeed_entries.size() >= max_killfeed_entries:
		var oldest_item: Dictionary = _killfeed_entries.pop_front()
		var old_node := oldest_item["node"] as Control
		if is_instance_valid(old_node):
			killfeed_box.remove_child(old_node)
			old_node.queue_free()

	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size_flags_horizontal = Control.SIZE_SHRINK_END
	var border := Color(0.95, 0.28, 0.28, 0.8) if is_headshot else ProTacticalTheme.BORDER_SUBTLE
	card.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.05, 0.068, 0.092, 0.86), border, 5, 1))

	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 4)
	m.add_theme_constant_override("margin_bottom", 4)
	card.add_child(m)

	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 6)
	m.add_child(hbox)

	var killer_lbl := Label.new()
	killer_lbl.text = killer
	killer_lbl.add_theme_font_size_override("font_size", 13)
	killer_lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_CT if killer == "You" else ProTacticalTheme.ACCENT_T)
	hbox.add_child(killer_lbl)

	var weap_lbl := Label.new()
	weap_lbl.text = "[%s]" % weapon_name
	weap_lbl.add_theme_font_size_override("font_size", 12)
	weap_lbl.add_theme_color_override("font_color", Color(0.76, 0.80, 0.88))
	hbox.add_child(weap_lbl)

	if is_headshot:
		var hs_lbl := Label.new()
		hs_lbl.text = "⊕"
		hs_lbl.add_theme_font_size_override("font_size", 13)
		hs_lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_DANGER)
		hbox.add_child(hs_lbl)

	var vic_lbl := Label.new()
	vic_lbl.text = victim
	vic_lbl.add_theme_font_size_override("font_size", 13)
	vic_lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_CT if victim == "You" else ProTacticalTheme.ACCENT_T)
	hbox.add_child(vic_lbl)

	killfeed_box.add_child(card)
	# Subtle slide-in from right using modulate & horizontal offset via tween.
	card.modulate = Color(1, 1, 1, 0)
	var tw := create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	_killfeed_entries.append({"node": card, "ttl": killfeed_lifetime})


func log_damage(damage: int, is_headshot: bool) -> void:
	_trigger_hitmarker(is_headshot)
	_append_damage_badge(damage, "HEADSHOT -%d" % damage if is_headshot else "HIT -%d" % damage, is_headshot)


func show_hitmarker_feedback(damage: int, is_headshot: bool, is_backstab: bool) -> void:
	_trigger_hitmarker(is_headshot or is_backstab)
	if is_backstab:
		_append_damage_badge(damage, "BACKSTAB -%d" % damage, true)


func _trigger_hitmarker(is_crit: bool) -> void:
	_hitmarker_timer = 0.16
	_hitmarker_is_crit = is_crit
	if hitmarker_root != null:
		var col := Color(0.98, 0.25, 0.25, 1.0) if is_crit else Color(0.96, 0.98, 1.0, 0.95)
		for c in hitmarker_root.get_children():
			if c is ColorRect:
				(c as ColorRect).color = col


func _append_damage_badge(_damage: int, msg: String, is_crit: bool) -> void:
	if damage_log_box == null:
		return

	while _damage_entries.size() >= max_damage_log_entries:
		var oldest_entry: Dictionary = _damage_entries.pop_front()
		var oldest_node := oldest_entry["node"] as Control
		if is_instance_valid(oldest_node):
			damage_log_box.remove_child(oldest_node)
			oldest_node.queue_free()

	var entry := Label.new()
	entry.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	entry.text = msg
	entry.add_theme_font_size_override("font_size", 15 if is_crit else 13)
	entry.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_DANGER if is_crit else Color(0.98, 0.86, 0.44))
	entry.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	entry.add_theme_constant_override("outline_size", 3)
	damage_log_box.add_child(entry)
	_damage_entries.append({"node": entry, "ttl": damage_log_lifetime})


func _update_timed_nodes(entries: Array[Dictionary], delta: float) -> void:
	for i in range(entries.size() - 1, -1, -1):
		var item: Dictionary = entries[i]
		var n := item["node"] as Control
		var ttl: float = (item["ttl"] as float) - delta
		if not is_instance_valid(n) or ttl <= 0.0:
			if is_instance_valid(n):
				n.queue_free()
			entries.remove_at(i)
		else:
			item["ttl"] = ttl
			if ttl < 0.7:
				n.modulate.a = clampf(ttl / 0.7, 0.0, 1.0)


func _update_reward_popups(delta: float) -> void:
	for i in range(_reward_popups.size() - 1, -1, -1):
		var p: Dictionary = _reward_popups[i]
		var lbl := p["node"] as Label
		var ttl: float = (p["ttl"] as float) - delta
		if not is_instance_valid(lbl) or ttl <= 0.0:
			if is_instance_valid(lbl):
				lbl.queue_free()
			_reward_popups.remove_at(i)
		else:
			p["ttl"] = ttl
			lbl.position.y -= 28.0 * delta
			lbl.modulate.a = clampf(ttl / 0.6, 0.0, 1.0)


func _build_hitmarker_ticks() -> void:
	if hitmarker_root == null or hitmarker_root.get_child_count() > 0:
		return
	var angles: Array[float] = [45.0, 135.0, 225.0, 315.0]
	for deg in angles:
		var rad := deg_to_rad(deg)
		var dir := Vector2(cos(rad), sin(rad))
		var tick := ColorRect.new()
		tick.size = Vector2(7.0, 2.0)
		tick.pivot_offset = Vector2(0.0, 1.0)
		tick.position = dir * 6.0 - Vector2(0.0, 1.0)
		tick.rotation = rad
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.color = Color.WHITE
		hitmarker_root.add_child(tick)


func _apply_tactical_panels() -> void:
	var dark_panel := ProTacticalTheme.make_panel_style(Color(0.055, 0.071, 0.094, 0.78), ProTacticalTheme.BORDER_SUBTLE, 7, 1)
	if top_panel != null:
		top_panel.add_theme_stylebox_override("panel", dark_panel)
	if ct_badge != null:
		ct_badge.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.14, 0.30, 0.46, 0.85), ProTacticalTheme.ACCENT_CT, 5, 1))
	if t_badge != null:
		t_badge.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.42, 0.28, 0.11, 0.85), ProTacticalTheme.ACCENT_T, 5, 1))
	if left_panel != null:
		left_panel.add_theme_stylebox_override("panel", dark_panel)
	if ammo_panel != null:
		ammo_panel.add_theme_stylebox_override("panel", dark_panel)
	if money_panel != null:
		money_panel.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.055, 0.071, 0.094, 0.78), Color(0.24, 0.55, 0.36, 0.45), 6, 1))
	if help_pill != null:
		help_pill.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.055, 0.071, 0.094, 0.68), ProTacticalTheme.BORDER_SUBTLE, 5, 1))
	if help_panel != null:
		help_panel.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.055, 0.071, 0.094, 0.88), ProTacticalTheme.BORDER_ACTIVE, 7, 1))
	if prompt_panel != null:
		prompt_panel.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.06, 0.08, 0.11, 0.84), ProTacticalTheme.ACCENT_T, 6, 1))
	if round_banner != null:
		round_banner.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.05, 0.065, 0.09, 0.90), ProTacticalTheme.BORDER_ACTIVE, 8, 1))
	if hp_bar != null:
		hp_bar.add_theme_stylebox_override("background", ProTacticalTheme.make_panel_style(Color(0.14, 0.17, 0.22, 0.85), Color(0, 0, 0, 0), 3, 0))
		hp_bar.add_theme_stylebox_override("fill", ProTacticalTheme.make_panel_style(Color(0.88, 0.93, 0.98), Color(0, 0, 0, 0), 3, 0))


func _apply_crosshair_style() -> void:
	for line in [top_line, bottom_line, left_line, right_line]:
		if line != null:
			line.color = crosshair_color
			line.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _update_crosshair_geometry(gap: float) -> void:
	var half_t: float = crosshair_line_thickness * 0.5
	var length: float = crosshair_line_length

	if top_line != null:
		top_line.position = Vector2(-half_t, -gap - length)
		top_line.size = Vector2(crosshair_line_thickness, length)
	if bottom_line != null:
		bottom_line.position = Vector2(-half_t, gap)
		bottom_line.size = Vector2(crosshair_line_thickness, length)
	if left_line != null:
		left_line.position = Vector2(-gap - length, -half_t)
		left_line.size = Vector2(length, crosshair_line_thickness)
	if right_line != null:
		right_line.position = Vector2(gap, -half_t)
		right_line.size = Vector2(length, crosshair_line_thickness)


func _format_cash(val: int) -> String:
	var s := str(val)
	if s.length() <= 3:
		return s
	var split := s.length() - 3
	return s.substr(0, split) + "," + s.substr(split)
