extends RefCounted
## Creates a PBR material from a folder of CC0 textures (Poly Haven, ambientCG).
## It recognizes the files by name: diff/color/albedo, nor_gl/NormalGL, rough, ao, arm.
## It uses "triplanar" projection in world coordinates, so no UVs are needed
## and the wood scale is the same on all objects.


## Returns null if the folder does not exist or contains no color image.
static func load_material(dir_path: String, tile_meters := 1.0) -> StandardMaterial3D:
	if not DirAccess.dir_exists_absolute(dir_path):
		return null
	var names := {}
	for f in DirAccess.get_files_at(dir_path):
		var file_name := f.trim_suffix(".import")
		if file_name.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "exr", "tga"]:
			names[file_name] = true
	var mat := StandardMaterial3D.new()
	var has_color := false
	for file_name in names:
		var low: String = file_name.to_lower()
		var path: String = dir_path.path_join(file_name)
		if not ResourceLoader.exists(path):
			continue
		var tex := load(path) as Texture2D
		if tex == null:
			continue
		if "diff" in low or "color" in low or "albedo" in low:
			mat.albedo_texture = tex
			has_color = true
		elif "nor_gl" in low or "normalgl" in low:
			mat.normal_enabled = true
			mat.normal_texture = tex
		elif "_arm" in low:
			# AO, roughness and metallic in the red, green and blue channels
			mat.ao_enabled = true
			mat.ao_texture = tex
			mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			mat.roughness = 1.0
			mat.roughness_texture = tex
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		elif "rough" in low:
			mat.roughness = 1.0
			mat.roughness_texture = tex
		elif "_ao" in low or "ambientocclusion" in low:
			mat.ao_enabled = true
			mat.ao_texture = tex
	if not has_color:
		return null
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE / tile_meters
	return mat
