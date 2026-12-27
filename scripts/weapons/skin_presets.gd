class_name SkinPresets
extends RefCounted
## Procedural CS2-style weapon skin generator (Default, Asiimov, Redline, Fade, Gold, Carbon).

const PRESET_NAMES: Array[String] = [
	"Default",
	"Asiimov",
	"Redline",
	"Fade",
	"Gold",
	"Carbon",
]

static var _cache: Dictionary = {}


static func get_preset_names() -> Array[String]:
	return PRESET_NAMES


static func clear_cache() -> void:
	_cache.clear()


static func get_material(preset_name: String) -> StandardMaterial3D:
	if preset_name == "Default":
		return null
	if _cache.has(preset_name):
		return _cache[preset_name] as StandardMaterial3D

	var mat: StandardMaterial3D
	match preset_name:
		"Asiimov":
			mat = _build_asiimov()
		"Redline":
			mat = _build_redline()
		"Fade":
			mat = _build_fade()
		"Gold":
			mat = _build_gold()
		"Carbon":
			mat = _build_carbon()
		_:
			return null

	_cache[preset_name] = mat
	return mat


static func _build_asiimov() -> StandardMaterial3D:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			var diag := (x + y) % 64
			var c := Color(0.95, 0.95, 0.96)
			if diag >= 14 and diag < 34:
				c = Color(0.96, 0.42, 0.06)
			elif diag >= 34 and diag < 42:
				c = Color(0.11, 0.12, 0.14)
			elif y > 96 and (x % 32) < 16:
				c = Color(0.12, 0.12, 0.14)
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.metallic = 0.2
	mat.roughness = 0.35
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(2.4, 2.4, 2.4)
	return mat


static func _build_redline() -> StandardMaterial3D:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			var checker := ((x / 4) + (y / 4)) % 2
			var c := Color(0.08, 0.085, 0.095) if checker == 0 else Color(0.13, 0.135, 0.15)
			if abs(y - 64) <= 5 or ((x + y) % 64 >= 28 and (x + y) % 64 <= 32):
				c = Color(0.86, 0.10, 0.12)
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.metallic = 0.35
	mat.roughness = 0.32
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(2.4, 2.4, 2.4)
	return mat


static func _build_fade() -> StandardMaterial3D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(0.32, 0.24, 0.88),
		Color(0.88, 0.22, 0.65),
		Color(0.98, 0.72, 0.22),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0.0, 0.2)
	tex.fill_to = Vector2(1.0, 0.8)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.metallic = 0.88
	mat.roughness = 0.18
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(2.0, 2.0, 2.0)
	return mat


static func _build_gold() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.96, 0.76, 0.22)
	mat.metallic = 0.96
	mat.roughness = 0.16
	return mat


static func _build_carbon() -> StandardMaterial3D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var weave := ((x / 4) + (y / 4)) % 2
			var shade := 0.10 if weave == 0 else 0.17
			img.set_pixel(x, y, Color(shade, shade, shade + 0.01))
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.metallic = 0.45
	mat.roughness = 0.30
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(2.6, 2.6, 2.6)
	return mat
