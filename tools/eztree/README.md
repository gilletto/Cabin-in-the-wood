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
- `skeleton.mjs` — skeleton capture, the round main-chain tube, shared bark attributes, `.skel` writer.
- `lib_glb_png.mjs` — minimal GLB and PNG writer/reader, without dependencies.
- `validate_glb.mjs` — validation.
- `.gdignore` — makes Godot ignore this folder (node_modules contains images).

## What it does beyond EZ-Tree

EZ-Tree is imported as it is; the script gives it a fake `document` (the package textures are
never loaded) and replaces two methods of the `Tree` prototype:

1. `generateBranch`: only remembers the Branch class (for the whorls).
2. `generateChildBranches` (spruce only): branches in tiers/whorls.
3. `skeleton.mjs` records, for every branch, the sections EZ-Tree builds its rings from
   (origin, orientation, radius), its parent and whether it continues its parent's axis.
   Shapes do not change: EZ-Tree draws random numbers per section, never per segment.

After generation (`skeleton.mjs` `buildTree`, see docs/design/destructible_trees.md):
- the **main chain** (trunk and its continuations to the tip) is rebuilt as a round tube:
  Catmull-Rom centre line, rotation-minimizing frames, rings every 10 cm up to 1.2 m, then
  25 cm up to 4 m, then 70 cm; 32 sides where the axe works (below 1.7 m), 16 above, 8 when
  thin; root flare by (s, θ); two rings underground (0.5–0.6 m) for sloping terrain;
- **every bark vertex** (tube and EZ-Tree branches) gets the shared bark coordinates:
  UV = (px, pz) around the pith, UV2 = (s, r_nom) along the branch (model units), TANGENT
  around the branch, COLOR_0 = (owner limb: the thick branch it belongs to, 0 = trunk; cluster id lo, cluster id hi;
  kind 0 tube / 1 branch / 2 leaf); the leaves get COLOR_0 too;
- a `<name>.skel` sidecar is written next to each GLB: the tube rings, the sections of every
  chain, chains (limbs = chains at least 5 cm thick at the base) and twig clusters. Godot reads it
  with `scripts/felling/tree_skeleton.gd`;
- corrected normals for the leaf cards, smaller cards at the top of the spruce, slight lean
  (oak 2.5°, birch 4°), applied to the skeleton as well.

`validate_glb.mjs` also checks the attributes, that the tube vertices lie on the `.skel` rings
(error in mm) and that the limb and cluster ids are complete.
