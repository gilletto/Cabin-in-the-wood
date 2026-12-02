extends Node
## Autoload "World": which world is played.
## world_seed 0 = the cabin forest (designed and touched up by hand, scenes/forest.tscn);
## any other number = a forest generated from that seed: terrain, stream, path,
## clearing, trees (scripts/outdoor/forest_layout.gd). The start screen sets it;
## `-- --seed=<n>` sets it from the command line (tests, debugging).

const CABIN_FOREST := 0

var world_seed := CABIN_FOREST


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			world_seed = seed_from_text(a.trim_prefix("--seed="))


## A seed typed by the player: a number is used as it is, any other text (a word,
## a name) becomes a number, so "autumn" is always the same forest. Never 0
## (0 is the cabin forest).
static func seed_from_text(text: String) -> int:
	var t := text.strip_edges()
	if t.is_empty():
		return CABIN_FOREST
	var v := t.to_int() if t.is_valid_int() else (hash(t.to_lower()) & 0x7fffffff)
	return v if v != 0 else 1


static func random_seed() -> int:
	return randi_range(1, 999999)
