@tool
extends RefCounted
## Where the dense border of the forest goes: a band of ~22 m of thick trees along
## the edge of the terrain (mostly spruces, with saplings and young trees in between,
## shrubs here and there), path and stream left open up to the boundary, and a fallen
## trunk across the path before the boundary (whoever follows it understands there is
## no way through).
## Used by tools/forest/generate_border.gd (the cabin forest: the plan becomes real
## nodes in the editor, to be touched up by hand) and at runtime for worlds made from
## a seed (forest_scatter.gd add_planned: no nodes, straight into the forest).
## Each entry: {"piece": "trees/spruce_2" (scene in scenes/forest/pieces/), "x", "z",
## "yaw", "scale"}.

const Layout := preload("res://scripts/outdoor/forest_layout.gd")
const BAND := 24.0 ## width of the band (m from the terrain edge)


static func edge_d(x: float, z: float) -> float:
	return Layout.HALF - maxf(absf(x), absf(z))


## fields: the 1 m fields of the terrain (R path distance, G stream distance).
static func plan(L: Layout, fields: Image, rng_seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var out: Array = []
	var field := func(x: float, z: float, ch: int) -> float:
		var w := fields.get_width()
		var c := fields.get_pixel(clampi(int(x + Layout.HALF), 0, w - 1), clampi(int(z + Layout.HALF), 0, w - 1))
		return c.r if ch == 0 else c.g
	var grid := {}
	for i in 60000:
		var x := rng.randf_range(-Layout.HALF + 0.8, Layout.HALF - 0.8)
		var z := rng.randf_range(-Layout.HALF + 0.8, Layout.HALF - 0.8)
		var e := edge_d(x, z)
		if e > BAND:
			continue # only the band: skip the rest right away (much faster)
		if float(field.call(x, z, 0)) < 2.6 or float(field.call(x, z, 1)) < 2.3:
			continue # path and stream stay open
		var t := smoothstep(3.0, BAND, e)
		# increasingly sparse inward (the last metres blend with the forest)
		if rng.randf() < smoothstep(0.55, 1.0, t) * 0.75:
			continue
		var spruce_w := 0.45 + 0.25 * L.cold_side(x, z) # more spruces on the cold side
		var r := rng.randf()
		var sp := "spruce" if r < spruce_w else ("beech" if r < spruce_w + 0.25 else ("oak" if r < spruce_w + 0.37 else "birch"))
		var young := rng.randf() < 0.3
		var spacing := lerpf(2.6, 4.4, t) * (0.85 if sp == "spruce" else 1.0) * (0.7 if young else 1.0)
		if not _free(grid, x, z, spacing):
			continue
		_insert(grid, x, z, spacing)
		var piece := ""
		var s := rng.randf_range(0.85, 1.15)
		if young:
			piece = "trees/spruce_sapling_%d" % rng.randi_range(1, 3) if sp == "spruce" \
				else "trees/%s_young_%d" % [sp, rng.randi_range(1, 2)]
		else:
			piece = "trees/%s_%d" % [sp, rng.randi_range(1, 3)]
		out.append({"piece": piece, "x": x, "z": z, "yaw": rng.randf() * TAU, "scale": s})
		# dense undergrowth here and there
		if rng.randf() < 0.18:
			var a := rng.randf() * TAU
			var px := x + cos(a) * 1.4
			var pz := z + sin(a) * 1.4
			if float(field.call(px, pz, 0)) > 2.0 and float(field.call(px, pz, 1)) > 2.0:
				out.append({"piece": "plants/shrub_02_%d" % rng.randi_range(0, 3), "x": px, "z": pz,
					"yaw": rng.randf() * TAU, "scale": rng.randf_range(0.9, 1.3)})
	# the fallen trunk where the path leaves the forest
	var path := L.path
	for i in range(1, path.size()):
		var e0 := edge_d(path[i - 1].x, path[i - 1].y)
		var e1 := edge_d(path[i].x, path[i].y)
		if e0 >= 12.5 and e1 < 12.5:
			var p := path[i]
			var dir := (path[i] - path[i - 1]).normalized()
			var yaw := atan2(dir.x, dir.y) # the trunk (along x) laid across the path
			out.append({"piece": "wood/dead_tree_trunk_02", "x": p.x, "z": p.y, "yaw": -yaw, "scale": 1.15})
			var across := Vector2(-dir.y, dir.x)
			for k in [-1.0, 1.0]:
				var q: Vector2 = p + across * (2.4 * k) + dir * 0.8
				out.append({"piece": "rocks/rock_moss_set_02_%d" % rng.randi_range(0, 6), "x": q.x, "z": q.y,
					"yaw": rng.randf() * TAU, "scale": 1.6})
	return out


static func _free(grid: Dictionary, x: float, z: float, r: float) -> bool:
	var cx := int(floor(x / 4.0))
	var cz := int(floor(z / 4.0))
	for gz in range(cz - 2, cz + 3):
		for gx in range(cx - 2, cx + 3):
			for e: Vector3 in grid.get(Vector2i(gx, gz), []):
				var need := maxf(r, e.z)
				if Vector2(e.x, e.y).distance_squared_to(Vector2(x, z)) < need * need:
					return false
	return true


static func _insert(grid: Dictionary, x: float, z: float, r: float) -> void:
	var k := Vector2i(int(floor(x / 4.0)), int(floor(z / 4.0)))
	if not grid.has(k):
		grid[k] = []
	grid[k].append(Vector3(x, z, r))
