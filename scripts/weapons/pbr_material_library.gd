class_name PBRMaterialLibrary
extends RefCounted
## Builds realistic PBR StandardMaterial3D materials (albedo + normal + roughness + metallic)
## by binding external textures if present in a weapon folder, or generating deterministic PBR maps.

const IMAGE_EXTS: Array[String] = ["png", "jpg", "jpeg", "tga", "webp"]

static var _mat_cache: Dictionary = {}


static func clear_cache() -> void:
	_mat_cache.clear()


static func enhance_fbx_mesh_surfaces(mi: MeshInstance3D, folder_hint: String = "") -> void:
	if mi == null or mi.mesh == null:
		return

	var folder_textures := _scan_folder_textures(folder_hint) if folder_hint != "" else {}

	for s in range(mi.mesh.get_surface_count()):
		var orig := mi.mesh.surface_get_material(s)
		# Never overwrite a surface that already carries its own valid albedo texture.
		if orig is StandardMaterial3D and (orig as StandardMaterial3D).albedo_texture != null:
			mi.set_surface_override_material(s, null)
			continue

		var mat_name := ""
		var base_color := Color(0.35, 0.35, 0.38)
		if orig is StandardMaterial3D:
			var sm := orig as StandardMaterial3D
			mat_name = sm.resource_name
			base_color = sm.albedo_color

		var upgraded := _build_surface_pbr(mat_name, base_color, folder_textures)
		mi.set_surface_override_material(s, upgraded)


static func get_weapon_pbr_material(style: String, folder_hint: String = "") -> StandardMaterial3D:
	var key := "weapon_%s_%s" % [style, folder_hint]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D

	var folder_textures := _scan_folder_textures(folder_hint) if folder_hint != "" else {}
	var mat: StandardMaterial3D
	if not folder_textures.is_empty():
		mat = _from_texture_dict(folder_textures, Color.WHITE, 0.45, 0.45)
	else:
		match style:
			"awp":
				mat = _make_pbr("awp_olive", Color(0.18, 0.29, 0.20), 0.18, 0.48, "stipple")
			"m4a1s":
				mat = _make_pbr("m4a1s_anodized", Color(0.14, 0.16, 0.19), 0.65, 0.32, "brushed")
			"deagle":
				mat = _make_pbr("deagle_chrome", Color(0.76, 0.79, 0.84), 0.92, 0.22, "brushed")
			"knife":
				mat = _make_pbr("knife_titanium", Color(0.56, 0.59, 0.64), 0.94, 0.19, "brushed")
			_:
				mat = _make_pbr("default_steel", Color(0.28, 0.30, 0.34), 0.72, 0.36, "brushed")

	_mat_cache[key] = mat
	return mat


static func _build_surface_pbr(mat_name: String, base_color: Color, folder_textures: Dictionary) -> StandardMaterial3D:
	var lower := mat_name.to_lower()
	var key := "surf_%s_%s" % [lower, base_color.to_html()]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D

	var mat: StandardMaterial3D
	if not folder_textures.is_empty() and not (lower.contains("shirt") or lower.contains("glove") or lower.contains("skin")):
		mat = _from_texture_dict(folder_textures, base_color, 0.45, 0.45)
	elif lower.contains("wood"):
		mat = _make_pbr("wood_" + base_color.to_html(), Color(0.42, 0.21, 0.11), 0.04, 0.38, "wood")
	elif lower.contains("bakelite"):
		mat = _make_pbr("bakelite", Color(0.64, 0.26, 0.12), 0.06, 0.32, "stipple")
	elif lower.contains("knife_s_2") or lower.contains("blade"):
		mat = _make_pbr("blade_steel", Color(0.62, 0.65, 0.70), 0.94, 0.18, "brushed")
	elif lower.contains("knife_s_1"):
		mat = _make_pbr("knife_grip", Color(0.14, 0.15, 0.17), 0.12, 0.56, "stipple")
	elif lower.contains("slide"):
		mat = _make_pbr("slide_nitride", Color(0.18, 0.19, 0.22), 0.86, 0.28, "brushed")
	elif lower.contains("bullet") or lower.contains("casing"):
		mat = _make_pbr("brass_" + base_color.to_html(), Color(0.84, 0.64, 0.24), 0.92, 0.22, "brushed")
	elif lower.contains("metal"):
		var dark_steel := base_color.darkened(0.25)
		mat = _make_pbr("metal_" + lower, dark_steel, 0.84, 0.32, "brushed")
	elif lower.contains("frame") or lower.contains("plastic") or lower.contains("magazine") or lower.contains("black"):
		var polymer := base_color.darkened(0.35)
		mat = _make_pbr("polymer_" + lower, polymer, 0.12, 0.58, "stipple")
	elif lower.contains("shirt"):
		mat = _make_pbr("arm_shirt", Color(0.27, 0.32, 0.24), 0.0, 0.82, "fabric")
	elif lower.contains("glove"):
		mat = _make_pbr("arm_glove", Color(0.12, 0.13, 0.15), 0.05, 0.68, "stipple")
	elif lower.contains("skin"):
		mat = _make_pbr("arm_skin", Color(0.76, 0.60, 0.49), 0.0, 0.62, "stipple")
	else:
		mat = _make_pbr("gen_" + lower, base_color, 0.35, 0.48, "brushed")

	_mat_cache[key] = mat
	return mat


static func _scan_folder_textures(folder_path: String) -> Dictionary:
	var out: Dictionary = {}
	var dir := DirAccess.open(folder_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir():
			var ext := fname.get_extension().to_lower()
			if IMAGE_EXTS.has(ext):
				var lower := fname.to_lower()
				var full := folder_path.path_join(fname)
				var tex := load(full) as Texture2D
				if tex != null:
					if lower.contains("albedo") or lower.contains("basecolor") or lower.contains("diffuse") or lower.contains("color"):
						out["albedo"] = tex
					elif lower.contains("normal") or lower.contains("nrm") or lower.contains("bump"):
						out["normal"] = tex
					elif lower.contains("rough"):
						out["roughness"] = tex
					elif lower.contains("metal"):
						out["metallic"] = tex
					elif not out.has("albedo"):
						out["albedo"] = tex
		fname = dir.get_next()
	return out


static func _from_texture_dict(textures: Dictionary, albedo_tint: Color, met: float, rough: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo_tint
	mat.metallic = met
	mat.roughness = rough
	if textures.has("albedo"):
		mat.albedo_texture = textures["albedo"] as Texture2D
	if textures.has("normal"):
		mat.normal_enabled = true
		mat.normal_texture = textures["normal"] as Texture2D
	if textures.has("roughness"):
		mat.roughness_texture = textures["roughness"] as Texture2D
	if textures.has("metallic"):
		mat.metallic_texture = textures["metallic"] as Texture2D
		mat.metallic = 1.0
	return mat


static func _make_pbr(cache_id: String, color: Color, metallic_val: float, roughness_val: float, pattern: String) -> StandardMaterial3D:
	if _mat_cache.has(cache_id):
		return _mat_cache[cache_id] as StandardMaterial3D

	var maps := _generate_pbr_maps(color, roughness_val, pattern)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = maps["albedo"] as Texture2D
	mat.normal_enabled = true
	mat.normal_texture = maps["normal"] as Texture2D
	mat.normal_scale = 0.65
	mat.roughness_texture = maps["roughness"] as Texture2D
	mat.roughness = 1.0
	mat.metallic = metallic_val

	_mat_cache[cache_id] = mat
	return mat


static func _generate_pbr_maps(base_col: Color, target_rough: float, pattern: String) -> Dictionary:
	var sz := 64
	var alb_img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var rgh_img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var h_grid: Array[float] = []
	h_grid.resize(sz * sz)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pattern) + hash(base_col.to_html())

	for y in range(sz):
		for x in range(sz):
			var h := 0.5
			var shade := 1.0
			match pattern:
				"wood":
					var grain := sin(float(y) * 0.45 + sin(float(x) * 0.18) * 2.2) * 0.5 + 0.5
					h = 0.35 + grain * 0.35 + rng.randf_range(-0.04, 0.04)
					shade = 0.80 + grain * 0.36
				"brushed":
					var streak := sin(float(y) * 1.9 + rng.randf_range(-0.3, 0.3)) * 0.5 + 0.5
					h = 0.45 + streak * 0.18 + rng.randf_range(-0.04, 0.04)
					shade = 0.90 + streak * 0.18
				"fabric":
					var weave := 1.0 if ((x / 2 + y / 2) % 2 == 0) else 0.0
					h = 0.32 + weave * 0.36 + rng.randf_range(-0.05, 0.05)
					shade = 0.88 + weave * 0.20
				_:
					# stipple
					var n := rng.randf()
					h = 0.3 + n * 0.45
					shade = 0.88 + n * 0.22

			h_grid[y * sz + x] = h
			var c := Color(
				clampf(base_col.r * shade, 0.0, 1.0),
				clampf(base_col.g * shade, 0.0, 1.0),
				clampf(base_col.b * shade, 0.0, 1.0),
				1.0
			)
			alb_img.set_pixel(x, y, c)
			var r_val := clampf(target_rough + (0.5 - h) * 0.18, 0.08, 0.98)
			rgh_img.set_pixel(x, y, Color(r_val, r_val, r_val, 1.0))

	var nrm_img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var strength := 2.2
	for y in range(sz):
		for x in range(sz):
			var hl := h_grid[y * sz + ((x - 1 + sz) % sz)]
			var hr := h_grid[y * sz + ((x + 1) % sz)]
			var hu := h_grid[((y - 1 + sz) % sz) * sz + x]
			var hd := h_grid[((y + 1) % sz) * sz + x]
			var nvec := Vector3((hl - hr) * strength, (hu - hd) * strength, 1.0).normalized()
			nrm_img.set_pixel(x, y, Color(nvec.x * 0.5 + 0.5, nvec.y * 0.5 + 0.5, nvec.z * 0.5 + 0.5, 1.0))

	return {
		"albedo": ImageTexture.create_from_image(alb_img),
		"normal": ImageTexture.create_from_image(nrm_img),
		"roughness": ImageTexture.create_from_image(rgh_img),
	}
