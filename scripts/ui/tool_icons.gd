extends RefCounted
## Icone degli attrezzi.
## Ascia, scalpello e sega: game-icons.net (Delapouite, CC BY 3.0, vedi CREDITS.md).
## Coltello, sgorbia e carta vetrata: disegnate qui in SVG nello stesso stile.

const PNG_PATHS := {
	0: "res://assets/icons/hatchet.png",
	1: "res://assets/icons/chisel.png",
	4: "res://assets/icons/hand-saw.png",
}

const SVGS := {
	# coltello da intaglio
	2: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><g transform="rotate(-45 32 32)"><rect x="-5" y="26" width="29" height="12" rx="6" fill="#fff"/><rect x="23" y="24.5" width="4" height="15" rx="1.5" fill="#fff"/><path d="M27 27 L57 27 Q67 28 70 31.5 Q61 37.5 27 37.5 Z" fill="#fff"/></g></svg>',
	# sgorbia, con il suo ricciolo
	3: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><g transform="rotate(-45 32 32)"><rect x="-6" y="24.5" width="27" height="15" rx="7" fill="#fff"/><rect x="20" y="26.5" width="6" height="11" rx="1.5" fill="#fff"/><path d="M26 28.5 L62 28.5 Q68 28.5 68 32 Q68 35.5 62 35.5 L26 35.5 Z" fill="#fff"/><path d="M46 32 L64 32" stroke="#000" stroke-width="2.4" stroke-linecap="round"/></g><path d="M47 24 q7 -1 7 4 q0 4 -4 4 q-3 0 -3 -3" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/></svg>',
	# coltello a due manici: lama lunga con un manico a ogni estremità
	6: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><g transform="rotate(-20 32 32)"><path d="M12 30 L52 30 L52 36 Q32 40 12 36 Z" fill="#fff"/><rect x="5" y="14" width="9" height="22" rx="4.5" fill="#fff" transform="rotate(-18 9 30)"/><rect x="50" y="14" width="9" height="22" rx="4.5" fill="#fff" transform="rotate(18 55 30)"/></g><path d="M22 50 q8 -6 18 0 q-6 6 -12 3" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/></svg>',
	# raschietto: lamina rettangolare con un ricciolo sottilissimo
	7: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><g transform="rotate(-18 32 32)"><rect x="10" y="14" width="44" height="30" rx="3" fill="#fff"/><rect x="10" y="40" width="44" height="4" fill="#000" opacity="0.3"/></g><path d="M18 54 q10 -5 22 -1 q6 2 3 6 q-3 3 -6 0" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round"/></svg>',
	# blocchetto con carta vetrata e un po' di polvere
	5: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><g transform="rotate(-16 32 32)"><rect x="8" y="16" width="48" height="22" rx="6" fill="#fff"/><rect x="13" y="21" width="38" height="4" rx="2" fill="#000" opacity="0.35"/><rect x="6" y="38" width="52" height="8" rx="2" fill="#fff"/><g fill="#000"><circle cx="11" cy="42" r="1.3"/><circle cx="17" cy="42" r="1.3"/><circle cx="23" cy="42" r="1.3"/><circle cx="29" cy="42" r="1.3"/><circle cx="35" cy="42" r="1.3"/><circle cx="41" cy="42" r="1.3"/><circle cx="47" cy="42" r="1.3"/><circle cx="53" cy="42" r="1.3"/></g></g><g fill="#fff"><circle cx="16" cy="56" r="1.8"/><circle cx="24" cy="59" r="1.3"/><circle cx="32" cy="55" r="1.5"/><circle cx="41" cy="58" r="1.2"/><circle cx="48" cy="54" r="1.0"/></g></svg>',
}


## Icona bianca su fondo trasparente (il colore lo dà il tema del pulsante).
static func get_icon(tool_id: int, size: int = 64) -> Texture2D:
	var img: Image = null
	if PNG_PATHS.has(tool_id):
		img = _load_png(PNG_PATHS[tool_id])
		if img != null:
			if img.is_compressed():
				img.decompress()
			img.convert(Image.FORMAT_RGBA8)
			img.resize(size, size, Image.INTERPOLATE_LANCZOS)
			# le icone di game-icons sono bianche su nero: il nero diventa trasparente
			for y in size:
				for x in size:
					img.set_pixel(x, y, Color(1.0, 1.0, 1.0, img.get_pixel(x, y).r))
	elif SVGS.has(tool_id):
		img = Image.new()
		if img.load_svg_from_string(SVGS[tool_id], float(size) / 64.0) != OK:
			img = null
	if img == null:
		return null
	return ImageTexture.create_from_image(img)


static func _load_png(path: String) -> Image:
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			return tex.get_image()
	# file non ancora importato dall'editor: lo leggo direttamente
	if FileAccess.file_exists(path):
		return Image.load_from_file(path)
	return null
