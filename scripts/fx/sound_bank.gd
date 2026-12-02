extends RefCounted
## Loads the recordings of a folder grouping them by prefix:
## "bench_axe_03.wav" goes into the group "bench_axe" (the final number is the
## variant). It also works in the exported game (ResourceLoader.list_directory
## sees the imported files). The groups are in alphabetical order of file.

const AUDIO_EXT := ["wav", "ogg", "mp3"]


## Adds to `into` (group → Array of AudioStream) the sounds of `dir`.
static func load_dir(dir: String, into: Dictionary = {}) -> Dictionary:
	if not DirAccess.dir_exists_absolute(dir):
		return into
	var names: Array = Array(ResourceLoader.list_directory(dir))
	names.sort()
	for nm: String in names:
		if nm.ends_with("/") or not AUDIO_EXT.has(nm.get_extension().to_lower()):
			continue
		var group := group_of(nm)
		if group == "":
			continue
		var st := load(dir.path_join(nm)) as AudioStream
		if st == null:
			continue
		if not into.has(group):
			into[group] = []
		(into[group] as Array).append(st)
	return into


## "step_leaves_07.wav" → "step_leaves"; "" if the name does not end with _<number>.
static func group_of(file_name: String) -> String:
	var base := file_name.get_basename()
	var cut := base.rfind("_")
	if cut <= 0 or not base.substr(cut + 1).is_valid_int():
		return ""
	return base.substr(0, cut)


## Picks a random variant avoiding repeating the last one (last: group → index).
static func pick(list: Array, group: String, last: Dictionary) -> AudioStream:
	if list.is_empty():
		return null
	var i := randi() % list.size()
	if list.size() > 1 and i == int(last.get(group, -1)):
		i = (i + 1 + randi() % (list.size() - 1)) % list.size()
	last[group] = i
	return list[i]
