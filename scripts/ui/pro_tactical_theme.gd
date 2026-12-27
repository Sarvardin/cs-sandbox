class_name ProTacticalTheme
extends RefCounted
## Programmatic CS2-inspired tactical minimal UI theme generator & styler.

const BG_DARK := Color(0.055, 0.071, 0.094, 0.80)      # #0E1218
const BG_CARD := Color(0.082, 0.106, 0.141, 0.88)
const BG_CARD_HOVER := Color(0.125, 0.165, 0.220, 0.94)
const BG_CARD_PRESSED := Color(0.160, 0.220, 0.300, 0.96)
const BG_DISABLED := Color(0.050, 0.060, 0.078, 0.55)
const BORDER_SUBTLE := Color(0.68, 0.78, 0.92, 0.18)
const BORDER_ACTIVE := Color(0.45, 0.76, 1.0, 0.65)
const ACCENT_CT := Color(0.45, 0.76, 1.0, 1.0)
const ACCENT_T := Color(0.96, 0.68, 0.26, 1.0)
const ACCENT_DANGER := Color(0.94, 0.26, 0.26, 1.0)
const ACCENT_MONEY := Color(0.40, 0.86, 0.56, 1.0)
const TEXT_PRIMARY := Color(0.93, 0.95, 0.98, 1.0)
const TEXT_MUTED := Color(0.62, 0.69, 0.79, 0.92)


static func make_panel_style(bg: Color = BG_DARK, border: Color = BORDER_SUBTLE, radius: int = 7, border_w: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.32)
	sb.shadow_size = 6
	return sb


static func make_button_style(bg: Color, border: Color, radius: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


static func build_theme() -> Theme:
	var t := Theme.new()

	t.set_stylebox("panel", "PanelContainer", make_panel_style(BG_DARK, BORDER_SUBTLE, 7, 1))

	t.set_stylebox("normal", "Button", make_button_style(BG_CARD, BORDER_SUBTLE, 6))
	t.set_stylebox("hover", "Button", make_button_style(BG_CARD_HOVER, BORDER_ACTIVE, 6))
	t.set_stylebox("pressed", "Button", make_button_style(BG_CARD_PRESSED, ACCENT_CT, 6))
	t.set_stylebox("disabled", "Button", make_button_style(BG_DISABLED, Color(0.4, 0.45, 0.5, 0.10), 6))
	t.set_stylebox("focus", "Button", make_button_style(BG_CARD_HOVER, BORDER_ACTIVE, 6))

	t.set_color("font_color", "Button", TEXT_PRIMARY)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", ACCENT_CT)
	t.set_color("font_disabled_color", "Button", Color(0.48, 0.52, 0.58, 0.6))

	t.set_color("font_color", "Label", TEXT_PRIMARY)
	t.set_color("font_shadow_color", "Label", Color(0.0, 0.0, 0.0, 0.65))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.04, 0.05, 0.07, 0.85)
	bar_bg.set_corner_radius_all(4)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = ACCENT_CT
	bar_fill.set_corner_radius_all(4)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)

	var slider_bg := StyleBoxFlat.new()
	slider_bg.bg_color = Color(0.14, 0.18, 0.24, 0.9)
	slider_bg.set_corner_radius_all(3)
	slider_bg.content_margin_top = 3.0
	slider_bg.content_margin_bottom = 3.0
	var slider_fill := StyleBoxFlat.new()
	slider_fill.bg_color = ACCENT_CT
	slider_fill.set_corner_radius_all(3)
	t.set_stylebox("slider", "HSlider", slider_bg)
	t.set_stylebox("grabber_area", "HSlider", slider_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", slider_fill)

	return t
