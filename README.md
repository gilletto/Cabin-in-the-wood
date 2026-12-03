# Woodland: workbench prototype

Free-form first-person woodworking, Godot 4.7 (GDScript, Forward+, Jolt).

## Getting started
Open the folder with Godot 4.7 and press F5 (main scene: `scenes/workbench.tscn`).

## Controls
| Control | Action |
|---|---|
| Left button | use the tool |
| Right button + drag | rotate the piece |
| Alt + left button + drag | rotate the piece (handy on a trackpad) |
| Shift + right button (or Alt + Shift + left) | move the piece |
| Trackpad: pinch or two fingers | zoom in / out (with Shift: move the view) |
| "View" panel on the left | aligns the piece: Top, Bottom, Front, Back, Left, Right, 3/4 |
| Numpad 7 / 1 / 3 (Ctrl = opposite), 5 | the same views, as in Blender |
| Arrows | rotate the piece in 15° steps (with Ctrl: 90°) |
| Shift + ← / → | turn the piece in the screen plane (standing / lying); with Ctrl: 90° |
| ‹ 90° / 90° › buttons | same as above, from the "View" panel |
| P | perspective / orthographic view |
| V | saw: vertical / horizontal cut on screen |
| Mouse wheel | zoom in / out |
| Middle button or WASD | move the view |
| Q / E | turn the piece |
| 1-8 or click on the icons | change tool |
| Z (hold) | rewind: one step, then faster and faster (up to 100 gestures). Not during a gesture; gestures that remove no wood don't count |
| T | sandpaper grit: coarse (flattens ridges and steps) / fine (smooths) |
| G | guide shape: off → visible → visible and protected |
| M | shape to carve: spoon, egg, bunny (new raw piece) |
| K / Ctrl+K | stopwatch: start-pause / reset (also with the buttons at the top) |
| 8 | scraper (finishing) |
| Shift (held) with knife, gouge, drawknife | thin pass (0.6 / 1 / 0.8 mm) for the last millimetres |
| C | sample spoon: the shape already carved in the wood, placed on the bench on the left |
| F4 | graphics quality: Low / Medium / High |
| F6 | graphic style (comparison): Current / Neutral realistic / Warm semi-realistic / Stylized |
| Ctrl+Z | undo |
| R | put the piece and the view back |
| N | new raw piece |
| Del | clear the table |
| F3 / H | performance counter / help |

Gestures: axe = hold and release; chisel = click; knife and gouge = drag;
saw = click on the light-blue line and move the mouse back and forth along the line; sandpaper = rub.
The vertical saw comes down from the top of the screen; the horizontal one (V) enters from the side of the piece
closest to the cursor. In both cases the blade advances along the line and cuts through the whole thickness as it
goes, so the kerf you see is straight all the way down.
The saw plane locks at the click and does not follow the mouse (moving the mouse only saws). If you
click while the piece is still turning towards a view, the cut applies to the final pose, so it
stays straight. When you release the button the cursor returns to the kerf; clicking again within 3 mm of the kerf the blade
resumes the same cut at the same depth instead of opening a new one beside it.
While sawing you can turn the piece to look at the cut: right button + drag, or Alt
held (trackpad), arrows, Q/E or the views. The cut plane is attached to the piece and turns with it; from
any angle a click inside the kerf resumes the cut. The light-blue line is thin and
light, while sawing it covers only the part still to be cut and disappears when the plane is not
seen edge-on.
Test: `godot --path . -- --saw --shots=<folder>`.

Knife and drawknife in orthographic view work "as you see them":
- near the outline of the piece (within ~6 mm) the blade rests on the profile and trims it in a straight
  line, 2.2 mm per pass, through the whole thickness: the outline you see is the one you cut, so
  you can follow the pencil lines. You can even start just outside the wood;
- in the middle of a face the blade rests flat on the face turned towards you and flattens it
  by 2.2 mm along the gesture.
In perspective (3/4 view or free rotation) the knife is free as before.
Test: `godot --path . -- --knife --shots=<folder>`.

Knife and gouge keep the height of the pass: they cross an empty groove without
falling into it and resume on the ridge. The plane of the pass is the average plane of the surface
around the cursor (about 6 mm), so a small bump under the cursor does not twist it.
Only one curl grows on the blade, and it comes off on release, when the edge exits into
the void or when it becomes too long.

Cut preview (knife and gouge): blade footprint + an arrow in the direction
of the cut. Light blue = ready, yellow = removing wood, grey = the blade is passing through the void.
The knife cuts in a straight line: the direction locks after 3 mm and the blade can only
advance; to change direction you release and start again.

Orthographic view: the face views (Top, Front, etc.) switch to orthographic by themselves,
without perspective, as in 3D editors: a straight line on the screen is straight on the piece too.
The 3/4 view, free rotation with the right button and R go back to perspective; the arrows
(15° steps) do not change the view. With the saw selected a light-blue strip, as wide
as the cut, shows where the blade will come down: in orthographic it is a straight vertical line.

The guide shape (`scripts/wood/guide_shapes.gd`, for now a spoon) can be seen through the
wood; in "protected" mode the tools only remove the wood outside the shape.
With the shape on, the wood is also marked "in pencil", as a carver would:
- graphite-grey pencil line: the shape seen from above (on the top and bottom faces), the
  side profile (on the side faces) and, later in the work, the exact point where the
  surface meets the final shape. The waste wood outside the outline stays clean;
- blue lines (contour lines): how much is missing to reach the shape, one every 1.5 mm (bolder every
  3 mm). While hollowing the bowl the rings tighten and disappear;
- solid red (the only red): you have dug too much, more than 1 mm inside the shape;
- next to the cursor: "4.5 mm to go", "on the shape" or "too much: 1.3 mm".

Knife: the edge sits across the cut, the blade almost lying down and the handle towards you
(as in real carving). The cut plane ignores the points beyond the edges of the piece, so
the blade does not "jump" onto the wood behind.

At the end of a gesture the wood slivers thinner than about 2 mm come off and become shavings,
and a background check drops the pieces left isolated (before, this only happened with the saw).

Sandpaper: it smooths and flattens like the "smooth" tool of a terrain editor, but
it follows the curve of the piece and **never adds wood**. Under the paper it computes a
smooth surface (plane plus curvature) resting on the valleys, like a pad that touches the ridges first,
and lowers only what sticks out: ridges, steps and facets are flattened, the curve of the handle and
of the bowl stays, sharp edges are rounded. Where it is already smooth it hardly wears anything.
The coarse grit flattens the big marks, the fine one finishes the ripples.
Test: `godot --path . -- --sandpaper --shots=<folder>` (2 mm deep gouge grooves:
height difference from 1.4 to 0.5 mm, smooth area worn by 0.05 mm, no cell filled).

## Shapes
`scripts/wood/guide_shapes.gd`: spoon, lying egg (60 × 40 mm) and sitting bunny
(85 mm tall along the piece: worked with the piece standing). The pencil marks are also there
on the end faces (end view), for the shapes worked standing.

## Scraper (8)
Finishing tool: rubbing it lowers the surface under it by a uniform veil
(0.4 mm per pass, 0.15 mm with Shift, 12 mm footprint) following the curve, concave or
convex. It is for the last tenths after the knife; it touches only the face under the blade,
not the opposite side of a thin part. With the shape on, the footprint turns red where
you would wear away the shape.

## Knife in orthographic: cuts down to the cursor
On the outline the new edge goes where you click: from 0.4 to 5 mm below the edge (6 mm for the drawknife).
Far from the line you take thick slices, close to it thin ones; the preview line is the
outline that will remain. Clicking outside the wood leaves the standard 2.2 mm pass.

## Stopwatch
At the top centre (K start/pause, Ctrl+K reset): to measure how long it takes to carve a
shape and compare it with the estimate of the automatic player (goal: egg ~10 minutes,
spoon and bunny 10-15).

## Preview: what the pass will leave
With the shape on, knife, gouge and drawknife predict how much wood will remain above the shape
after the pass, looking at the whole slice the blade takes away (also above the blade, at the sides and
1 mm ahead) and the straight line the knife really runs along. Light blue = fine, orange =
last pass, red = you would go beyond the shape by more than 1 mm; next to the cursor appears
"this pass goes beyond by X mm". Sandpaper says "here you wear away the shape".

## Tolerance
A single tolerance for previews, texts and marks on the wood (`TOL_ON` / `TOL_OVER` in
`wood_piece.gd`): you are "on the shape" if at most 0.6 mm of wood remains above the shape or if
you have dug at most 1 mm inside. Red appears only beyond 1 mm. It is a relaxed game:
tenths of a millimetre that the eye can't see don't count. `surface_report()` returns
`within_tolerance_pct`, the part of the surface "on the shape" for the game.

## Measurements and analysis
`surface_report()` measures the real surface (surface point interpolated on each edge
of the grid, distance from the mathematical shape). `godot --path . -- --analysis` shows the limit
of the representation: a perfectly carved piece has an error of 0.004-0.009 mm, so the
1.5 mm SDF grid is not a limit. (The old "deviation" and "within 0.75 mm" measures are read
on the grid nodes and reward whoever leaves wood: take them with caution.)
Test of the careful player (stops at red, thin passes for the last mm):
`godot --path . -- --spoon --ortho --shape=egg|bunny|spoon --shots=<folder>`
(`--careless` = the previous behaviour, which does not look at the preview).

## Graphic styles compared (F6)
F6 (in the cabin, also at the bench, and in the standalone bench) switches between four "looks" to choose
by eye, on your own computer, the graphic direction:
- **Current**: everything procedural, exactly as before (it is the starting style);
- **Neutral realistic**: the CC0 photos in `assets/textures/` (Poly Haven) at full strength on
  floor, table, wall logs, fireplace stones and bark of the raw piece; whiter
  lights (~5000 K), no grading;
- **Warm semi-realistic** (the recommended one): the same photos but tamed (softer relief,
  tint brought closer to the procedural one without darkening, bark without the moss
  green, table with a bit of the procedural honey under the photo), warm lantern and lamp
  (~2700-2900 K), golden Sun, light warm grading, a touch of glow and fog (fog
  only at High quality);
- **Stylized**: no photos, flatter and softer colours, less relief and fewer knots, a little more
  ambient light (the blacks stay).

In all styles the fireplace logs and the burning wood, the rug,
the cloth and the objects (jars, books, ironwork) stay procedural: the comparison concerns boards, walls, stones and the
piece on the bench. At Low quality the photos give only the colour (no normal map or AO/roughness:
one read per pixel instead of three); the first time you switch to a style with photos
there is a short wait while they load.

The carved wood inside always stays procedural: the bark photo goes only on the
outer surface of the raw piece, in the two realistic styles. The style changes only colours,
intensity and textures: ambient occlusion, fog and glow stay on or off according to the
quality (F4). With `--look=N` (0-3) you start from a different style.
Comparison photos: `godot --path . res://scenes/cabin.tscn -- --looks --shots=<folder>` saves for
each style the room (`look0_a_cabin.png` ...), the lit fireplace, the raw piece at the bench and the
same piece after a few passes; `godot --path . res://scenes/workbench.tscn -- --looks --shots=<folder>`
takes only the bench photos. At the end check that style 0 puts everything back as it was.

## How it is built
- `scripts/wood/wood_piece.gd`: the piece is an SDF grid (1.5 mm cells). The tools remove
  material; only the touched blocks are recomputed, on threads. After a saw cut a background
  check finds the detached parts, which become offcuts (`offcut.gd`).
- `scripts/wood/surface_nets.gd`: turns the grid into triangles. It is the part to port to C++
  if the counter asks for it.
- `shaders/wood_grain.gdshader`: volumetric grain (rings, sapwood, bark, fibres) computed
  from the 3D position: every cut shows the right grain, without textures.
- `scripts/tools/tool_controller.gd`: gestures and models of the tools.
- `scripts/fx/chip_system.gd`: shavings with physics, then "frozen" into a MultiMesh when they stop.
- `scripts/ui/hud.gd`: tool bar and millisecond counter.
- `scripts/level/look_presets.gd`: the graphic styles (F6). It finds environments, lights (not the
  fire ones) and materials of boards, logs, stones and the wood of the piece, remembers the starting values and
  sets the `detail_*` / `bark_*` / `stylize` parameters of the shaders; it loads the photos only once
  and computes the warm grading as a small 3D LUT.

Gouge: it follows the surface as it was at the start of the pass (it does not sink into the groove it
is digging) and always digs at the same angle; each pass removes ~3 mm, entering gently.
Drawknife (7): like the knife but with a 36 mm blade and a 3 mm bite, for roughing out.

## Sample spoon
With C the finished spoon appears on the bench, obtained directly from the shape (wood of the
raw piece ∩ shape), with the same grain. It is for comparing shape and proportions.
`godot --path . -- --reference --shots=<folder>` photographs it from several sides.

## Spoon test
`godot --path . -- --spoon --shots=<folder>`: an automatic player carves the spoon
of the shape (visible only, not protected) with all the tools, saves the photos and prints how much
of the spoon is intact, how much excess wood remains and an estimate of the time for a player.
With `--ortho` after the saw it trims the outline (Top view) and profile (Front view) with the knife in
orthographic, like a player following the pencil lines; with `--saw-only` it stops after the saw.

## Automatic test
`godot --path . -- --autotest --shots=<folder>` uses all the tools by itself, saves screenshots
and prints the timings. With `--perf` it compares the cost per frame in different configurations.

## Test watchdog
Every test run (any test flag such as `--shots=`, `--forest`, `--spoon`, `--scenario=`, or a
script started with `-s`) is watched by the `TestWatchdog` autoload (`scripts/util/test_watchdog.gd`):
- after `--timeout=<seconds>` (default 900) the test is ended (exit code 2);
- if the main loop freezes for `--stall=<seconds>` (default 120), the process is killed
  (exit code 1).

Both print a `WATCHDOG:` line and write `TIMEOUT.txt` / `STALLED.txt` into the `--shots=` folder.
Long tests (the spoon test takes ~20 minutes on a laptop) need a longer `--timeout=`.
In normal play the watchdog does nothing.

## Worlds and seeds
The start screen (`scenes/start_screen.tscn`, the main scene) offers two kinds of world:
- **The cabin forest** (seed 0): designed by hand. Its terrain is saved
  (`tools/forest/generate_forest.gd`), its border and any piece you add under `HandPlaced` in
  `scenes/forest.tscn` are real nodes you can move in the editor.
- **A new forest** from a seed (a number or any word): the tilt of the land, a hill, the cold
  side where spruces grow, the clearing around the cabin, the route of the stream (downhill,
  away from the cabin) and of the path (from the door, least steep way, one ford if it
  crosses the stream), the border and all the trees are generated during the loading screen
  (`forest_layout.gd`, `terrain_builder.gd`, `border_plan.gd`). Same seed, same forest.
  The cabin never moves: every world is built around it.

The seed is kept by the `World` autoload (`scripts/util/world.gd`); `-- --seed=<n>` starts a
world directly (tests). In game a message shows the seed of the forest.

**Previewing a seed in the editor**: in `scenes/forest.tscn` select `WorldPreview`, set
`world_seed` (or `Random seed`, or a word in `seed_word` + `Use word`) and press
`Generate preview`. The world appears in the editor (nothing is saved); `Clear preview` removes
it. With seed 0 the preview adds the automatic forest around your hand-placed pieces, so you see
where the automatic trees go while placing pieces.
`godot --headless --path . -s res://scripts/tests/world_map_test.gd -- --out=<folder> --seeds=1,2,3`
draws top-down maps (relief, stream, path, ford) of many seeds in a second each.

## Language and translations
The code and its texts are in English. Every text the player sees goes through `tr()` and
is listed in `localization/strings.csv` (columns `keys,en,it`: the key is the English text
used in the code, `en` is what is shown in English, `it` the Italian translation). Edit the CSV
(UTF-8, comma separated: VS Code or LibreOffice; Excel in Italian saves with semicolons) and
Godot reimports it. The game starts in English; `-- --lang=it` starts it in Italian
(`scripts/util/locale.gd`). Another language = another column.

## To do later
Ideas and known issues are collected in [docs/BACKLOG.md](docs/BACKLOG.md).
- Fireplace (after the wood prototype): burn the carved pieces you don't like.
  It needs interaction with the environment: picking up objects, carrying them around and dropping
  them (for example into the fireplace). The offcuts (`offcut.gd`) already have their own SDF grid.

## Notes on physics
The piece and the shavings are a few millimetres across: in `project.godot` the Jolt settings
(`penetration_slop`, `speculative_contact_distance`) are reduced to the millimetre scale.
With the default values (2 cm) the shavings made the frame rate collapse.

## Cabin and fireplace
The main scene is now `scenes/cabin.tscn`: a log cabin in the evening, with the bench
and a fireplace. `scenes/workbench.tscn` still opens on its own, as before.

**On foot**: WASD walks, Shift runs, the mouse looks. With the crosshair on the bench, the fireplace
or the chair, E enters. F lights the fire while looking at the fireplace. Esc frees the mouse (a click
takes it back), F3 performance, F4 quality, F6 graphic style.

**Bench**: everything as before. Esc goes back to the room.

**Fireplace** (free cursor):
- click on the bag: take a log (Shift: kindling). Drag a log to move it; a
  short click holds it in your hand and the next click sets it down gently;
- wheel or Q/E turn it, Shift+wheel tilts it, R straightens it;
- right button: you drop it, or put it back in the bag if you are close; Space throws it gently;
- Alt+click (or pressed wheel): poker, also on the embers;
- F lights (firelighter under the lowest and thinnest piece), 1-4 time x1/x3/x10/x30,
  H help, right button dragged to look around, Esc to go back to walking.

**Seated**: the mouse looks (within a certain angle). F lights, 1-4 changes the time, E or Esc
stands you up.

### What it simulates
- **Logs**: round, half, quarter, knotty and kindling of beech, oak, birch and spruce,
  with different moistures. Each has an SDF shape and surface patches (sections of 4 cm × 8 sectors)
  with temperature, water, pyrolysis gas, char thickness, ash and flame.
- **Heat balance** (`combustion.gd`):
  - radiation between the logs with view factors, flames that rise and heat what is
    above, embers below, hearth walls that heat up;
  - piloted ignition at ~330 °C, damp wood stays at 100 °C until it dries;
  - the char insulates and slows the flames, then burns as an ember and becomes ash.
- **Behaviours that emerge**: a lone log goes out, two or three close together (better one
  across the top) keep burning. The logs are consumed, split and collapse, and the char
  falls into the ember bed, which relights the new wood. Crackles, sizzles and sparks
  come from the model's events.
- **Flames**: fluid on the graphics card (compute shader: buoyancy, vortices, combustion with
  oxygen, the logs as obstacles), drawn with raymarching and black-body colour. Without
  RenderingDevice (Compatibility or headless) particles are used.
- Time: 1 s of game at x1 equals 6 s of real fire; a well-built fire lasts about ten
  minutes at x1.

### Tests
- `godot --path . -- --cabin --shots=<folder>`: tour of the cabin, bench, fireplace, chair,
  costs per quality.
- `godot --path . -- --fireplace --shots=<folder> [--time-scale=10]`: stack from the bag, lighting,
  photos from the station and from the chair, fire state printed.
- `godot --headless --path . res://scenes/tests/fire_model_test.tscn --fixed-fps 60 -- --scenario=three_logs`:
  the combustion model on its own. Scenarios: `lone_log`, `three_logs`, `kindling_teepee`,
  `wet_log`, `embers_relight`, `collapse`, `perf`.
- `godot --headless --path . res://scenes/tests/fire_integ_test.tscn --fixed-fps 60 -- --stack=crossed --time-scale=10`:
  the real fireplace without a window, with the state of every log.
- Other test scenes in `scenes/tests/fire_*.tscn`: fluid, wood look, station.
- Any other flag (`--views`, `--spoon`, ...) goes straight to the bench, as before.

### Files
- `scripts/level/`: cabin, player, HUD and wall construction.
- `scripts/fire/`: `fireplace.gd` and `fire_station.gd` (fireplace and interaction),
  `hearth_builder.gd`, `log_bag.gd`, `log_factory.gd` and `firewood.gd` (the logs),
  `combustion.gd`, `ember_bed.gd`, `fire_sim.gd` (fluid), `fire_fx.gd` and `fire_audio.gd`
  (light, sparks, recorded sounds with synthesized ones as a fallback),
  `bark_textures.gd` (photographic bark and differences of the inner wood).
- `shaders/fire/`: `sim_*.glsl` kernels, `fire_volume`, burning wood, embers, stone, bag.
- `shaders/level/`: walls, sky, rug.

### Textures and sounds: where they come from
All CC0, the full list is in `CREDITS.md`.
- Log barks: `assets/textures/logs/README.md` (beech ambientCG Bark005, oak
  Poly Haven jolcham_oak_bark_01, birch cgbookcase Birch Bark 01, spruce ambientCG Bark014).
  They are only seen in the realistic styles (F6), like the bark of the piece on the bench.
- Cabin and bench textures: `assets/textures/README.md`.
- Fireplace sounds: `assets/audio/fire/README.md` (15 Freesound recordings, with link, author
  and cuts of each file; the originals are in `assets/audio/fire/originals/`).
- Bench sounds and fireplace object sounds (bag, logs, grate, firelighter):
  `assets/audio/wood/README.md`. Footsteps (wood indoors; outside leaves, grass, dirt, mud,
  gravel, rock, water according to the terrain texture): `assets/audio/footsteps/README.md`.
  All CC0 Freesound recordings: no sound is generated by code any more, except the fallbacks
  of `fire_audio.gd`, which don't play as long as the files are there.

### To do (fireplace)
Postponed on request, to be resumed:
- **Final check** of the new flame motion (evolving noise, room air):
  at all qualities and at x1/x10/x30, in the cabin. Test: `scripts/tests/fire_motion_test.gd`
  (`--mirror`, `--real`). If the tongues look thinner: `vorticity` from 16 to ~20 in `fire_sim.gd`.
- **Sounds**: listened to and approved for now, full check at the end. Re-check the licenses
  on the Freesound pages. The poker still doesn't sound when you poke (it has to be wired up in
  `fire_station.gd`); the ignition sound now exists (`fire_puff_*.wav`), its volume in `fire_audio.gd` was tuned for the synthesized one: to be listened to.
  Weight: ~26 MB of WAV + 31 MB of originals (they can be converted to OGG).
- **Embers in the logs**: there is no reliable phase in which the log stays whole and smoulders; today the
  char falls into the ember bed.
- **Collapse**: the `collapse` test succeeds 2 times out of 4.
- **Stack**: the fire depends a lot on the arrangement (the crossed one always works).
- **Throws**: a kindling stick thrown against the iron of the grate sometimes goes in by a few mm.
- **Bag**: it always shows the same 5 logs and doesn't change when you take one; decide whether
  it should show the real logs and have a limited quantity.
- **Bench leftovers in the fireplace**: take the offcuts and carved pieces and burn them
  (needs picking up, carrying and dropping; the offcuts already have their own SDF grid).
- **Performance**: at High quality the graphics card reaches ~21 ms; the meshes of the logs that are
  consumed are still built on the main thread.
