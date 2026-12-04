extends RefCounted
## Cache of the intact felling bands, by (model file, scale).
##
## The SDF band of a standing tree (grid, chunk meshes, trunk measurements) depends only on
## the tree's model and scale, never on where it stands: all the trees with the same pair
## share one entry (87 pairs in the cabin forest). The forest (forest.gd _update_preparation)
## says every quarter of a second which pairs it wants and how urgently:
##   0 the tree aimed at with the axe (marker resting ~0.15 s),
##   1 trees in view within a radius,
##   2 trees around the player within a smaller radius, behind too,
##   3 at start, the trees near the cabin;
## and which pairs it still needs (keep): trees within the release radius.
## Limits: at most max_builds grids built at the same time in worker threads, at most
## meshes_per_frame chunk meshes created per frame, a memory cap by quality. When the cap is
## passed the entries of the farthest trees go first; entries nobody keeps go after a short
## grace (hysteresis: prepared within one radius, released beyond a larger one).
## A tree that was hit works on its own copies of the grid (felling_tree.gd _job) and its own meshes for the
## chunks it touched: evicting an entry never breaks a tree (see felling_tree.gd).

enum { QUEUED, BUILDING, MESHING, READY }

static var max_builds := 1
static var meshes_per_frame := 4
static var cap_mb := 40.0
const RELEASE_GRACE_MS := 2000 ## a READY entry nobody keeps survives this long
const QUEUE_STALE_MS := 1500 ## a QUEUED entry nobody wants any more is dropped
const INF := 1e9

static var worker_script: Script = null ## felling_tree.gd (set by the forest: no cyclic preload)
static var _entries := {} ## key -> Dictionary
static var _users := {} ## key -> FellingTrees using it (kept apart: an entry may not exist yet)
static var built := 0 ## statistics, for tests
static var evicted := 0


static func key(file: String, scale: float) -> String:
	return "%s|%.2f" % [file, scale]


## Start of a preparation tick: priorities and distances are recomputed from scratch.
static func begin_tick() -> void:
	for e: Dictionary in _entries.values():
		e["prio"] = INF
		e["dist"] = INF


## The pair is wanted with this priority (lower = sooner); dist: the nearest tree using it.
static func want(file: String, scale: float, mesh: ArrayMesh, prio: float, dist: float) -> void:
	var k := key(file, scale)
	var e: Dictionary = _entries.get(k, {})
	if e.is_empty():
		e = {"key": k, "file": file, "scale": scale, "mesh": mesh, "state": QUEUED, "prio": prio, "dist": dist,
			"seen": Time.get_ticks_msec(), "worker": null, "raw": [], "band": {}, "bytes": 0}
		_entries[k] = e
	e["prio"] = minf(e["prio"], prio)
	e["dist"] = minf(e["dist"], dist)
	e["seen"] = Time.get_ticks_msec()


## The pair is still needed (a tree within the release radius): keeps it, builds nothing.
static func keep(file: String, scale: float, dist: float) -> void:
	var e: Dictionary = _entries.get(key(file, scale), {})
	if e.is_empty():
		return
	e["dist"] = minf(e["dist"], dist)
	e["seen"] = Time.get_ticks_msec()


static func is_ready(k: String) -> bool:
	var e: Dictionary = _entries.get(k, {})
	return not e.is_empty() and e["state"] == READY


## The prepared band (empty if not ready).
static func band(k: String) -> Dictionary:
	var e: Dictionary = _entries.get(k, {})
	if e.is_empty() or e["state"] != READY:
		return {}
	return e["band"]


## A FellingTree is using (or stopped using) the pair: used entries are never evicted.
static func acquire(k: String) -> void:
	_users[k] = int(_users.get(k, 0)) + 1


static func release(k: String) -> void:
	var n := int(_users.get(k, 0)) - 1
	if n <= 0:
		_users.erase(k)
	else:
		_users[k] = n


static func _used(k: String) -> bool:
	return _users.has(k)


## Every frame (main thread): finishes builds, creates a few meshes, starts builds, evicts.
static func process() -> void:
	var now := Time.get_ticks_msec()
	var building := 0
	var meshing: Array[Dictionary] = []
	for k: String in _entries.keys():
		var e: Dictionary = _entries[k]
		match int(e["state"]):
			QUEUED:
				if now - int(e["seen"]) > QUEUE_STALE_MS:
					_entries.erase(k)
			BUILDING:
				var w: Object = e["worker"]
				if w.call("bake_done"):
					var r: Dictionary = w.call("bake_result")
					w.free()
					e["worker"] = null
					e["raw"] = r["raw"]
					r.erase("raw")
					r["meshes"] = {}
					e["band"] = r
					e["state"] = MESHING
					meshing.append(e)
				else:
					building += 1
			MESHING:
				meshing.append(e)
	# a few meshes per frame, the most urgent entry first
	meshing.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["prio"]) < float(b["prio"]))
	var budget := meshes_per_frame
	for e in meshing:
		var raw: Array = e["raw"]
		var meshes: Dictionary = (e["band"] as Dictionary)["meshes"]
		while budget > 0 and not raw.is_empty():
			var item: Array = raw.pop_back()
			meshes[item[0]] = worker_script.call("array_mesh", item[1])
			budget -= 1
		if raw.is_empty():
			e["state"] = READY
			e["bytes"] = _bytes(e["band"])
			built += 1
		if budget <= 0:
			break
	# start builds: the most urgent wanted entries; over the cap only the aimed tree's
	var over := memory_mb() >= cap_mb
	while building < max_builds:
		var best: Dictionary = {}
		for e: Dictionary in _entries.values():
			if int(e["state"]) == QUEUED and float(e["prio"]) < INF and (best.is_empty() or float(e["prio"]) < float(best["prio"])):
				best = e
		if best.is_empty() or (over and float(best["prio"]) >= 1.0):
			break
		var w: Object = worker_script.new()
		w.call("bake_start", best["file"], best["mesh"], best["scale"])
		best["worker"] = w
		best["state"] = BUILDING
		building += 1
	_evict(now)


static func _evict(now: int) -> void:
	# nobody keeps it any more (all its trees beyond the release radius): it goes
	for k: String in _entries.keys():
		var e: Dictionary = _entries[k]
		if int(e["state"]) == READY and not _used(k) and now - int(e["seen"]) > RELEASE_GRACE_MS:
			_entries.erase(k)
			evicted += 1
	# over the cap: the farthest ones first, never one in use or wanted in this tick (it would be
	# rebuilt at once: an endless loop). Over the cap while the wanted set is bigger than it.
	while memory_mb() > cap_mb:
		var worst: Dictionary = {}
		for e: Dictionary in _entries.values():
			if int(e["state"]) == READY and not _used(e["key"]) and float(e["prio"]) >= INF 					and (worst.is_empty() or float(e["dist"]) > float(worst["dist"])):
				worst = e
		if worst.is_empty():
			return # everything left is in use or wanted
		_entries.erase(worst["key"])
		evicted += 1


## Rough size of a band: the grid plus the vertex data of its meshes.
static func _bytes(b: Dictionary) -> int:
	var n := (b["sdf"] as PackedFloat32Array).size() * 4
	for m: ArrayMesh in (b["meshes"] as Dictionary).values():
		n += m.surface_get_array_len(0) * 60 + m.surface_get_array_index_len(0) * 4
	return n


static func memory_mb() -> float:
	var n := 0
	for e: Dictionary in _entries.values():
		n += int(e["bytes"])
	return n / 1048576.0


## Counts by state, for tests and the F3 overlay: [ready, building + meshing, queued].
static func counts() -> Vector3i:
	var c := Vector3i.ZERO
	for e: Dictionary in _entries.values():
		match int(e["state"]):
			READY:
				c.x += 1
			BUILDING, MESHING:
				c.y += 1
			QUEUED:
				c.z += 1
	return c


## True while something is queued, building or being meshed (the loading screen waits).
static func busy() -> bool:
	var c := counts()
	return c.y + c.z > 0


static func clear() -> void:
	for e: Dictionary in _entries.values():
		if e["worker"] != null:
			(e["worker"] as Object).call("bake_wait")
			(e["worker"] as Object).free()
	_entries.clear()
	_users.clear()
