# Forest trees (autumn)

GLB models generated with **EZ-Tree** by Dan Greenheck (library `@dgreenheck/ez-tree@1.1.0`,
MIT licence) by a Node script in `tools/eztree/`, without Godot and without a browser.

## What is here

| Folder | Species | Adults | Young |
|---|---|---|---|
| `beech/` | beech (Fagus sylvatica): straight smooth trunk, first branches at ~7 m, domed crown | `beech_1..3` (18.9–21.5 m) | `beech_young_1..2` (4.4–5.6 m) |
| `oak/` | oak (Quercus robur/petraea): thick trunk, crooked branches, wide irregular crown | `oak_1..3` (14.7–18.4 m) | `oak_young_1..2` (3.5–4.4 m) |
| `birch/` | birch (Betula pendula): slender, slightly leaning, oval light crown | `birch_1..3` (14.2–17.7 m) | `birch_young_1..2` (3.7–5.3 m) |
| `spruce/` | Norway spruce (Picea abies): straight, conical, branches in whorls almost down to the ground | `spruce_1..3` (19.8–24.2 m) | — |

Each GLB has **one mesh with two surfaces**: surface 0 with material `bark`, surface 1 with material
`leaves`. The materials inside the GLB are only placeholder colours, without textures: in Godot they must
be replaced (Import → Materials → "Use external", or `surface_set_material` / material override
per surface, or directly in the MultiMesh).

- **Units**: metres, trunk base at the origin, +Y up.
- **The trunk continues underground** by 0.5–0.6 m (negative y), so that on sloping terrain the
  base does not look detached. At the base there is a slight flare with buttresses.
- **Bark UVs**: U goes around the branch (from 0 to a whole number of repetitions), V runs along
  the branch, about 1 m of bark per repetition → a **tileable** texture with
  repeat enabled is needed. The vertical grain of the photo must run along V.
- **Leaf UVs**: each card (a quad, two crossed cards per twig) has full 0..1 UVs, with the
  stalk at the bottom (v = 1). They go with a twig texture with alpha (alpha scissor ~0.5),
  double-sided material.
- **Triangles**: bark 8.7k–11.4k and leaves 3.4k–6k per adult tree; young 2.5k–3.2k + 1.9k–2.2k.
  Precise data in `trees.json`.

`trees.json` contains, for each file: height, crown radius (95th percentile and maximum),
crown centre, height where the crown starts, trunk radius at 0.3 m and at 1.3 m (diameter at breast
height), lean, bounds, triangles, seed and **all the EZ-Tree options** used. Handy
for collisions (trunk capsule) and for spacing the trees naturally.

## Textures

In `_texture_eztree/` there are the 4 EZ-Tree leaf textures (ash, aspen, oak, pine; MIT) and the
note on the CC0 barks (ambientCG, Poly Haven). The EZ-Tree leaves are green: for autumn
they must be tinted or replaced with the ones in `assets/nature/leaves/`.

## Licence

- The EZ-Tree code is MIT (© 2024 Daniel Greenheck, text in `_texture_eztree/LICENSE_EZ-Tree_MIT.txt`).
  The generated geometry is produced by our script with that library: it can be used freely
  in the game, even commercially; we keep the MIT notice anyway.
- The leaf PNGs come from the EZ-Tree repository and fall under the same MIT licence.
- The script `tools/eztree/generate_trees.mjs` is ours (it contains a piece adapted from EZ-Tree,
  `generateChildBranches`, under MIT).

## Regenerating

Node (v22) with npm is needed:

```sh
cd tools/eztree
npm install
npm run generate     # rewrites these GLBs and trees.json
npm run validate     # checks the GLBs
```

To change shape, number or size edit the `SPECIES` object in `generate_trees.mjs`
(seed, variant scale, EZ-Tree options). To see the result without opening Godot:
`node generate_trees.mjs --out ../../assets/nature/trees --previews <folder outside the project>`
writes a PNG silhouette per tree. The `tools/eztree/node_modules` folder must not be copied nor
committed.
