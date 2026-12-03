extends Node
## Autoload "Locale": the game language.
## Texts in the code are English and go through tr(); localization/strings.csv
## holds the translations (column "it" = Italian). The language chosen on the start
## screen is remembered (user://settings.cfg); the first time it is English, whatever
## the system language is. `-- --lang=it` (or any locale in the CSV) overrides it for
## one run.

const DEFAULT := "en"
const SETTINGS := "user://settings.cfg"
## Native names of the languages offered (others: Godot's name for the locale).
const NAMES := {"en": "English", "it": "Italiano"}

var language := DEFAULT


func _init() -> void:
	var lang := DEFAULT
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		lang = str(cfg.get_value("general", "language", DEFAULT))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--lang="):
			lang = a.trim_prefix("--lang=")
	_apply(lang)


## Changes the language now and remembers it for the next start.
func set_language(lang: String) -> void:
	_apply(lang)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("general", "language", lang)
	cfg.save(SETTINGS)


## The languages that have translations, English first.
func available() -> Array[String]:
	var out: Array[String] = [DEFAULT]
	for l in TranslationServer.get_loaded_locales():
		var code := str(l).get_slice("_", 0)
		if not out.has(code):
			out.append(code)
	return out


func display_name(lang: String) -> String:
	return str(NAMES.get(lang, TranslationServer.get_locale_name(lang)))


func _apply(lang: String) -> void:
	language = lang
	TranslationServer.set_locale(lang)
