extends RefCounted
## Carica le registrazioni di una cartella raggruppandole per prefisso:
## "banco_ascia_03.wav" va nel gruppo "banco_ascia" (il numero finale è la
## variante). Funziona anche nel gioco esportato (ResourceLoader.list_directory
## vede i file importati). I gruppi sono in ordine alfabetico di file.

const AUDIO_EXT := ["wav", "ogg", "mp3"]


## Aggiunge a `into` (gruppo → Array di AudioStream) i suoni di `dir`.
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


## "passo_foglie_07.wav" → "passo_foglie"; "" se il nome non finisce con _<numero>.
static func group_of(file_name: String) -> String:
	var base := file_name.get_basename()
	var cut := base.rfind("_")
	if cut <= 0 or not base.substr(cut + 1).is_valid_int():
		return ""
	return base.substr(0, cut)


## Sceglie una variante a caso evitando di ripetere l'ultima (last: gruppo → indice).
static func pick(list: Array, group: String, last: Dictionary) -> AudioStream:
	if list.is_empty():
		return null
	var i := randi() % list.size()
	if list.size() > 1 and i == int(last.get(group, -1)):
		i = (i + 1 + randi() % (list.size() - 1)) % list.size()
	last[group] = i
	return list[i]
