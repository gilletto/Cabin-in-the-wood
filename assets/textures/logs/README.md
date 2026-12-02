# Fireplace log barks

One photographic bark per species, all CC0. They are used by `scripts/fire/bark_textures.gd`.
As with the piece on the bench, the photo is only visible in the realistic graphic styles (F6:
"Neutral realistic" and "Warm semi-realistic"); in the other styles the procedural bark
stays. Kindling has no bark. When the log burns the photo disappears under
charcoal and ash.

| Folder | Texture | Source | Changes |
|---|---|---|---|
| `beech/`  | Bark005 (smooth, grey-green) | https://ambientcg.com/view?id=Bark005 | AO + roughness merged into `_arm` |
| `oak/`    | jolcham_oak_bark_01 (furrowed) | https://polyhaven.com/a/jolcham_oak_bark_01 | none (imported at 1024 px) |
| `birch/`  | BirchBark01 (white, in plates) | https://www.cgbookcase.com/textures/birch-bark-01 | PNG to JPG, DirectX normal converted to OpenGL (green inverted), AO + roughness merged into `_arm` |
| `spruce/` | Bark014 | https://ambientcg.com/view?id=Bark014 | AO + roughness merged into `_arm` |

Files per species: `<name>_diff_1k.jpg` (colour), `<name>_nor_gl_1k.jpg` (OpenGL normal map),
`<name>_arm_1k.jpg` (red = AO, green = roughness, blue = 0). In all of them the trunk runs from the top
to the bottom of the image.

## To change one
1. Put the three files in the species folder and update `name` in `SETS`
   (`scripts/fire/bark_textures.gd`).
2. Normal map: OpenGL version only; the `.import` must contain `compress/normal_map=1`.
3. Adjust in `SETS` the proportions (`tile`: metres around and along the log for each
   repetition, with the same width/height ratio as the photo), the tint (`tint`) and how much to
   remove the moss green (`desat`).
4. Update `CREDITS.md`.

Quick test: `godot --path . -s res://scripts/tests/fire_bark_test.gd -- --shots=<folder>`
(a row of logs of each species, with and without the photo, and the close-up ends).
