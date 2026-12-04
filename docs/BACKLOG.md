# Backlog

Ideas and known issues not scheduled yet. Newest decisions first in each section.
When one is picked up, move it out of here (to the commit message / README).

## Ideas (from the owner)

### Forest life
- **Rocks in the stream with water effects.** Stones in the bed; foam ring around each stone and
  a V-shaped wake downstream (a small "obstacle map" baked at build time, read by the water
  shader: cheap, also in Low); splashes (droplets and mist particles) only in Medium/High, within
  ~25 m. No downloaded textures needed (noise + generated sprites).
- **Falling leaves while walking.** A particle emitter that follows the player and drops leaves
  only under broad-leaved trees (not spruces), with the species colours, tumbling and pushed by
  the same wind as the trees. ~30 in Low, 100 Medium, 250 High; in Medium/High they land and stay
  a few seconds. Also a burst when a tree falls or a trunk is hit with the axe.

### Wood and work
- **Cutting anywhere on the felled tree: trunk and branches.** Plan (agreed direction, not
  Blender pre-cut models: fixed cut points, manual work per model and per variant):
  1. tools/eztree/generate_trees.mjs already hooks EZ-Tree's generateBranch: export each tree's
     skeleton (per branch: centre line points, radius per section, parent, level) into
     trees.json next to the GLB.
  2. A felled tree becomes a set of parametric pieces (stem segments, branches) instead of one
     rigid mesh: cutting a piece anywhere splits its centre line and rebuilds two meshes with
     wooden end caps (the rings shader of the felling band); limbing = detaching a branch at
     its junction. Leaves stay with their branch.
  3. Where the axe works, a local SDF band appears around the cut (the same technique as the
     felling band at the base, generalised to any height and to branches), so chips, notch and
     kerf stay as free as today.
- **Cutting rules and guides for felled trees** (otherwise cutting never ends: tiny logs,
  hundreds of physics pieces). Each piece of the skeleton gets a category from its diameter,
  and the category decides what can be cut and how short:
  | Category | Diameter | What you can do | Shortest piece |
  |---|---|---|---|
  | Trunk | >= 15 cm | buck into logs; logs > 20 cm must be split on the chopping block (half, quarter: the LogFactory kinds) | ~25 cm |
  | Big branch | 5-15 cm | limb at the junction, buck into lengths | ~40 cm |
  | Twigs and crown top | < 5 cm | no single cuts: taken as a whole, become a bundle of brushwood (kindling, or left on the ground) | - |
  | Stump | - | stays (later: dig out or leave) | - |
  - Guide: aiming at a felled piece shows a tape along it with marks at the allowed lengths from
    the last cut (fireplace log, long log to sell); green where a cut is allowed, red where the
    leftover would be shorter than the minimum. The cut snaps to the nearest mark within a wide
    tolerance.
  - A leftover end shorter than the minimum is not a piece of its own: it joins the kindling.
  - Physics budget: only logs and big pieces are rigid bodies; brushwood and small leftovers are
    simple debris or bundles.
- **Bucking the felled trunk into firewood logs**, picking them up and carrying them (also to the
  fireplace: see the burn idea). The logs come from the real trunk: diameter from its profile at
  that height, length from the two cuts, species and bark of the tree, passed to LogFactory
  (already parametric). Today the fireplace logs are generated at random by LogFactory and are
  not linked to the felled trees.
- **Burning unwanted pieces in the fireplace**: needs pick up / carry / drop interaction.
- **A crate where wood is sold** (from Arbor Simulator's idea): put wood in, it is sold.
- **Felling young trees** (today only adult trees can be felled: young ones are too thin for
  the notch logic).
- **Hand saws for the felled trees: bow saw and hand saw** (decided by the owner): manual,
  not mechanical, so they fit the "no chainsaws" choice. Bow saw for bucking trunks and big
  branches (clean square cuts, natural with the tape guide's marks); hand saw for branches and
  shorter work. The axe stays for felling, limbing and splitting. The bench already has a saw
  (bench_saw sounds, tool_controller.gd): reuse its stroke feel where it fits.
- Chainsaws: decided against (axe and hand saws only).

### World
- **More tree models and species from EZ-Tree.** Today: beech, oak, birch (3 adults + 2 young each) and
  spruce (3 adults). New species (e.g. pine, larch, maple, ash) or more variants per species come from
  `tools/eztree/generate_trees.mjs` (a `SPECIES` entry: EZ-Tree options, bark textures, leaf texture,
  autumn palette, wood colours, density and bite in felling_tree.gd / log_factory.gd). Each new model
  adds: a GLB (~0.3-1 MB) and a `.skel` (~40-120 KB) in git, one impostor in the atlas (load time and
  VRAM), one bark material and one MultiMesh group per 16 m chunk it appears in (draw calls), and more
  (model, scale) pairs in the felling band cache (each ~1.5 MB when prepared; the cache cap by quality
  bounds the total). Check with the --forest perf views on Low before adding many.
- **Seasons**: palettes, terrain mix and snow as parameters of the same forest.
- **Saving**: felled trees, chosen seed, carried/placed objects, fireplace state.

## Polish
Suggested order: 1) felling band cache, 2) evening canopy and High haze, 3) volume panel, then
the rest.

- **Felling band cache on disk (shorter loading).** Loading a world takes ~50-60 s in Low,
  25-30 s of it for the felling bands. The bands depend only on model file and scale, never on
  the seed: save them in user:// (keyed by model, scale and a version number of the felling
  code) the first time, load them in 1-2 s afterwards, for every world. Same for the impostor
  atlas. Optional: scale step 0.1 instead of 0.05 (about half the bands); prepare at load only
  the bands of the trees near the cabin and the rest in background threads during play.
  Expected: ~20-25 s.
- **The last second of freeze after "Play".** The cabin's _ready still spends ~1 s on look
  presets (0.34 s), exterior (0.2 s), forest nodes (0.23 s) and cabin builder (0.16 s). Quick
  fix, as for the fireplace: the cabin puts up its loading screen first thing in _ready and
  does these parts in the following frames, one per frame (looks before the player can see the
  cabin, which the forest loading guarantees). Final fix: "bake" the script-built cabin into a
  scene file, loaded in the background from the start screen.
- **Fireplace start** (~1.3 s, now hidden behind the loading screen): the 5 decorative logs in the
  bag are generated by script (~0.4 s: keep a pool generated once and saved, or build them in a
  thread); the fire simulation and effects (~0.9 s: GPU shaders, buffers, 3D textures) could be
  created only when the fire is first lit (a small hitch at ignition, to hide behind the
  firelighter animation).
- **Clearer editor guide labels** (hand_area_gizmo.gd): side labels "Border trees planted by the
  tool — HandPlaced/Border/North"; a label at the centre of the map "Anything under HandPlaced
  joins the forest, anywhere"; a toggle to hide the guide.
- **Forest test views for seed worlds.** Compute the views from the layout instead of fixed
  positions: from the path 6 m before the ford looking at the stones, from a bank along the
  stream, and a straight top-down view (a real map of the generated world).

## Known issues (with the planned fix)
- **Bark: streaks on trunk sides and a change of scale at 2.4-3 m.** Two causes, seen on
  2026-12-04 (fell/bark tests):
  - the EZ-Tree trunk has only 10 sides (`segments: { 0: 10 }` in generate_trees.mjs): when a
    flat side is seen edge-on, texture filtering smears it into a vertical strip of horizontal
    streaks (clear on spruces, forest tree and felling band alike). Fix: 16-20 sides for the
    trunk only (a few hundred triangles per tree), regenerate the models.
  - the trunk bark has two mappings: the cylindrical projection up to 3 m (0.6 m per repetition,
    shared with the felling band) and the model's UVs above (one repetition = 2*pi*r0/nU, about
    0.8-1.1 m, and squeezed sideways as the branch tapers). In the 2.4-3 m blend the pattern
    changes size; higher up the bark looks stretched along the trunk. Fix: one bark coordinate
    system for everything (angle around the branch's own centre line, length along it, current
    radius), stored per vertex by the generator and computed the same way by the SDF bands. This
    is also step 1 of "cutting anywhere on the felled tree" (skeleton export): do them together.
- **High quality looks murky.** Volumetric fog and SSAO are tuned for the cabin interior. Tune
  them for outdoors: thinner volumetric fog, kept low (height falloff) so it shows as sun rays
  and valley haze, not a veil; weaker SSAO outside. Method: the same view in Medium and High
  side by side until High is "Medium plus detail" without the veil.
- **At "Evening" the canopy stays bright orange.** The sun goes off but the warm ambient light of
  the old cabin evening and the leaves' backlight (translucency) make the crowns glow. Fix: a
  global "night" uniform for foliage and impostor shaders (darker, no backlight); outdoors a
  cold, low ambient (moonlight), the warm one only inside the cabin (the interior reflection
  probe already does that). First check which of the two causes weighs more.
- **Far trees (impostors) differ in colour from the near ones.** The photos are taken in a
  uniform light and lit with a simplified model, without the near trees' per-tree colour
  variation. Fix: atlas of colour + normals so impostors are lit like the near leaves; the same
  per-instance colour variation; calibrate with screenshots at the switch distance; a fade
  (dither) at the switch to hide the jump.
- **Grey saw-tooth hills of the sky at the horizon** (autumn_sky.gdshader). The painted forest
  now covers most of the horizon. Fix: hill colour from the fog/horizon colour, several soft
  layered ridges, a canopy-like profile instead of teeth; or remove them.
- **Medium at the dense border: up to ~40 ms per frame on the laptop.** Measure first with the
  Godot profiler. If shadows dominate: no shadow casting for border trees beyond the first row.
  If it is leaf overdraw: fewer but bigger trees in the band, the simplified (LOD) model sooner,
  impostors for the band trees not facing the player.
- **Sound volumes still to be tuned by ear** (stream included). Make it easy for the owner:
  audio buses per group (ambience, water, fire, footsteps, bench tools, axe/felling) and a small
  panel on a key with one slider per bus, saved to a settings file; the owner tunes while
  playing, then the chosen values become the defaults.
