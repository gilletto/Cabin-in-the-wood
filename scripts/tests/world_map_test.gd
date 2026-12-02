extends SceneTree
## Top-down maps of worlds from seeds (no terrain, no trees: fast), to check the
## layout of new forests: relief (shaded base height), stream (blue), path
## (brown), cabin and clearing (red / pale), ford (white), terrain edge.
## Usage: godot --headless --path . -s res://scripts/tests/world_map_test.gd -- --out=<folder> [--seeds=0,1,2]

const Layout := preload("res://scripts/outdoor/forest_layout.gd")
const TerrainBuilder := preload("res://scripts/outdoor/terrain_builder.gd")
const PX := 2.0 ## metres per pixel
const SIZE := 160 ## half size of the map (m): a bit beyond the terrain


func _initialize() -> void:
	var out := "user://maps"
	var seeds: Array = [0, 1, 2, 3, 4242, 77, 123456, 999]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		if a.begins_with("--seeds="):
			seeds = []
			for s in a.trim_prefix("--seeds=").split(","):
				seeds.append(s.to_int())
	DirAccess.make_dir_recursive_absolute(out)
	for s: int in seeds:
		var t0 := Time.get_ticks_msec()
		var L := Layout.new(s)
		var ms := Time.get_ticks_msec() - t0
		var img := _map(L)
		var path := out.path_join("map_%d.png" % s)
		img.save_png(path)
		var ford := TerrainBuilder.crossing(L)
		var fd := 1e9
		for p in L.path:
			for q in L.stream:
				fd = minf(fd, p.distance_to(q))
		var nearest := 1e9
		for q in L.stream:
			nearest = minf(nearest, Layout.cabin_dist(q.x, q.y))
		print("MAP seed %d: layout %d ms, stream %d pts, path %d pts, path-stream %.1f m (ford at %s), stream-cabin %.1f m -> %s" % [
			s, ms, L.stream.size(), L.path.size(), fd, ford, nearest, path])
	quit()


func _map(L: Layout) -> Image:
	var n := int(SIZE * 2 / PX)
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var hmin := INF
	var hmax := -INF
	var hs := PackedFloat32Array()
	hs.resize(n * n)
	for zi in n:
		for xi in n:
			var x := -SIZE + (xi + 0.5) * PX
			var z := -SIZE + (zi + 0.5) * PX
			var h := L.base_height(x, z)
			hs[zi * n + xi] = h
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
	for zi in n:
		for xi in n:
			var x := -SIZE + (xi + 0.5) * PX
			var z := -SIZE + (zi + 0.5) * PX
			var h := hs[zi * n + xi]
			var hx := hs[zi * n + mini(xi + 1, n - 1)] - h
			var shade := clampf(0.55 + (h - hmin) / maxf(hmax - hmin, 0.01) * 0.35 - hx * 0.6, 0.1, 1.0)
			var c := Color(0.32, 0.42, 0.24) * shade
			c.a = 1.0
			if L.clearing(x, z) > 0.5:
				c = c.lerp(Color(0.8, 0.76, 0.5), 0.6)
			if maxf(absf(x), absf(z)) > Layout.HALF:
				c = c.darkened(0.5)
			if Layout.cabin_dist(x, z) <= 0.0:
				c = Color(0.85, 0.15, 0.1)
			img.set_pixel(xi, zi, c)
	_line(img, L.stream, Color(0.2, 0.5, 1.0), n)
	_line(img, L.path, Color(0.55, 0.33, 0.12), n)
	var f := TerrainBuilder.crossing(L)
	_dot(img, f, Color.WHITE, n, 2)
	return img


func _line(img: Image, pts: PackedVector2Array, c: Color, n: int) -> void:
	for p in pts:
		_dot(img, p, c, n, 0)


func _dot(img: Image, p: Vector2, c: Color, n: int, r: int) -> void:
	var xi := int((p.x + SIZE) / PX)
	var zi := int((p.y + SIZE) / PX)
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var x := xi + dx
			var z := zi + dz
			if x >= 0 and z >= 0 and x < n and z < n:
				img.set_pixel(x, z, c)
