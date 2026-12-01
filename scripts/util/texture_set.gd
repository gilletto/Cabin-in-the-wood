extends RefCounted
## Crea un materiale PBR da una cartella di texture CC0 (Poly Haven, ambientCG).
## Riconosce i file dal nome: diff/color/albedo, nor_gl/NormalGL, rough, ao, arm.
## Usa la proiezione "triplanare" in coordinate del mondo, così non servono UV
## e la scala del legno è la stessa su tutti gli oggetti.


## Restituisce null se la cartella non esiste o non contiene un'immagine di colore.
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
			# AO, rugosità e metallo nei canali rosso, verde e blu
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
