# Cortecce dei ciocchi del camino

Una corteccia fotografica per specie, tutte CC0. Le usa `scripts/fire/bark_textures.gd`.
Come per il pezzo sul banco, la foto si vede solo negli stili grafici realistici (F6:
"Realistico neutro" e "Semi-realistico caldo"); negli altri stili resta la corteccia
procedurale. I legnetti non hanno corteccia. Quando il ciocco brucia la foto sparisce sotto
carbone e cenere.

| Cartella | Texture | Fonte | Modifiche |
|---|---|---|---|
| `faggio/`  | Bark005 (liscia, grigio-verde) | https://ambientcg.com/view?id=Bark005 | AO + rugosità uniti in `_arm` |
| `quercia/` | jolcham_oak_bark_01 (solcata) | https://polyhaven.com/a/jolcham_oak_bark_01 | nessuna (importata a 1024 px) |
| `betulla/` | BirchBark01 (bianca a placche) | https://www.cgbookcase.com/textures/birch-bark-01 | da PNG a JPG, normal DirectX convertita in OpenGL (verde invertito), AO + rugosità uniti in `_arm` |
| `abete/`   | Bark014 | https://ambientcg.com/view?id=Bark014 | AO + rugosità uniti in `_arm` |

File per specie: `<nome>_diff_1k.jpg` (colore), `<nome>_nor_gl_1k.jpg` (normal map OpenGL),
`<nome>_arm_1k.jpg` (rosso = AO, verde = rugosità, blu = 0). In tutte il tronco va dall'alto
in basso dell'immagine.

## Per cambiarne una
1. Metti i tre file nella cartella della specie e aggiorna `name` in `SETS`
   (`scripts/fire/bark_textures.gd`).
2. Normal map: solo la versione OpenGL; nel `.import` deve esserci `compress/normal_map=1`.
3. Regola in `SETS` le proporzioni (`tile`: metri attorno e lungo il ciocco per ogni
   ripetizione, con lo stesso rapporto larghezza/altezza della foto), la tinta (`tint`) e quanto
   togliere il verde del muschio (`desat`).
4. Aggiorna `CREDITS.md`.

Prova rapida: `godot --path . -s res://scripts/tests/fire_bark_test.gd -- --shots=<cartella>`
(fila di ciocchi di ogni specie, con e senza foto, e le teste da vicino).
