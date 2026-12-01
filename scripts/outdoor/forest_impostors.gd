extends RefCounted
## "Foto" degli alberi per vederli da lontano (impostori), fatte all'avvio: ogni
## modello di albero viene disegnato una volta in una piccola scena a parte
## (SubViewport con il suo mondo), di lato, con telecamera ortografica e sola luce
## ambiente uniforme. Le foto finiscono in un atlante unico, così tutti gli alberi
## lontani di un pezzo di bosco si disegnano in una chiamata sola.

const CELL := 384 ## pixel per albero nell'atlante
const COLS := 6

var atlas: ImageTexture
var cells := {} ## file dell'albero -> {"index": int, "size": float (metri del lato), "center_x": float}
var grid := Vector2(COLS, 1)


## files: i modelli usati; mesh_of: Callable(file) -> Mesh già con i materiali del bosco.
func bake(host: Node, files: Array, mesh_of: Callable, meta_of: Callable, progress := Callable()) -> void:
	var rows := ceili(float(files.size()) / COLS)
	grid = Vector2(COLS, rows)
	var img := Image.create(COLS * CELL, rows * CELL, false, Image.FORMAT_RGBA8)
	var vp := SubViewport.new()
	vp.size = Vector2i(CELL, CELL)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	host.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 1.0, 1.0)
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.near = 0.1
	cam.far = 200.0
	vp.add_child(cam)
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vp.add_child(mi)
	for i in files.size():
		var file: String = files[i]
		var mesh: Mesh = mesh_of.call(file)
		if mesh == null:
			continue
		var aabb := mesh.get_aabb()
		var meta: Dictionary = meta_of.call(file)
		var h := maxf(float(meta.get("height_m", aabb.end.y)), 0.5)
		var w := maxf(absf(aabb.position.x), absf(aabb.end.x)) * 2.0
		var side := maxf(h, w) * 1.04
		mi.mesh = mesh
		cam.size = side
		cam.position = Vector3(0.0, side * 0.5, 60.0)
		cam.look_at(Vector3(0.0, side * 0.5, 0.0), Vector3.UP)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var shot := vp.get_texture().get_image()
		if shot.get_format() != Image.FORMAT_RGBA8:
			shot.convert(Image.FORMAT_RGBA8)
		var cx := (i % COLS) * CELL
		var cy := (i / COLS) * CELL
		img.blit_rect(shot, Rect2i(0, 0, CELL, CELL), Vector2i(cx, cy))
		cells[file] = {"index": i, "size": side}
		if progress.is_valid():
			progress.call(i + 1, files.size())
	vp.queue_free()
	img.generate_mipmaps()
	atlas = ImageTexture.create_from_image(img)
