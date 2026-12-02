# CC0 nature (autumn forest)

Photos and models for the forest outside the cabin: beech, oak, birch, spruce, path and
stream. Everything is **CC0** (Poly Haven: all assets CC0, polyhaven.com/license; ambientCG:
CC0 1.0, ambientcg.com/license), downloaded on 2026-12-01 at 1K for the integrated video card.
As with `assets/textures/`, the photos serve the realistic styles ("Neutral realistic" and
"Warm semi-realistic"); for the outdoors the procedural style is not used.

> **Only the packed textures are in the repository** (`terrain/_packed/`, the ones used by
> Terrain3D: colour + height, normal + roughness). The original photos in the `terrain/<layer>/` folders
> stay on disk only (they are in `.gitignore`, ~100 MB, and have a `.gdignore` so that Godot does not
> import them). To redo them: download them again from the links below (1K, PNG) and run
> `python -I tools/forest/pack_terrain.py`, then `godot --path . --script res://tools/forest/generate_forest.gd`.

## `terrain/` — terrain layers (Poly Haven, 1K PNG)
Each folder has colour (`*_diff_1k.png`), height (`*_disp_1k.png`), **OpenGL** normal
(`*_nor_gl_1k.png`), roughness (`*_rough_1k.png`) and in addition `*_arm_1k.jpg` (AO, roughness, metal).
Some height/roughness PNGs are 16-bit and some colours have an (opaque) alpha channel: for
packing them into Terrain3D they are fine as they are.

| Folder | What it is | Photo | Metres per repetition | Average colour (sRGB) |
|---|---|---|---|---|
| `leaves/`   | forest base: dry brown/copper leaves (beech, oak) | [dry_decay_leaves](https://polyhaven.com/a/dry_decay_leaves) | 2.0 | 114, 77, 52 |
| `needles/`  | under the spruces: needles, twigs and a few leaves (needles) | [forest_leaves_04](https://polyhaven.com/a/forest_leaves_04) | 1.5 | 130, 95, 59 |
| `mud/`      | stream banks: dark damp mud with small leaves (mud) | [mud_forest](https://polyhaven.com/a/mud_forest) | 2.35 | 53, 36, 18 |
| `path/`     | beaten-earth path with stones (path) | [forest_ground_04](https://polyhaven.com/a/forest_ground_04) | 3.15 | 106, 90, 68 |
| `grass/`    | clearing: short grass with reddish fallen leaves (grass) | [leafy_grass](https://polyhaven.com/a/leafy_grass) | 2.0 | 151, 132, 89 |
| `rock/`     | steep slopes and banks: rock with moss and lichens (rock) | [mossy_rock](https://polyhaven.com/a/mossy_rock) | 3.0 | 109, 107, 87 |
| `gravel/`   | stream bed: rounded river pebbles (gravel) | [ganges_river_pebbles](https://polyhaven.com/a/ganges_river_pebbles) | 2.16 | 128, 117, 105 |

## `models/` — 3D models (Poly Haven, glTF 1K)
Each folder has `<name>.gltf`, `<name>.bin` and `textures/` (colour, GL normal, arm or roughness, 1K JPG).
Many files contain several variants side by side ("Pieces" column): they can be separated
in the editor. Sizes in metres (width x height x depth of the whole file). All the materials
are double-sided. "MASK" = leaves cut out with alpha scissor, "BLEND" = true transparency.

| Folder | What it is | Triangles | Pieces | Size (m) | Alpha |
|---|---|---|---|---|---|
| `rock_moss_set_01/` | 6 mossy boulders (5–16k tris each) | 63 127 | 6 | 8.0 x 1.8 x 6.9 | no |
| `rock_moss_set_02/` | 7 lower mossy boulders (~8k tris each) | 57 647 | 7 | 8.3 x 1.4 x 3.4 | no |
| `rock_07/`          | brown stone (32 cm) | 14 844 | 1 | 0.17 x 0.14 x 0.32 | no |
| `rock_09/`          | flat stone (15 cm) | 12 416 | 1 | 0.07 x 0.03 x 0.15 | no |
| `rock_face_01/`     | layered rock wall, for high banks | 20 174 | 1 | 5.0 x 3.6 x 3.8 | no |
| `rock_face_02/`     | rock wall with moss | 29 566 | 1 | 2.7 x 2.5 x 2.1 | no |
| `fern_02/`          | 4 ferns | 6 232 | 4 | 2.0 x 0.43 x 1.7 | MASK |
| `shrub_sorrel_01/`  | wood sorrel (Oxalis), undergrowth seedlings | 3 319 | 11 | 0.35 x 0.06 x 0.15 | MASK |
| `shrub_03/`         | 4 seedlings/young twigs (~0.4 m) | 8 287 | 4 | 1.4 x 0.40 x 0.15 | MASK |
| `shrub_02/`         | 4 undergrowth shrubs (1.2–1.7 m) | 27 254 | 4 | 6.6 x 2.5 x 2.5 | MASK |
| `weed_plant_02/`    | 5 low weeds | 11 116 | 5 | 2.1 x 0.08 x 0.29 | MASK |
| `nettle_plant/`     | 6 nettles (small, 6–22 cm) | 31 304 | 6 | 1.1 x 0.22 x 0.10 | MASK |
| `moss_01/`          | 12 moss tufts (a few cm) | 204 | 12 | 0.22 x 0.04 x 0.03 | BLEND |
| `grass_medium_02/`  | 5 grass tufts (12–43 cm) | 7 842 | 5 | 1.3 x 0.41 x 0.43 | BLEND |
| `dry_branches_medium_01/` | 3 dry branches on the ground (0.8–1.3 m) | 16 803 | 3 | 1.1 x 0.34 x 1.3 | no |
| `tree_stump_01/`    | stump with roots | 41 046 | 1 | 1.4 x 0.57 x 1.6 | no |
| `dead_tree_trunk_02/` | fallen trunk (4 m): heavy, use 1–2 | 83 128 | 1 | 4.1 x 1.1 x 1.1 | no |

## `leaves/` — leaf and grass-blade atlases (ambientCG, 1K PNG)
Only the maps that are needed: `*_Color.png`, `*_Opacity.png`, `*_NormalGL.png`, `*_Roughness.png`.
They are photos (photogrammetry or "multi-angle"), not procedural.

| Folder | What it contains | Source |
|---|---|---|
| `LeafSet012/` | oak, dry leather-coloured leaves: 8 leaves, 2 columns x 4 rows (1024x1024) | [LeafSet012](https://ambientcg.com/view?id=LeafSet012) |
| `LeafSet030/` | pointed-lobe oak, orange-rust-brown: 16 leaves, 4x4 (1024x1024) | [LeafSet030](https://ambientcg.com/view?id=LeafSet030) |
| `LeafSet028/` | small maple yellow/orange/red/brown: 16 leaves, 4x4 (1024x512) | [LeafSet028](https://ambientcg.com/view?id=LeafSet028) |
| `LeafSet024/` | **green** beech (to be recoloured copper/yellow): 9 leaves, 3x3 (1024x1024) | [LeafSet024](https://ambientcg.com/view?id=LeafSet024) |
| `Foliage007/` | thin grass: 9 single stems, 3x3 (1024x1024) | [Foliage007](https://ambientcg.com/view?id=Foliage007) |
| `Foliage005/` | 3 horizontal grass blades, 2 green and 1 dry (1024x512) | [Foliage005](https://ambientcg.com/view?id=Foliage005) |

There is no photographed fern atlas on ambientCG: for the ferns `models/fern_02/` is used.
