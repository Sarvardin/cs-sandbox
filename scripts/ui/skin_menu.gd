class_name SkinMenu
extends CanvasLayer
## Live Weapon Skin Selector menu (toggled with K) applying procedural CS2-inspired finishes.

signal skin_selected(preset_name: String, material: StandardMaterial3D)
signal menu_toggled(is_open: bool)

var _is_open: bool = false

@onready var weapon_title_label: Label = $PanelRoot/Center/Window/Margin/VBox/WeaponTitle
@onready var presets_box: GridContainer = $PanelRoot/Center/Window/Margin/VBox/PresetsGrid
@onready var close_button: Button = $PanelRoot/Center/Window/Margin/VBox/CloseButton


func _ready() -> void:
	visible = false
	if close_button != null:
		close_button.pressed.connect(close_menu)
	_build_buttons()


func toggle_menu(current_weapon_name: String = "") -> void:
	if _is_open:
		close_menu()
	else:
		open_menu(current_weapon_name)


func open_menu(current_weapon_name: String = "") -> void:
	_is_open = true
	visible = true
	if weapon_title_label != null:
		weapon_title_label.text = "WEAPON SKINS — %s" % current_weapon_name
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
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


func select_preset(preset_name: String) -> void:
	var mat := SkinPresets.get_material(preset_name)
	skin_selected.emit(preset_name, mat)


func _build_buttons() -> void:
	if presets_box == null:
		return
	for c in presets_box.get_children():
		c.queue_free()

	for preset in SkinPresets.get_preset_names():
		var btn := Button.new()
		btn.text = preset
		btn.custom_minimum_size = Vector2(150, 48)
		btn.pressed.connect(_on_preset_pressed.bind(preset))
		presets_box.add_child(btn)


func _on_preset_pressed(preset_name: String) -> void:
	select_preset(preset_name)
