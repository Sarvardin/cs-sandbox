class_name Scoreboard
extends CanvasLayer
## Pro Tactical Tab Scoreboard split into Counter-Terrorists and Terrorists sections
## with columns: ИГРОК | K | D | A | $ | СТАТУС and highlighted player row.

@onready var window_panel: PanelContainer = $PanelRoot/Center/Window
@onready var ct_header_panel: PanelContainer = $PanelRoot/Center/Window/Margin/VBox/CTHeader
@onready var t_header_panel: PanelContainer = $PanelRoot/Center/Window/Margin/VBox/THeader
@onready var ct_rows: VBoxContainer = $PanelRoot/Center/Window/Margin/VBox/CTRows
@onready var t_rows: VBoxContainer = $PanelRoot/Center/Window/Margin/VBox/TRows


func _ready() -> void:
	visible = false
	_apply_tactical_styles()


func update_rows(rows: Array[Dictionary]) -> void:
	if ct_rows == null or t_rows == null:
		return
	for c in ct_rows.get_children():
		c.queue_free()
	for c in t_rows.get_children():
		c.queue_free()

	for r in rows:
		var team: String = str(r.get("team", "T"))
		var target_box := ct_rows if team == "CT" else t_rows
		target_box.add_child(_build_player_row(r, team))


func _build_player_row(r: Dictionary, team: String) -> Control:
	var p_name: String = str(r.get("name", ""))
	var is_local: bool = (p_name == "You")
	var alive: bool = r.get("alive", true) as bool

	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := Color(0.10, 0.16, 0.24, 0.90) if is_local else Color(0.075, 0.095, 0.13, 0.72)
	var border := ProTacticalTheme.ACCENT_CT if is_local else ProTacticalTheme.BORDER_SUBTLE
	card.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(bg, border, 5, 1))
	if not alive:
		card.modulate = Color(0.75, 0.75, 0.80, 0.65)

	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 5)
	m.add_theme_constant_override("margin_bottom", 5)
	card.add_child(m)

	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 10)
	m.add_child(hbox)

	var base_col := ProTacticalTheme.ACCENT_CT if team == "CT" else ProTacticalTheme.ACCENT_T
	if is_local:
		base_col = Color(0.85, 0.94, 1.0)

	_add_cell(hbox, p_name + ("  [ВЫ]" if is_local else ""), 230, HORIZONTAL_ALIGNMENT_LEFT, base_col)
	_add_cell(hbox, str(r.get("kills", 0)), 52, HORIZONTAL_ALIGNMENT_CENTER, Color.WHITE)
	_add_cell(hbox, str(r.get("deaths", 0)), 52, HORIZONTAL_ALIGNMENT_CENTER, Color(0.85, 0.88, 0.94))
	_add_cell(hbox, str(r.get("assists", 0)), 52, HORIZONTAL_ALIGNMENT_CENTER, ProTacticalTheme.TEXT_MUTED)
	_add_cell(hbox, "$%d" % int(r.get("money", 0)), 100, HORIZONTAL_ALIGNMENT_RIGHT, ProTacticalTheme.ACCENT_MONEY)
	_add_cell(hbox, "ALIVE" if alive else "DEAD", 86, HORIZONTAL_ALIGNMENT_RIGHT, ProTacticalTheme.ACCENT_MONEY if alive else ProTacticalTheme.ACCENT_DANGER)

	return card


func _add_cell(parent: HBoxContainer, txt: String, min_w: float, align: HorizontalAlignment, col: Color) -> void:
	var lbl := Label.new()
	lbl.text = txt
	lbl.custom_minimum_size = Vector2(min_w, 22)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL if min_w >= 200 else Control.SIZE_SHRINK_END
	lbl.horizontal_alignment = align
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_font_size_override("font_size", 14)
	parent.add_child(lbl)


func _apply_tactical_styles() -> void:
	if window_panel != null:
		window_panel.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.048, 0.063, 0.086, 0.92), ProTacticalTheme.BORDER_ACTIVE, 8, 1))
	if ct_header_panel != null:
		ct_header_panel.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.11, 0.22, 0.34, 0.82), ProTacticalTheme.ACCENT_CT, 5, 1))
	if t_header_panel != null:
		t_header_panel.add_theme_stylebox_override("panel", ProTacticalTheme.make_panel_style(Color(0.32, 0.21, 0.09, 0.82), ProTacticalTheme.ACCENT_T, 5, 1))
