class_name PauseMenu
extends Control
## Tactical CS2-styled Pause Menu (Esc): Resume, Sensitivity, Crosshair tuning,
## Round Restart, and Exit Game.

signal sensitivity_changed(new_sensitivity: float)
signal crosshair_style_changed(length_px: float, color: Color)
signal restart_round_requested

const COLOR_PRESETS: Array[Dictionary] = [
	{"name": "GREEN", "color": Color(0.32, 0.96, 0.48, 0.95)},
	{"name": "CYAN", "color": Color(0.38, 0.88, 0.98, 0.95)},
	{"name": "WHITE", "color": Color(0.94, 0.96, 1.0, 0.95)},
	{"name": "AMBER", "color": Color(0.96, 0.72, 0.24, 0.95)},
	{"name": "RED", "color": Color(0.94, 0.34, 0.34, 0.95)},
]

var _sens_value: float = 0.0022
var _crosshair_length: float = 10.0
var _crosshair_color: Color = Color(0.32, 0.96, 0.48, 0.95)
var _suppress_signals: bool = false
var _color_buttons: Array[Button] = []

@onready var main_card: PanelContainer = $CenterContainer/MainCard
@onready var resume_btn: Button = $CenterContainer/MainCard/VBox/ResumeBtn
@onready var sens_slider: HSlider = $CenterContainer/MainCard/VBox/SettingsPanel/SettingsVBox/SensRow/SensSlider
@onready var sens_value_label: Label = $CenterContainer/MainCard/VBox/SettingsPanel/SettingsVBox/SensHeader/SensValueLabel
@onready var size_slider: HSlider = $CenterContainer/MainCard/VBox/SettingsPanel/SettingsVBox/SizeRow/SizeSlider
@onready var size_value_label: Label = $CenterContainer/MainCard/VBox/SettingsPanel/SettingsVBox/SizeHeader/SizeValueLabel
@onready var color_row: HBoxContainer = $CenterContainer/MainCard/VBox/SettingsPanel/SettingsVBox/ColorRow
@onready var restart_btn: Button = $CenterContainer/MainCard/VBox/ActionsRow/RestartBtn
@onready var quit_btn: Button = $CenterContainer/MainCard/VBox/ActionsRow/QuitBtn
@onready var settings_panel: PanelContainer = $CenterContainer/MainCard/VBox/SettingsPanel


func _ready() -> void:
	visible = false
	_apply_tactical_styling()
	_populate_color_buttons()

	if resume_btn != null:
		resume_btn.pressed.connect(close_menu)
	if restart_btn != null:
		restart_btn.pressed.connect(func() -> void:
			close_menu()
			restart_round_requested.emit()
		)
	if quit_btn != null:
		quit_btn.pressed.connect(func() -> void:
			get_tree().quit()
		)

	if sens_slider != null:
		sens_slider.min_value = 0.0005
		sens_slider.max_value = 0.0060
		sens_slider.step = 0.0001
		sens_slider.value = _sens_value
		sens_slider.value_changed.connect(_on_sens_slider_changed)
	_refresh_sens_label()

	if size_slider != null:
		size_slider.min_value = 5.0
		size_slider.max_value = 18.0
		size_slider.step = 1.0
		size_slider.value = _crosshair_length
		size_slider.value_changed.connect(_on_size_slider_changed)
	_refresh_size_label()


func is_open() -> bool:
	return visible


func open_menu() -> void:
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_menu() -> void:
	visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func toggle_menu() -> void:
	if visible:
		close_menu()
	else:
		open_menu()


func set_initial_sensitivity(val: float) -> void:
	_sens_value = clampf(val, 0.0005, 0.0060)
	_suppress_signals = true
	if sens_slider != null:
		sens_slider.value = _sens_value
	_suppress_signals = false
	_refresh_sens_label()


func get_crosshair_length() -> float:
	return _crosshair_length


func get_crosshair_color() -> Color:
	return _crosshair_color


func _on_sens_slider_changed(value: float) -> void:
	_sens_value = value
	_refresh_sens_label()
	if not _suppress_signals:
		sensitivity_changed.emit(_sens_value)


func _on_size_slider_changed(value: float) -> void:
	_crosshair_length = value
	_refresh_size_label()
	if not _suppress_signals:
		crosshair_style_changed.emit(_crosshair_length, _crosshair_color)


func _on_color_preset_clicked(idx: int) -> void:
	if idx < 0 or idx >= COLOR_PRESETS.size():
		return
	_crosshair_color = COLOR_PRESETS[idx]["color"] as Color
	_update_color_button_states()
	crosshair_style_changed.emit(_crosshair_length, _crosshair_color)


func _refresh_sens_label() -> void:
	if sens_value_label != null:
		var scale_factor := _sens_value / 0.0022
		sens_value_label.text = "%.2fx" % scale_factor


func _refresh_size_label() -> void:
	if size_value_label != null:
		size_value_label.text = "%d px" % roundi(_crosshair_length)


func _populate_color_buttons() -> void:
	if color_row == null:
		return
	for child in color_row.get_children():
		child.queue_free()
	_color_buttons.clear()

	for i in range(COLOR_PRESETS.size()):
		var preset := COLOR_PRESETS[i]
		var col := preset["color"] as Color
		var btn := Button.new()
		btn.text = str(preset["name"])
		btn.custom_minimum_size = Vector2(0, 32)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 11)
		btn.pressed.connect(_on_color_preset_clicked.bind(i))
		var swatch := ColorRect.new()
		swatch.color = col
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.set_anchors_preset(Control.PRESET_TOP_WIDE)
		swatch.offset_bottom = 3
		btn.add_child(swatch)
		color_row.add_child(btn)
		_color_buttons.append(btn)

	_update_color_button_states()


func _update_color_button_states() -> void:
	for i in range(_color_buttons.size()):
		var btn := _color_buttons[i]
		var col := COLOR_PRESETS[i]["color"] as Color
		var selected := col.is_equal_approx(_crosshair_color)
		var border := ProTacticalTheme.ACCENT_CT if selected else ProTacticalTheme.BORDER_SUBTLE
		var bg := Color(0.14, 0.20, 0.28, 0.96) if selected else ProTacticalTheme.BG_CARD
		btn.add_theme_stylebox_override("normal", ProTacticalTheme.make_button_style(bg, border, 5))
		btn.add_theme_stylebox_override("hover", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD_HOVER, ProTacticalTheme.ACCENT_CT, 5))
		btn.add_theme_stylebox_override("pressed", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD_PRESSED, ProTacticalTheme.ACCENT_CT, 5))


func _apply_tactical_styling() -> void:
	if main_card != null:
		main_card.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.055, 0.071, 0.094, 0.92), ProTacticalTheme.BORDER_ACTIVE, 8, 1))
	if settings_panel != null:
		settings_panel.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.08, 0.105, 0.14, 0.86), ProTacticalTheme.BORDER_SUBTLE, 6, 1))
	if resume_btn != null:
		resume_btn.add_theme_stylebox_override("normal", ProTacticalTheme.make_button_style(Color(0.12, 0.24, 0.36, 0.92), ProTacticalTheme.ACCENT_CT, 6))
		resume_btn.add_theme_stylebox_override("hover", ProTacticalTheme.make_button_style(Color(0.18, 0.34, 0.50, 0.96), Color(0.65, 0.86, 1.0, 0.9), 6))
		resume_btn.add_theme_stylebox_override("pressed", ProTacticalTheme.make_button_style(Color(0.09, 0.19, 0.29, 0.98), ProTacticalTheme.ACCENT_CT, 6))
	if restart_btn != null:
		restart_btn.add_theme_stylebox_override("normal", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD, ProTacticalTheme.ACCENT_T, 6))
		restart_btn.add_theme_stylebox_override("hover", ProTacticalTheme.make_button_style(ProTacticalTheme.BG_CARD_HOVER, Color(1.0, 0.78, 0.38, 0.9), 6))
	if quit_btn != null:
		quit_btn.add_theme_stylebox_override("normal", ProTacticalTheme.make_button_style(Color(0.16, 0.08, 0.10, 0.90), ProTacticalTheme.ACCENT_DANGER, 6))
		quit_btn.add_theme_stylebox_override("hover", ProTacticalTheme.make_button_style(Color(0.28, 0.11, 0.13, 0.95), Color(1.0, 0.42, 0.42, 0.95), 6))
