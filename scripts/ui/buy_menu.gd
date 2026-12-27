class_name BuyMenu
extends CanvasLayer
## Pro Tactical CS2 Buy & Skins Modal (B = Shop Tab, K = Skins Tab):
## - Header: Tabs (МАГАЗИН / СКИНЫ), Balance, Armor Badge, Economy Mode Toggle
## - 4 Categorized Columns: ПISTOЛЕТЫ, ВИНТОВКИ, СНАРЯЖЕНИЕ, ГРАНАТЫ
## - Item cards with hover states, price, 3 stat mini-bars, В РУКАХ/КУПЛЕНО status, unaffordable dim
## - Integrated Skins grid with live visual preview swatches

signal weapon_purchased(weapon_data: WeaponData)
signal grenade_purchased(grenade_data: WeaponData)
signal gear_purchased(kind: String)
signal skin_selected(preset_name: String, material: StandardMaterial3D)
signal menu_toggled(is_open: bool)

const SFX_BUY: AudioStream = preload("res://assets/audio/ui_buy.wav")

const SKIN_PREVIEW: Dictionary = {
	"Default": [Color(0.28, 0.30, 0.34), Color(0.50, 0.34, 0.22)],
	"Asiimov": [Color(0.95, 0.95, 0.96), Color(0.96, 0.42, 0.06)],
	"Redline": [Color(0.11, 0.12, 0.14), Color(0.86, 0.10, 0.12)],
	"Fade": [Color(0.32, 0.24, 0.88), Color(0.96, 0.65, 0.22)],
	"Gold": [Color(0.96, 0.76, 0.22), Color(0.68, 0.48, 0.10)],
	"Carbon": [Color(0.10, 0.11, 0.12), Color(0.22, 0.24, 0.28)],
}

@export var pistol_items: Array[WeaponData] = []
@export var rifle_items: Array[WeaponData] = []
@export var grenade_items: Array[WeaponData] = []

var economy: EconomyManager
var _is_open: bool = false
var _active_tab: int = 0
var _active_weapon_name: String = ""
var _selected_skin_name: String = "Default"
var _buy_sfx: AudioStreamPlayer

@onready var window_panel: PanelContainer = $PanelRoot/Center/Window
@onready var shop_tab_btn: Button = $PanelRoot/Center/Window/Margin/VBox/Header/TabBar/ShopTabBtn
@onready var skins_tab_btn: Button = $PanelRoot/Center/Window/Margin/VBox/Header/TabBar/SkinsTabBtn
@onready var balance_label: Label = $PanelRoot/Center/Window/Margin/VBox/Header/BalanceLabel
@onready var armor_status_label: Label = $PanelRoot/Center/Window/Margin/VBox/Header/ArmorStatusLabel
@onready var mode_button: Button = $PanelRoot/Center/Window/Margin/VBox/Header/ModeButton
@onready var columns_container: HBoxContainer = $PanelRoot/Center/Window/Margin/VBox/Columns
@onready var skins_view: VBoxContainer = $PanelRoot/Center/Window/Margin/VBox/SkinsView
@onready var skins_weapon_label: Label = $PanelRoot/Center/Window/Margin/VBox/SkinsView/SkinsHeaderLabel
@onready var skins_grid: GridContainer = $PanelRoot/Center/Window/Margin/VBox/SkinsView/SkinsGrid
@onready var pistols_box: VBoxContainer = $PanelRoot/Center/Window/Margin/VBox/Columns/PistolsCol/Items
@onready var rifles_box: VBoxContainer = $PanelRoot/Center/Window/Margin/VBox/Columns/RiflesCol/Items
@onready var gear_box: VBoxContainer = $PanelRoot/Center/Window/Margin/VBox/Columns/GearCol/Items
@onready var grenades_box: VBoxContainer = $PanelRoot/Center/Window/Margin/VBox/Columns/GrenadesCol/Items
@onready var close_button: Button = $PanelRoot/Center/Window/Margin/VBox/Footer/CloseButton

var _card_entries: Array[Dictionary] = []
var _skin_buttons: Dictionary = {}


func _ready() -> void:
	visible = false
	_buy_sfx = AudioStreamPlayer.new()
	_buy_sfx.stream = SFX_BUY
	add_child(_buy_sfx)

	_apply_window_style()
	if mode_button != null:
		mode_button.pressed.connect(_on_mode_button_pressed)
	if close_button != null:
		close_button.pressed.connect(close_menu)
	if shop_tab_btn != null:
		shop_tab_btn.pressed.connect(func() -> void: _switch_tab(0))
	if skins_tab_btn != null:
		skins_tab_btn.pressed.connect(func() -> void: _switch_tab(1))

	_populate_buttons()
	_populate_skins_grid()
	_switch_tab(0)


func setup(econ: EconomyManager) -> void:
	economy = econ
	if economy != null:
		if not economy.money_changed.is_connected(_on_money_changed):
			economy.money_changed.connect(_on_money_changed)
		if not economy.economy_mode_changed.is_connected(_on_mode_changed):
			economy.economy_mode_changed.connect(_on_mode_changed)
		if not economy.armor_changed.is_connected(_on_armor_changed):
			economy.armor_changed.connect(_on_armor_changed)
	_refresh_ui()


func toggle_menu() -> void:
	if _is_open:
		close_menu()
	else:
		open_menu()


func toggle_tab(tab_idx: int, weapon_name: String = "") -> void:
	if weapon_name != "":
		_active_weapon_name = weapon_name
	if _is_open and _active_tab == tab_idx:
		close_menu()
	else:
		_switch_tab(tab_idx)
		open_menu()


func open_menu() -> void:
	_is_open = true
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh_ui()
	menu_toggled.emit(true)


func close_menu() -> void:
	if not _is_open:
		return
	_is_open = false
	visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	menu_toggled.emit(false)


func is_open() -> bool:
	return _is_open


func _switch_tab(tab_idx: int) -> void:
	_active_tab = clampi(tab_idx, 0, 1)
	if columns_container != null:
		columns_container.visible = (_active_tab == 0)
	if skins_view != null:
		skins_view.visible = (_active_tab == 1)
	_style_tab_buttons()
	_refresh_ui()


func _populate_buttons() -> void:
	_card_entries.clear()
	_clear_box(pistols_box)
	for w in pistol_items:
		if w != null:
			_add_weapon_card(pistols_box, w, false)

	_clear_box(rifles_box)
	for w in rifle_items:
		if w != null:
			_add_weapon_card(rifles_box, w, false)

	_clear_box(grenades_box)
	for g in grenade_items:
		if g != null:
			_add_weapon_card(grenades_box, g, true)

	_clear_box(gear_box)
	_add_gear_card(gear_box, "Kevlar Vest", 650, "Защита корпуса от пуль", 0.72, "kevlar")
	_add_gear_card(gear_box, "Kevlar + Helmet", 1000, "Защита корпуса + головы", 1.0, "helmet")


func _add_weapon_card(box: VBoxContainer, data: WeaponData, is_nade: bool) -> void:
	if box == null:
		return
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 76 if not is_nade else 60)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_style_card_button(btn, true, false)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 7)
	margin.add_theme_constant_override("margin_bottom", 7)
	btn.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(top_row)

	var name_lbl := Label.new()
	name_lbl.text = data.weapon_name
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	top_row.add_child(name_lbl)

	var status_lbl := Label.new()
	status_lbl.text = ""
	status_lbl.add_theme_font_size_override("font_size", 10)
	status_lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_CT)
	top_row.add_child(status_lbl)

	var price_lbl := Label.new()
	price_lbl.text = "  $%d" % data.price
	price_lbl.add_theme_font_size_override("font_size", 14)
	price_lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_MONEY)
	top_row.add_child(price_lbl)

	if not is_nade:
		var dmg_norm := clampf(data.damage / 115.0, 0.1, 1.0)
		var rof_norm := clampf(data.fire_rate / 10.5, 0.08, 1.0)
		var acc_norm := clampf(1.0 - (data.base_spread / 0.0025), 0.18, 1.0)
		_add_stat_row(vbox, "УРОН", dmg_norm, Color(0.95, 0.56, 0.34))
		_add_stat_row(vbox, "ТЕМП", rof_norm, ProTacticalTheme.ACCENT_CT)
		_add_stat_row(vbox, "ТОЧН", acc_norm, ProTacticalTheme.ACCENT_MONEY)
	else:
		var sub := Label.new()
		sub.text = "Слот 4 · Тактическая граната"
		sub.add_theme_font_size_override("font_size", 11)
		sub.add_theme_color_override("font_color", ProTacticalTheme.TEXT_MUTED)
		vbox.add_child(sub)

	if is_nade:
		btn.pressed.connect(_on_buy_grenade.bind(data))
	else:
		btn.pressed.connect(_on_buy_weapon.bind(data))

	box.add_child(btn)
	_card_entries.append({
		"button": btn,
		"price": data.price,
		"weapon": data,
		"is_nade": is_nade,
		"gear_kind": "",
		"status_label": status_lbl,
		"price_label": price_lbl,
	})


func _add_gear_card(box: VBoxContainer, title: String, price: int, desc: String, prot_ratio: float, gear_kind: String) -> void:
	if box == null:
		return
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 72)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_card_button(btn, true, false)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	btn.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(top_row)

	var name_lbl := Label.new()
	name_lbl.text = title
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 14)
	top_row.add_child(name_lbl)

	var status_lbl := Label.new()
	status_lbl.text = ""
	status_lbl.add_theme_font_size_override("font_size", 10)
	status_lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_MONEY)
	top_row.add_child(status_lbl)

	var price_lbl := Label.new()
	price_lbl.text = "  $%d" % price
	price_lbl.add_theme_font_size_override("font_size", 14)
	price_lbl.add_theme_color_override("font_color", ProTacticalTheme.ACCENT_MONEY)
	top_row.add_child(price_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = desc
	desc_lbl.add_theme_font_size_override("font_size", 11)
	desc_lbl.add_theme_color_override("font_color", ProTacticalTheme.TEXT_MUTED)
	vbox.add_child(desc_lbl)

	_add_stat_row(vbox, "ЗАЩ", prot_ratio, Color(0.45, 0.85, 0.98))

	if gear_kind == "kevlar":
		btn.pressed.connect(_on_buy_kevlar)
	else:
		btn.pressed.connect(_on_buy_kevlar_helmet)

	box.add_child(btn)
	_card_entries.append({
		"button": btn,
		"price": price,
		"weapon": null,
		"is_nade": false,
		"gear_kind": gear_kind,
		"status_label": status_lbl,
		"price_label": price_lbl,
	})


func _add_stat_row(parent: VBoxContainer, label_txt: String, ratio: float, fill_col: Color) -> void:
	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 6)
	parent.add_child(hbox)

	var lbl := Label.new()
	lbl.text = label_txt
	lbl.custom_minimum_size = Vector2(36, 0)
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color", ProTacticalTheme.TEXT_MUTED)
	hbox.add_child(lbl)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 5)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.max_value = 1.0
	bar.value = clampf(ratio, 0.05, 1.0)
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", ProTacticalTheme.make_panel_style(Color(0.14, 0.17, 0.22, 0.9), Color(0, 0, 0, 0), 2, 0))
	bar.add_theme_stylebox_override("fill", ProTacticalTheme.make_panel_style(fill_col, Color(0, 0, 0, 0), 2, 0))
	hbox.add_child(bar)


func _populate_skins_grid() -> void:
	if skins_grid == null:
		return
	for child in skins_grid.get_children():
		child.queue_free()
	_skin_buttons.clear()

	for sname in SkinPresets.get_preset_names():
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(260, 74)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var palette := SKIN_PREVIEW.get(sname, [Color.GRAY, Color.DARK_GRAY]) as Array
		var c1 := palette[0] as Color
		var c2 := palette[1] as Color

		var m := MarginContainer.new()
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		m.set_anchors_preset(Control.PRESET_FULL_RECT)
		m.add_theme_constant_override("margin_left", 12)
		m.add_theme_constant_override("margin_right", 12)
		m.add_theme_constant_override("margin_top", 10)
		m.add_theme_constant_override("margin_bottom", 10)
		btn.add_child(m)

		var hbox := HBoxContainer.new()
		hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_theme_constant_override("separation", 12)
		m.add_child(hbox)

		var sw_box := VBoxContainer.new()
		sw_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sw_box.custom_minimum_size = Vector2(44, 44)
		sw_box.add_theme_constant_override("separation", 0)
		hbox.add_child(sw_box)

		var top_sw := ColorRect.new()
		top_sw.color = c1
		top_sw.size_flags_vertical = Control.SIZE_EXPAND_FILL
		top_sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sw_box.add_child(top_sw)

		var bot_sw := ColorRect.new()
		bot_sw.color = c2
		bot_sw.size_flags_vertical = Control.SIZE_EXPAND_FILL
		bot_sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sw_box.add_child(bot_sw)

		var txt_col := VBoxContainer.new()
		txt_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		txt_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(txt_col)

		var title := Label.new()
		title.text = sname
		title.add_theme_font_size_override("font_size", 16)
		txt_col.add_child(title)

		var sub := Label.new()
		sub.text = "Заводской PBR-материал" if sname == "Default" else "Кастомная окраска корпуса"
		sub.add_theme_font_size_override("font_size", 11)
		sub.add_theme_color_override("font_color", ProTacticalTheme.TEXT_MUTED)
		txt_col.add_child(sub)

		btn.pressed.connect(_on_skin_card_pressed.bind(sname))
		skins_grid.add_child(btn)
		_skin_buttons[sname] = btn


func _on_skin_card_pressed(preset_name: String) -> void:
	_selected_skin_name = preset_name
	var mat := SkinPresets.get_material(preset_name)
	skin_selected.emit(preset_name, mat)
	_play_buy_sfx()
	_refresh_ui()


func _clear_box(box: VBoxContainer) -> void:
	if box == null:
		return
	for c in box.get_children():
		c.queue_free()


func _on_buy_weapon(data: WeaponData) -> void:
	if economy == null or not economy.spend(data.price):
		return
	_play_buy_sfx()
	weapon_purchased.emit(data)
	_refresh_ui()


func _on_buy_grenade(data: WeaponData) -> void:
	if economy == null or not economy.spend(data.price):
		return
	_play_buy_sfx()
	grenade_purchased.emit(data)
	_refresh_ui()


func _on_buy_kevlar() -> void:
	if economy != null and economy.buy_kevlar():
		_play_buy_sfx()
		gear_purchased.emit("kevlar")
		_refresh_ui()


func _on_buy_kevlar_helmet() -> void:
	if economy != null and economy.buy_kevlar_helmet():
		_play_buy_sfx()
		gear_purchased.emit("helmet")
		_refresh_ui()


func _on_mode_button_pressed() -> void:
	if economy != null:
		economy.toggle_economy_mode()
		_refresh_ui()


func _on_money_changed(_new_amount: int) -> void:
	_refresh_ui()


func _on_mode_changed(_is_sandbox: bool) -> void:
	_refresh_ui()


func _on_armor_changed(_armor_val: int, _helmet: bool) -> void:
	_refresh_ui()


func _refresh_ui() -> void:
	if economy == null:
		return

	if balance_label != null:
		balance_label.text = "$%d" % economy.money
	if armor_status_label != null:
		if economy.armor > 0:
			armor_status_label.text = "БРОНЯ: %d%s" % [economy.armor, " + ШЛЕМ" if economy.has_helmet else ""]
			armor_status_label.modulate = ProTacticalTheme.ACCENT_CT
		else:
			armor_status_label.text = "БЕЗ БРОНИ"
			armor_status_label.modulate = ProTacticalTheme.TEXT_MUTED
	if mode_button != null:
		mode_button.text = "РЕЖИМ: $16000 SANDBOX" if economy.is_sandbox_mode else "РЕЖИМ: $800 PISTOL"

	var owned_names := _collect_owned_weapon_names()
	var active_name := _get_current_weapon_name_live()
	if skins_weapon_label != null:
		skins_weapon_label.text = "ВЫБЕРИТЕ СКИН ДЛЯ:  %s" % (active_name.to_upper() if active_name != "" else "ОРУЖИЯ")

	for entry in _card_entries:
		var btn := entry["button"] as Button
		var price: int = entry["price"] as int
		var wdata := entry["weapon"] as WeaponData
		var gear_kind: String = str(entry["gear_kind"])
		var status_lbl := entry["status_label"] as Label
		var price_lbl := entry["price_label"] as Label

		var affordable := economy.can_afford(price)
		var is_owned := false
		var is_in_hand := false

		if wdata != null:
			is_in_hand = (active_name == wdata.weapon_name)
			is_owned = owned_names.has(wdata.weapon_name)
		elif gear_kind == "kevlar":
			is_owned = economy.armor >= 100
			affordable = affordable and not is_owned
		elif gear_kind == "helmet":
			is_owned = economy.armor >= 100 and economy.has_helmet
			var actual_cost := 350 if economy.armor >= 100 else price
			if price_lbl != null:
				price_lbl.text = "  $%d" % actual_cost
			affordable = economy.can_afford(actual_cost) and not is_owned

		if status_lbl != null:
			if is_in_hand:
				status_lbl.text = "В РУКАХ"
				status_lbl.modulate = ProTacticalTheme.ACCENT_CT
			elif is_owned:
				status_lbl.text = "КУПЛЕНО"
				status_lbl.modulate = ProTacticalTheme.ACCENT_MONEY
			else:
				status_lbl.text = ""

		if price_lbl != null:
			price_lbl.modulate = ProTacticalTheme.ACCENT_MONEY if affordable else ProTacticalTheme.ACCENT_DANGER

		btn.disabled = not affordable
		btn.modulate.a = 1.0 if (affordable or is_owned) else 0.50
		_style_card_button(btn, affordable, is_in_hand or is_owned)

	for sname_v in _skin_buttons.keys():
		var sname := str(sname_v)
		var sb := _skin_buttons[sname_v] as Button
		var active: bool = (sname == _selected_skin_name)
		_style_card_button(sb, true, active)


func _collect_owned_weapon_names() -> Array[String]:
	var names: Array[String] = []
	var player := get_parent()
	if player == null:
		return names
	var wm := player.get_node_or_null("WeaponManager") as WeaponManager
	if wm == null:
		return names
	for w in wm._slot_weapons:
		if w != null:
			names.append(w.weapon_name)
	for kind in wm._grenade_counts.keys():
		if (wm._grenade_counts[kind] as int) > 0:
			var gd := wm._grenade_catalog.get(kind, null) as WeaponData
			if gd != null:
				names.append(gd.weapon_name)
	return names


func _get_current_weapon_name_live() -> String:
	var player := get_parent()
	if player != null:
		var wm := player.get_node_or_null("WeaponManager") as WeaponManager
		if wm != null:
			var nm := wm.get_current_weapon_name()
			if nm != "":
				return nm
	return _active_weapon_name


func _style_tab_buttons() -> void:
	for pair: Array in [[shop_tab_btn, _active_tab == 0], [skins_tab_btn, _active_tab == 1]]:
		var btn := pair[0] as Button
		var active := pair[1] as bool
		if btn == null:
			continue
		var bg := Color(0.13, 0.22, 0.34, 0.96) if active else ProTacticalTheme.BG_CARD
		var border := ProTacticalTheme.ACCENT_CT if active else ProTacticalTheme.BORDER_SUBTLE
		btn.add_theme_stylebox_override("normal", ProTacticalTheme.make_button_style(bg, border, 5))
		btn.add_theme_stylebox_override("hover", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD_HOVER, ProTacticalTheme.ACCENT_CT, 5))


func _style_card_button(btn: Button, affordable: bool, highlighted: bool) -> void:
	var bg := Color(0.10, 0.14, 0.20, 0.94) if highlighted else (ProTacticalTheme.BG_CARD if affordable else ProTacticalTheme.BG_DISABLED)
	var border := ProTacticalTheme.ACCENT_CT if highlighted else ProTacticalTheme.BORDER_SUBTLE
	btn.add_theme_stylebox_override("normal", ProTacticalTheme.make_button_style(bg, border, 6))
	btn.add_theme_stylebox_override("hover", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD_HOVER, ProTacticalTheme.ACCENT_CT, 6))
	btn.add_theme_stylebox_override("pressed", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD_PRESSED, ProTacticalTheme.ACCENT_CT, 6))
	btn.add_theme_stylebox_override("disabled", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_DISABLED, Color(0.25, 0.28, 0.34, 0.35), 6))


func _apply_window_style() -> void:
	if window_panel != null:
		window_panel.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.055, 0.071, 0.094, 0.92), ProTacticalTheme.BORDER_ACTIVE, 8, 1))
	if mode_button != null:
		mode_button.add_theme_stylebox_override("normal", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD, ProTacticalTheme.BORDER_SUBTLE, 5))
		mode_button.add_theme_stylebox_override("hover", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD_HOVER, ProTacticalTheme.ACCENT_T, 5))
	if close_button != null:
		close_button.add_theme_stylebox_override("normal", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD, ProTacticalTheme.BORDER_SUBTLE, 5))
		close_button.add_theme_stylebox_override("hover", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD_HOVER, ProTacticalTheme.ACCENT_DANGER, 5))


func _play_buy_sfx() -> void:
	if _buy_sfx != null:
		_buy_sfx.play()
