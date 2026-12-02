# tools/eztree — tree generator

Generates the GLB models in `assets/nature/trees/` headlessly (Node, no browser and no Godot)
using the **EZ-Tree** library by Dan Greenheck
(`@dgreenheck/ez-tree@1.1.0`, MIT licence, https://github.com/dgreenheck/ez-tree)
and three.js 0.170.0 (MIT).

## Regenerating

```sh
cd tools/eztree
npm install                     # creates node_modules/ (must NOT be committed)
npm run generate                # = node generate_trees.mjs --out ../../assets/nature/trees
npm run validate                # rereads the GLBs and checks counts, bounds, normals, UVs
```

Useful options of `generate_trees.mjs`:

- `--only beech,spruce` regenerates only some species;
- `--previews <folder outside the project>` writes a PNG silhouette (front and side view,
  12.5 px/m, blue little figure = 1.8 m, lines every 5 m) to check the shape;
- `--modules <node_modules path>` if the dependencies are installed elsewhere.

The output is deterministic: same seed and same options = same files, byte for byte.

## Files

- `generate_trees.mjs` — species parameters (`SPECIES` object), generation, touch-ups, export.
- `lib_glb_png.mjs` — minimal GLB and PNG writer/reader, without dependencies.
- `validate_glb.mjs` — validation.
- `.gdignore` — makes Godot ignore this folder (node_modules contains images).

## What it does beyond EZ-Tree

EZ-Tree is imported as it is; the script gives it a fake `document` (the package textures are
never loaded) and replaces two methods of the `Tree` prototype:

1. `generateBranch`: recomputes the bark UVs (U around the branch with whole repetitions,
   V along the branch in proportion to the metres, ~1 m per repetition; branches that continue the same
   axis inherit V) — the original alternates V=0/1 at every section.
2. `generateChildBranches` (spruce only): branches in tiers/whorls.

After generation: flare and buttresses at the base of the trunk, extension of the trunk
underground (0.5–0.6 m), corrected normals for the leaf cards, smaller cards at the top
of the spruce, slight lean (oak 2.5°, birch 4°), V flipped for the glTF convention.
