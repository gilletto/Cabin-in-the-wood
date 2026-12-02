extends Node
## Autoload "Locale": picks the game language at startup.
## Texts in the code are English and go through tr(); localization/strings.csv
## holds the translations (column "it" = Italian). English is the default,
## whatever the system language is; `-- --lang=it` (or any locale in the CSV)
## switches language. set_language() changes it at runtime.

const DEFAULT := "en"


func _init() -> void:
	var lang := DEFAULT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--lang="):
			lang = a.trim_prefix("--lang=")
	set_language(lang)


func set_language(lang: String) -> void:
	TranslationServer.set_locale(lang)
