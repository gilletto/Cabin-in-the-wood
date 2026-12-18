# Destructible trees: design

Status (2026-12-08, branch `feature/destructible-trees`): M1 done; M2 done except the lazy
standing windows (the band cache does that job for now); M3 first version done (see "M3 as built"
below); M4 first version done (see "M4 as built", with twig bundles from M5). Next: M5 carry.
Goal (owner): felled trees can be cut freely into pieces; branches come off at the junction;
wood is carried on the shoulder to a woodpile behind the cabin, split on a block, and used
inside for carving or the fireplace (whose bag will start empty). Sizes are parameters in
`scripts/felling/wood_rules.gd`, to be agreed with the owner.

## How this design was chosen
Proposal 1, "Generator-first skeleton trees" (TreeSkeleton + SdfWindow + TreePiece). It scored 7 for performance, 8 for visual continuity and 7 for risk, about 22/30, and had no fatal flaw. The ideas taken from the other two, and the fixes for every judge finding, are listed below.

FROM PROPOSAL 3 (Tube + Windows):
- Phase the generator change: the main axis chain (trunk plus its terminal continuations) becomes a round tube first. Thick limbs are rounded later, in the limbing milestone, which reduces the M1 blast radius.
- Identify every vertex by attributes baked into the GLB (COLOR_0 = limb, cluster and kind ids), never by GLB vertex ranges.
- Lazy meshing per slab, so seams are rings only.
- An LRU of intact filled grids per (file, scale), shared copy-on-write.
- Kinematic settle against Terrain3D for heavy logs.
- Brush heap MultiMesh, a draw-call test and a stress gate.
- The chopping block keeps a fallback path in felling_wood.
- The short-round hand-off to LogFactory.

FROM PROPOSAL 2 (Runtime TubeBuilder):
- Warm-on-aim instead of background grid filling.
- One serial job queue per FelledTree, shared by all of its pieces.
- A generalized per-frame mesh drain.
- ShapeCast depenetration before unfreezing.
- Hot/cold zstd windows and caps by quality.
- r_nom (nominal radius, no flare) in the bark U.
- Refusal hints that warn and never block.

NEW:
- The SDF of a chain IS the exported tube polygon, so tube and window are the same surface and the seam is about 0.5 mm at any side count.
- Outer-bark Surface-Nets vertices take the tube's smooth analytic normal, so the flat facets are gone.
- The second bark projection is fetched only inside a narrow blend zone.
- Sealed window chunks are merged into one mesh.

FATAL FLAWS FIXED:
- Proposal 2 relied on GLB ranges and fingerprints. Godot 4.7.2 reorders the imported vertices, so this design never uses vertex order.
- Proposal 3 exposed buried limb bases. Here limbs are only ever cut at s ≥ s_emerge, through a window or a capped snap cut, and twig bases are trimmed at s_emerge.

PROPOSAL 1 WEAKNESSES FIXED:
- Chunk-box seams become ring-only slab seams.
- The R in UV2 is now unambiguously r_nom.
- Fewer triangles, with a chord side rule.
- Bark fetch cost is lower.
- TubeBuilder arrives exactly when it is first needed.
- Vertex compression is kept and tested, instead of disabled up front.
- Foliage comes from filtering the imported mesh, not from regenerating it.
- The centre of mass is handled by a TreeSpace child, not a custom COM far from the body origin.
- Caps depend on quality.

# Architecture
## 0. Principles
- **One source of geometry.** tools/eztree/generate_trees.mjs makes every tree GLB and a binary sidecar `<name>.skel`. Godot consumes them and never re-derives the trunk from triangles. TrunkAxis, profiling and the band bake all go away.
- **Never trust imported vertex order.** I verified that Godot 4.7.2 reorders bark vertices and compresses positions. Per-vertex identity therefore travels in baked attributes: COLOR_0 ids plus the UV/UV2/TANGENT mapping data. Geometry that must be rebuilt is rebuilt from the .skel ring table.
- **The SDF of a chain is its exported tube.** Grids are filled with the signed distance to the same per-ring polygons the tube is made of. Tube and Surface-Nets meshes then coincide within the Surface-Nets error (~0.5 mm) at any side count.
- **Three representations of wood only:**
  1. tube meshes (forest GLB, or TubeBuilder spans);
  2. small dense SDF windows, only where the axe works;
  3. LogFactory/WoodPiece params, once a round is short enough to leave the SDF system (block splitting, fireplace, bench).
- **Every piece keeps the tree frame.** Real metres, base at the origin, +Y the old up. Meshes never change frame. wood_to_tree stays identity, and moss_north and base moss stay valid.
- **Sizes are parameters.** They live in one file, scripts/felling/wood_rules.gd, which the owner tunes. All UI text goes through tr() and localization/strings.csv. Tests are cabin.gd flags added to OWN_FLAGS and to the TestWatchdog list. Threads are WorkerThreadPool jobs that touch no nodes and return through call_deferred. GDScript only.

## 1. Generator (tools/eztree/generate_trees.mjs, lib_glb_png.mjs, validate_glb.mjs, new validate_skel.mjs)
EZ-Tree options are unchanged, including the 'Deciduous' sectionLength quirk. Random draws happen once per section, so shapes are unchanged. Segment counts may change; section counts must not.

### a) Skeleton capture
Done in the existing generateBranch wrapper (:53-92).
- `this._cur = id++`.
- Record `qlen = this.branchQueue.length` and the leaf-vertex count before `origGenerateBranch.call`. After the call, tag the newly queued Branches with `_parent = id`.
- Terminal flag = the existing `_uvCont` key match (:68-70).
- Thin wrappers around `proto.generateChildBranches` (:97, both the spruce and the original path) and `Tree.prototype.generateLeaves` deep-copy the `sections` argument as {origin, quaternion(orientation), radius} for `this._cur`. Exactly one of them runs at the end of every generateBranch (tree.js:257-263).
- `parent_s` = projection of the child origin onto the parent's section polyline. It is exact, because EZ lerps the child origin there.

### b) Chains, limbs and clusters
- An axis chain is a branch plus its terminal continuations.
- **Main chain** = level 0 plus its terminals, to the tip.
- **Thick limb** = a non-terminal chain whose root radius ≥ `THICK_R` (0.025 model units, flag `--thick-r`, BACKLOG 5 cm 'big branch'). The id is written from M1. The geometry is only rounded when `--round-limbs` is on (M4).
- **Twig cluster** = the topmost thin (< THICK_R) branch attached to a tube chain, plus all its descendants and their leaves. It has its own `s_emerge`, the arc length on its root where it leaves the parent surface (first section with |p − c_parent(s)| > R_parent).

### c) Own tube (main chain from M1; thick limbs from M4)
- **Centre line:** centripetal Catmull-Rom through the chain's section origins. This removes the ring kinks; the deviation is ~2 mm, so limb bases stay buried.
- **r_nom(s):** piecewise-linear from the section radii, to the chain tip. The whole chain is replaced, so there is no tube-to-twig collar.
- **Frames:** rotation-minimizing (double reflection) n_i, T_i, b_i = T_i × n_i. θ = 0 is section 0's +X, projected.
- **Ring schedule (model units, flag `--ring-steps`):**
  - s = −0.6 and −0.3, underground, radius ×1.05. These replace the appended ring at :337-352.
  - step 0.10 on [0, 1.2];
  - step 0.25 on [1.2, 4];
  - step 0.6 above.
  - Limbs: step 0.35.
  - An extra ring wherever the side count changes (stitched).
- **Sides (chord rule, flag `--sides`):** 32 if R_max ≥ 0.20; 24 if ≥ 0.13; 16 if ≥ 0.07; 10 if ≥ 0.035; else 6. The seam column is duplicated.
- **Vertex radius:** R(s,θ) = r_nom(s)·F(s,θ), with
  F = 1 + amp·e^(−max(s,0)/0.45)·(1 + 0.6·cos(lobes·θ + φ)) + 0.04·cos(2θ + 1.7φ)·fade(s).
  F is the existing flareAt (:315-319), now with s and the RMF θ. It applies to the main chain only; limbs have F = 1. fade(s) eases the ellipse term out over the last 1 m of the old level-0 span, so there is no step at the old junction.
- **Normals:** analytic: radial − (∂R/∂s)·T − (1/R)(∂R/∂θ)·θ̂, normalized.
- **Lean:** the lean quaternion (:383-396) is applied to positions, normals, tangents, ring centres and frames.
- **Replacement in primitive 0:** the replaced EZ blocks (main chain, plus thick limbs from M4) are removed from primitive 0 by rebuilding the index list with a vertex remap. The tube is written first, still inside primitive 0 'bark'. There are still 2 primitives and no new draw calls.

### d) One bark coordinate system on EVERY bark vertex (tube and EZ twigs)
- `TEXCOORD_0 = (px, pz)`: the position relative to the pith in the chain's RMF (twigs: in their own section frame, which is exact for EZ rings), model units.
- `TEXCOORD_1 = (s, r_nom)`: arc length along the chain, with terminals continuing s, and the nominal radius.
- `TANGENT = θ̂` (around the branch), w = +1.
- `COLOR_0` (UNSIGNED_BYTE normalized, exact k/255 round-trip): R = limb id (0 = main chain, 1..254 = thick limb chain, 255 = none), G/B = cluster id lo/hi (0 = none), A = kind (0 tube, 1 twig bark, 2 leaf).
- Leaves get COLOR_0 only.
- The V flip (:380) is removed, because EZ UVs are no longer used.

### e) Output files
- writeGLB gains TANGENT (VEC4), TEXCOORD_1 and COLOR_0 accessors.
- New `<sp>/<name>.skel`, little-endian:
  - magic 'SKEL', u32 version, u32 header length, then a UTF-8 JSON header padded to 4 bytes, then Float32 blocks.
  - Header: {version, thick_r, units: 'model', flare: {amp, lobes, phase, decay: 0.45, k2: 0.04, ph2: 1.7·phase, ell_end}, under: {s0: −0.6, k: 1.05}, chains: [{id, parent, parent_s, theta_j, s_emerge, level, ring_off, ring_count, end_r}], clusters: [{id, chain, attach_s, s_emerge, sec_off, sec_count, aabb, length, vol}], blocks}.
  - rings: 12 floats per ring (s, c3, T3, n3, r_nom, sides).
  - twig_sections: 8 floats each (origin3, quat4, r). All data is post-lean.
  - Size ~60-150 KB per adult.
- trees.json only gains {skel, thick_r, tube_tris}. measure() reads the new tube.
- validate_glb (still 2 primitives) also checks:
  - the presence of the attributes;
  - that every tube vertex equals the ring table within 1e-4;
  - that r_nom > 0;
  - that the ids are contiguous;
  - that every limb and cluster base lies inside its parent tube;
  - the triangle-delta cap.
- validate_skel (M1 step 1) rebuilds every EZ ring of the unchanged models from twig_sections.
- export_presets.cfg gets the include filter `*.skel`.

## 2. Godot import
- The 18 .import files stay as they are: compression ON, generate_lods, create_shadow_meshes, ensure_tangents (only fills missing tangents).
- Expected precision: UV/UV2 16-bit with uv scale gives ~0.7 mm over s = 24; positions ~0.3 mm.
- An M1 assert measures it. Only if the error is > 1 mm is `meshes/force_disable_compression=true` set on the tree imports.
- Shadow meshes and LODs regenerate from the new geometry, so no 10-gon survives. An M1 assert checks for that.

## 3. Shared formulas (written once per language, with parity tests)
### TreeSkeleton (scripts/felling/tree_skeleton.gd)
- RefCounted, immutable after load, static cache per file (Mutex-guarded), loaded lazily with FileAccess.get_buffer → to_float32_array (~1 ms).
- `frame_at(chain, s)` → {c, T, n, b, r_nom}.
- `poly_radius(chain, s, θ)`: the ring polygons at the bracketing rings, each evaluated as the distance along θ to that ring's polygon edge (exact chord), then lerped in s.
- `sdf(chain, p_local)`: project to (s, px, pz), then cross-section signed distance to the interpolated polygon, ×cos(atan(dR/ds)). Lerping the two neighbouring ring polygons is exact for same-side rings; across a side transition it is approximate, and those lie outside the base zone.
- `project(chain, p)` → (s, px, pz), by local segment search with a hint.
- `volume(chain, s_a, s_b)` from a prefix array.
- `children_in(chain, s_a, s_b)`, `clusters_on(chain)`.
- `scaled(k)`: real-metre view.

### bark_map.gdshaderinc (replaces bark_cyl.gdshaderinc; bark_cyl is deleted)
- `θ = atan(pz, px)`; `Ua = θ·r_nom·scale/tile`; `V = s·scale/tile`.
- `θb = atan(−pz, −px)`; `Ub = θb·r_nom·scale/tile + 0.37`; `Vb = V + 0.21`.
- `w_b = smoothstep(0.78, 0.95, |θ|/π)`. This is narrower than today's 0.55-0.85.
- Macro `BARK_MAP(tex)` always fetches A, and fetches B only `if (w_b > 0.0)` (spatially coherent branch).
- Below `single_below` metres of radius (uniform; Low/Medium 0.02, High 0.0) only A is used, at the cost of a hairline seam on < 4 cm twigs.
- Texel density is exact (r_nom, not flared R), so there is no smearing on the buttress lobes.
- The same include is used by tree_bark, the clip variants, felling_wood and the piece tubes. That is ONE mapping for the standing tree, the bands, the pieces and the twigs.

### TubeBuilder (scripts/felling/tube_builder.gd, from M3)
- Static and worker-safe.
- `span(skel, chain, s_a, s_b, opts)` loops over the exported rings (no spline refit). It inserts exact end rings at s_a/s_b and writes the same attributes (UV, UV2, TANGENT, COLOR).
- opts: open | gap[] | cap.
- Caps are fans in the felling_wood material; their attributes give rings.

## 4. Forest
- ForestScatter._tree_mesh (forest_scatter.gd:799-833) loses TrunkAxis.measure (:821-822). _bark_material (:837-864) loses TrunkAxis.apply, uv_scale and cyl_*, and gains `bark_tile` per species (default 0.6 m, today's cyl_tile) and `single_below` by quality.
- trunk_axis.gd is deleted.
- tree_bark.gdshaderinc:
  - vertex(): wind and shake unchanged (same VERTEX, model space, tree_height = meta height_m). Because the tube is in the same mesh and MultiMesh instance, it sways exactly with the EZ branches, and the foot stays still below hn 0.13. The TANGENT override (:51-57) is deleted; varyings v_map = vec4(UV, UV2) and v_id = COLOR are passed.
  - fragment(): one path through BARK_MAP. The k blend and the cylindrical branch (:66-96) are deleted. Moss is unchanged.
- Impostors are rebaked automatically (bake_far). Young trees use the same generator path, keep EZ-like 6-sided trunks below the chord thresholds and get the unified attributes.
- Low quality relies on the existing mesh_lod_threshold 4.0 (cabin.gd:1086) to decimate the dense rings at distance.

## 5. Standing felling
### M1: band on the new trunk; FellingTree structure kept
- `_measure_trunk/_slice_profile/_prof_*/PROF_K/PROF_B/_profile_textures` (:240-396) are replaced by TreeSkeleton:
  - radius_base, radius_top, lean and center0 are read from the ring table;
  - `_trunk_sdf(p)` = per-row LUT (ring polygons interpolated at each grid row's s) + polygon SDF.
  - The grid layout is unchanged (Y0 0.45, Y1 1.5, VOXEL 0.012, CHUNK 16, ~55×89×55).
- In `_job`/`_build_grid`, Surface-Nets vertices get, in the worker:
  - UV = (px, pz) and UV2 = (s, r_nom), in real metres, via TreeSkeleton.project with a row hint;
  - TANGENT = θ̂;
  - COLOR.r = dot(N_sn, radial).
  - For vertices with depth < 0.6·bark_thickness and a radial normal, the analytic tube normal replaces the Surface-Nets normal. The facets disappear and the shading matches the tube.
- felling_wood.gdshader reads the attributes:
  - depth = R(s, θ) − |pxz|, using the flare uniforms and r_nom;
  - outer = depth < 0.6·bark && COLOR.r > 0.55, drawn with BARK_MAP;
  - rings = fract(|pxz|·ring_density), measured from the real pith, perpendicular to T;
  - center0, lean, prof_* and band_* are deleted.
  - `#ifndef USE_ATTRS` gives the fallback (pxz = VERTEX.xz, s = VERTEX.y, r_nom = uniform) for cabin._make_axe_block.
- tree_bark_clip: the discard (clip_below/clip_above in real metres, as today) applies only to fragments with COLOR limb == 0 and kind == 0.
- The bake (forest._prepare_all_bands) is still there in M1, now fed by the analytic fill.

### M2 band cache (owner's rules, 2026-12-04; `scripts/felling/band_cache.gd`)
The intact band depends only on (model, scale): one cache entry per pair, shared by every tree
with that pair. Implemented before the lazy windows below, and kept by them.
1. **What gets prepared, in priority order** (forest.gd `_update_preparation`, 4 times a second):
   the tree aimed at (marker resting 0.15 s); trees in view within 15 / 20 / 25 m (Low / Medium /
   High); trees around the player within 8 / 10 / 12 m, behind too; at start, the trees near the
   cabin (within 18 m, during the loading screen).
2. **Memory cap** by quality: 24 / 40 / 64 MB (grid + meshes).
3. **What goes first**: entries whose trees are all beyond the release radius (22 / 30 / 35 m)
   go after a 2 s grace (hysteresis with the prepare radii); over the cap, the entry of the
   farthest trees goes first.
4. **Never evicted**: entries in use by a FellingTree. A tree that was hit has its own grid
   (copied on the first write) and releases its entry; hit and felled trees are never released.
5. **Coming back**: a dropped entry is rebuilt in the background when its trees come back in range
   (~0.1-0.5 s per grid).
6. **Bounded work**: 1 build at a time (2 with the axe in hand), 4 chunk meshes per frame; at load
   2-4 builds and 24 meshes per frame (loading screen).
7. FellingTree nodes (axe in hand, nearest trees) are created only when their band is ready, so
   creating one is instant.

### The fall on the branches (owner's request, 2026-12-04; done)
The fall is planned on the skeleton when the trunk starts moving (felling_tree.gd `_plan_fall`):
the angle at which each thick limb, and the trunk, touch the ground. A limb touching first breaks
if the bending stress at its base, IMPACT_FACTOR x LOAD_SHARE x trunk mass x g x lever /
(pi r^3 / 4), passes WOOD_STRENGTH (green wood); otherwise the trunk rests on it. Broken limbs
(with their twigs and leaves: COLOR.r = owner limb, `hidden_limbs` instance uniform) disappear and
leave sticks on the ground. The trajectory is integrated ahead and played back by the real clock,
so `fall_started(t_land)` lets the sound of the fall put its crash on the impact (axe.gd).

### M2: lazy windows, no bake
- Delete `forest._prepare_all_bands` (forest.gd:425-457), the static `_bands`, `bake_*` and `_use_band` (:478-577). The load gets −25-30 s and −91 MB.
- `_update_preparation` still creates FellingTree nodes (PREP_RADIUS/PREP_MAX unchanged) but no grid.
- `SdfWindow` (scripts/felling/sdf_window.gd, RefCounted) takes over FellingTree's grid code.
  - Fields: chain, frame (Transform3D grid → tree frame), voxel, dims, origin, grid PackedFloat32Array (m, < 0 = wood), row LUT, slab_meshed PackedByteArray (one entry per 16-cell layer along the window axis), chunk meshes, state hot/sealed/cold.
  - Static worker functions: fill, apply_wedge(w), mesh_slabs, analyze_vertical (today's _analyze), analyze_axial, split, merge_sealed, compress/decompress.
- **Warm-on-aim:** when the axe marker rests 0.15 s on an unprepared tree, axe._aim calls `ft.warm(y)`.
  - The job takes the intact grid from the per-(file, scale) LRU (COW, max 2/3/4 by quality), or fills it (~0.3-0.5 s worker).
  - It pre-meshes the slab(s) under the marker, kept hidden.
- **Slab-lazy meshing:** a hit meshes its dirty chunks plus the full slabs they touch. Queued meshes drain at MESHES_PER_FRAME = 4 for every hit and split, not just the first build. A slab is revealed only when all its chunks exist. In the same frame, the per-tree instance uniforms `clip_lo/clip_hi` (the meshed Y range inset by 1 voxel) widen, so the tube→SDF seam is always a ring with a 12 mm overlap and never a hole.
- **Blade frame:** `_apply_wedge`/`blade_entry` take an explicit `w = {p, t, e, n, power, mode, tilt}`. FELL mode builds exactly today's vectors (horizontal s, t = s·cosα − UP·sinα, e = UP×s), so --fell is unchanged.
- **Split at the fall** (`_split_job`, :1086-1127):
  - only slabs within kerf ±1 are meshed;
  - the stem grid is cropped to its wood rows (~0.3-0.5 MB) and KEPT as window W0 of the first piece;
  - the stump grid is meshed, merged and dropped;
  - the Foot keeps its clip until M3.
- `_spawn_branches` (:1325-1345) is deleted. The stump collision cylinder is centred on the pith.

## 6. Felled tree, pieces and physics (M2 handover; cutting from M3)
### FelledTree (scripts/felling/felled_tree.gd, Node3D under Forest/WoodPieces)
Owns:
- skel (scaled), species, tree index, custom Color, moss_north;
- the parts cache handle;
- a SERIAL job queue shared by all its pieces (no window races);
- pieces[], stump.

A global static counter limits running wood jobs to MAX_WOOD_JOBS = 2. Signals: piece_split, limb_detached, cluster_detached.

FellingTree hands over at `_settle` and is then freed. This fixes the never-released hit trees (forest.gd:523).

### TreePiece (scripts/felling/tree_piece.gd, RigidBody3D, meta 'tree_piece')
- **Body origin = the piece's COM.** A child `TreeSpace` Node3D maps the tree frame (real m) into body space, so meshes and windows never move. A `Model` sub-node with scale = tree scale holds the meshes in model units.
- **Data:**
  - spans: {chain_id: Vector2(s_a, s_b)};
  - clusters: PackedInt32Array;
  - windows: Array[SdfWindow], with at most 2 in-progress cuts using shader holes;
  - ends: {chain, s, window | cap};
  - metrics: {length, d_min, d_max, volume, mass, kind (trunk/limb/crown/twig), species, moisture = WoodRules.green_moisture}.
- **Visuals:** 2 draw calls plus 1 per sealed window.
  1. Bark: TubeBuilder spans plus the twig bark of the attached clusters, one surface.
  2. Leaves: one surface. Both are built in a worker by filtering a per-file **parts cache**.
  - The parts cache comes from surface arrays of the imported mesh, grouped by COLOR cluster id. It is order-agnostic, built once per model in ~20-50 ms in a worker, ~1 MB.
  - Materials: tree_bark (CLIP_HOLES variant), wind_amount = 0, moss_north. Leaves use foliage with the same INSTANCE_CUSTOM, through a one-instance MultiMesh as in felling_tree._one_instance.
  - Up to 2 in-progress window holes are expressed as instance uniforms `hole_a/hole_b` = (chain, s_lo, s_hi, 1). Discard happens only for COLOR limb == chain and s in range.
  - A sealed window's chunks are merged into one ArrayMesh, and the tube is rebuilt truncated (geometric). In steady state there is no discard.
- **First state after the fall:** the piece reuses the FellingTree model (the full GLB one-instance MultiMesh, clip at the cut) plus W0. It is rebuilt from the parts cache and TubeBuilder only on the first change; the swap is invisible because the data is the same.
- **Physics:**
  - At most 8 shapes: trunk spans as CylinderShape3D segments ≤ 2.5 m with mean R; one capsule per attached limb span with R ≥ 0.05 m, the largest first; twigs get none.
  - Mass = Σ volume·LogFactory.SPECIES density·WoodRules.green_factor (1.4).
  - Layers: pieces with d_max ≥ WoodRules.block_d (0.12) are on 1|64 (they block the player and are seen by the axe). Smaller ones are on 64, mask 1|64. Twigs are on 64.
  - The whole felled tree is FROZEN (static) where it landed, resting on its crown.
  - After a split: pieces with mass > DYNAMIC_MAX_KG (80) get a kinematic settle. Terrain3D is sampled at both ends and the middle, the axis is rested on the two lowest supports, a 0.4 s tween runs, then the piece is frozen.
  - Lighter pieces: ShapeCast depenetration (+5 mm), then dynamic; they re-freeze after 1.5 s asleep or < 0.05 m/s.
  - The same settle reruns when limbing removes a supporting limb.
- **Serialize hook** (no save yet): {file, scale, tree_index, xform, spans, clusters, windows as int8+zstd bytes}.

### WoodRules (scripts/felling/wood_rules.gd, all parameters)
- trunk_min_d 0.15; thick_d 0.05; limb_window_d 0.08;
- piece_min_len_trunk 0.25; piece_min_len_limb 0.40;
- must_split_d 0.20; fire_max_len 0.45; fire_max_d 0.18;
- carve_max 0.25×0.15;
- carry_max_kg 35; carry_max_len 1.6; block_d 0.12;
- bundle_n 8; green_moisture 0.45; green_factor 1.4;
- buck_face_deg 30; buck_bite 1.3; kerf_snap 0.08; snap_held 0.15;
- limb_zone max(0.25, 2·R_parent); limb_sweep 0.5.

It provides `classify(piece)` → {carry: shoulder/hand/no, fire_ok, carve_ok, needs_split, kindling} and `to_log_params(piece, kind)` → LogFactory.params_for.

## 7. Cutting lying wood (M3 bucking, M4 limbing)
### Aim (axe.gd _aim :142-198)
- The ray mask becomes 1|64. A collider with meta 'tree_piece' leads to `piece.raycast(from, dir)`, which sphere-traces in TreeSpace (step max(0.9d, 4 mm), hit at d < 2 mm).
  - Inside a window it samples the window trilinearly.
  - Elsewhere it uses `skel.sdf` of the chain whose shape was hit (shape index → chain id), within ±0.4 m of the physics hit, clipped by the span ends.
  - It returns {point, chain, s, θ}.
- The CUT_MIN/CUT_MAX test and the 'fallen' rejection (axe.gd:161, felling_tree.gd:784) apply only to standing FellingTrees.
- Classification, warning but never blocking, with tr() hints on the marker:
  - LIMB (M4): the hit is on a child chain with s − s_emerge < limb_zone.
  - SWEEP (M4): the hit is on a tube within limb_sweep of the attach_s of one or more clusters, and no limb applies.
  - BUCK: any other hit on a span with d ≥ thick_d.
  - 'Limb the branch first' is refused only when the kerf would cross a thick child's base (within R_child + 0.05 of its parent_s).
  - A leftover end shorter than the minimum shows a 'will be kindling' hint.
  - Tape-mark snapping to multiples of piece_min_len from the last cut, with a wide tolerance (BACKLOG:36-40).

### BUCK blade frame (window coordinates)
- T = the chain tangent at s. The swing direction d = (camera→point − UP·0.6), projected ⟂T.
- e = normalize(d × T), so the edge lies across the log.
- t = d·cos(φ) ± T·sin(φ), with φ = buck_face_deg. n = t × e.
- The first hit fixes the kerf centre s_k for that window. Later hits within ±kerf_snap snap to the V face on the side the player aimed (the sign of (s − s_k)), so the two cheeks form automatically. A hit beyond the snap starts a new cut, which wastes hits; misuse is the only difficulty.
- Depth = today's formula × buck_bite. Same sweet spot.
- axe._swing_for/_handle_for/_arc_pose/_place_marker get a 3D 'down' arc variant for lying targets (an overhead chop in the plane containing d). They no longer zero y for that mode.

### Job (one per FelledTree queue)
1. If no window covers s_k ± L_w/2, create one:
   - frame Y = T(s_k), X = n(s_k), centred on c(s_k);
   - L_w = min(0.6, 2·D·tanφ + 0.10);
   - cross-section = 2·R_max + 0.06;
   - voxel 0.012 on trunks, clamp(D/12, 0.006, 0.012) on limbs;
   - fill from skel.sdf with a per-row LUT; curvature is handled by the per-row centre.
2. apply_wedge.
3. Mesh the dirty slabs, with attributes and outer-bark analytic normals.
4. analyze_axial: fibres along the window Y on a stride-2 lattice inside 0.95·R − 6 mm. A fibre is broken if any voxel along it is > 0. held_frac = uncut / total.
5. If held_frac ≤ snap_held (cozy: it also covers the unreachable underside), split:
   - Tear at the kerf ±1.6 voxels, seed tree_index·7919 + piece_id·31 + hits.
   - Two grid copies; `_keep_connected` rewritten with a PackedInt32Array stack, run from each end face. Up to 12 loose islands become chips_at points.
   - Each half is cropped and sealed (remaining slabs meshed and merged).
   - Spans are split at the kerf (s_k ± half the kerf width). Child chains and clusters go to the side containing their parent_s/attach_s.
   - TubeBuilder truncated spans plus parts-cache filtering build both pieces' arrays. Collision shapes are computed too.
   - Everything is built in the worker and passed back with call_deferred.
6. Main thread: at most 4 chunk meshes plus 1 piece mesh per frame. The new body is created over 2 frames. The old chunk meshes stay visible until both new sets are applied, so there is never a hole. Late results for a piece that has already split are dropped.

### Limbing (M4; the generator then rounds thick limbs with --round-limbs, so the forest, felled crown and limb pieces match)
- **d ≥ limb_window_d:** a window on the CHILD chain only, snapped to start at s_emerge + 0.02. The parent trunk tube stays intact; the hole clips only fragments with COLOR limb == child. A 5-15 cm limb falls in ~3-8 good hits. The stub (s_emerge..cut) stays on the parent, with a sealed cut face. The detached limb starts at its own sealed cut face, so no buried base is ever exposed.
- **thick_d ≤ d < limb_window_d:** snap cut after ceil(d/0.04) hits. Both sides are TubeBuilder-truncated at the same s with fan caps (felling_wood shows the rings from pxz).
- **Thin clusters** (all spruce branches; beech/oak twigs): a SWEEP hit detaches every cluster whose attach_s is within limb_sweep of the hit (one hit per sweep). Each becomes a **Twig item**:
  - a frozen RigidBody on layer 64, one capsule along the cluster AABB, mass from the cluster volume;
  - its mesh = the cluster subset from the parts cache, with triangles below s_emerge removed and a tiny fan cap;
  - group 'twig'.
  - Beyond MAX_TWIGS, the oldest twigs merge into a static 'brush heap' MultiMesh, one per FelledTree.
- Leaves stay on whatever carries them. Optional parameter leaf_wither_min: game minutes until the foliage tint fades (an instance uniform).

## 8. Later milestones (outlined)
### Carry (M5)
- New scripts/level/carry.gd under player.eyes, like the axe.
- Pickable = WoodRules.classify().carry ≠ no. An Area3D on layer 32, group 'interact_wood', slightly larger than the collider, added to the whitelist (cabin.gd:736).
- E picks up, G drops, Q throws gently.
- The axe is put away while carrying. Speed scales by mass. The shoulder pose has shadows off. Carried length is capped by carry_max_len, so the piece fits the 0.9 m door.
- Twig items go into a counter; at bundle_n they become a 'brush bundle' item (LogFactory kindling params).

### Woodpile and splitting (M6)
- scripts/level/woodpile.gd, called from cabin._ready:
  - stack zone x −3.0..1.8, z −1.15..−2.0 (under the north eave, left of the north window, height ≤ 1.2 m);
  - work zone z −2.5..−5 with a chopping block (the _make_axe_block pattern);
  - an exclusion zone for grass and scatter via a forest_scatter.add_zone API.
- Stacked pieces are frozen, then baked into a static MultiMesh per row.
- Vertical splitting: a short round (length ≤ fire_max_len·1.3, d any) set on the block becomes a SPLIT target. Blade mode SPLIT has t = −UP and e horizontal across the round; the tilt is ignored. Hits needed = ceil(d/0.1)·species factor. The result is analytic: halves, then quarters, then eighths, via LogFactory kinds plus a new split_count parameter, built with LogFactory.make in a worker. No SDF window.

### Indoor use (M7)
- The fireplace bag becomes a finite stock of params from the woodpile: a bag inventory, max N items.
- `take_log_from_bag` keeps an endless debug supply behind a test flag, because fire tests and cabin._stack_logs depend on it.
- A fireplace fit check uses fire_max_len/fire_max_d at drop time.
- Fresh pieces carry moisture green_moisture; seasoning on the pile is an owner decision.
- The workbench gains `new_blank_from(params)` (wood_piece.gd:411): species colours from LogFactory.SPECIES into wood_grain uniforms, dimensions clamped to carve_max (the guide shapes assume ~220×57×129 mm).

### Persistence (M8)
- Save the FelledTree, piece and woodpile serialize dicts, the forest seed, the bag stock and the fireplace state to user://.
- Felled forest trees are marked so they reload as stumps.

# Budgets
All values are parameters. The Low/Medium/High triples are set by quality (F4). Each line says what is measured and where.

TRIANGLES (forest, per adult GLB; reported by validate_glb, which fails the run above the cap)
- Main-chain tube (chord rule 32/24/16/10/6 sides; rings every 0.10 / 0.25 / 0.6 model units; 2 underground rings): about 2.0-2.4k tris. It replaces about 1.1k EZ tris (level 0 + terminals + underground ring).
- Net change: beech about +1.0-1.3k (16.6k → ~17.8k, +7%), spruce about +1.2k. Hard cap +1.5k per adult. Young trees: +0.
- M4 round thick limbs (10/6 sides, rings every 0.35): oak and beech net within +1.0k more (cap +2.5k total per adult, checked in M4).
- Draw calls: no new surfaces, so 0 extra calls in the 4003 MMI groups and their shadow passes.
- Distance LOD: the importer LODs plus mesh_lod_threshold 4/2/1 (cabin.gd:1086).

GPU GATE
- F3 frame time at the cabin on Low: no more than +0.5 ms over the pre-M1 baseline (M1).
- Bark fetches per fragment: 4 always, plus 4 only where w_b > 0 (|θ|/π > 0.78). That is about 1.2× today's EZ path on average and about 0.6× of today's cylindrical zone below 3 m.
- single_below (radius under which only one projection is sampled) = 0.02 / 0.02 / 0 m.

LOAD AND DISK
- .skel files: 60-150 KB per adult, about 2 MB total; loaded lazily (~1 ms each), so 0 at load.
- GLBs grow by about 20% (TANGENT + UV2 + COLOR).
- Load time: M1 neutral; TrunkAxis.measure is removed, which saves main-thread time. M2 cuts 25-30 s on Low (the band bake is gone) and 91 MB.
- Target total load on Low: 30 s or less, measured from the game log.

MEMORY
- Intact standing grids: LRU per (file, scale), max 2 / 3 / 4, about 1 MB each.
- Hot (being-cut) grid: one copy-on-write copy per hit tree, about 1 MB.
- Felled stem window W0: about 0.3-0.5 MB.
- Bucking window: about 0.08 MB at Ø 0.25 m, 0.23 MB at Ø 0.40 m, 0.54 MB at Ø 0.56 m. Limb window: 12-100 KB.
- MAX_HOT_WINDOWS = 4 / 6 / 8. A window goes cold after 20 s idle or beyond 20 m: int8 quantised to ±2 voxels, then zstd, about 10-30 KB.
- Parts cache: about 1 MB per model actually felled.
- Budget per fully processed tree: 1-3 MB, logged by the --woodstress test.

PHYSICS
- At most 8 shapes per piece; twigs have 1.
- MAX_AWAKE_PIECES (unfrozen at once) = 6 / 8 / 12. Beyond that the farthest awake piece is frozen first.
- MAX_PIECES = 80 / 120 / 160. Above it, frozen pieces far from the player drop to one cylinder each, and the player gets a warning toast.
- MAX_TWIGS = 40, then the oldest merge into the brush heap MultiMesh.
- DYNAMIC_MAX_KG = 80; above it pieces get a kinematic settle.
- The whole felled tree stays frozen until its first cut. settle_window = 3 s, then the piece refreezes when asleep or slower than 0.05 m/s.

CPU (worker estimates in GDScript, to be measured and logged by each test)
- Grid fill: 1.5-2 µs per voxel. Standing band: 0.3-0.5 s, hidden by warm-on-aim.
- Surface Nets: 5-15 ms per 16³ chunk.
- Wedge + analyse: 10-20 ms.
- Split (breadth-first search over 65k cells or fewer + tube rebuild + parts filtering): 0.15-0.4 s.
- TubeBuilder: about 15 µs per vertex. Parts-cache build: 20-50 ms per model.
- MAX_WOOD_JOBS = 2 running at once across all trees; one serial queue per FelledTree.
- First notch after the first hit appears within 0.25 s (with warm-on-aim); later hits within 0.1 s; a split within 0.5 s on Low.

MAIN THREAD
- At most MESHES_PER_FRAME = 4 chunk meshes plus 1 piece or tube mesh per frame for every hit and every split.
- Body creation is spread over 2 frames.
- Felling and piece work: at most 2 ms per frame (main_us_max; the test gate is 3 ms on Low, with the 4 ms fallback kept for --fell).

DRAW CALLS
- Each piece: 2 surfaces (bark, leaves) plus 1 per sealed window, which is merged into a single mesh.
- A fully limbed beech: 60 draw calls or fewer, plus shadows (tested in M4).

SIZE PARAMETERS (WoodRules defaults, to discuss with the owner)
- Trunk: minimum diameter 0.15 m; shortest piece 0.25 m; split required above 0.20 m diameter.
- Branches: thick from 0.05 m diameter; cut through an SDF window from 0.08 m; shortest piece 0.40 m.
- Fireplace limits: length 0.45 m, diameter 0.18 m. Carving blank limit: 0.25 × 0.15 m.
- Carry limits: 35 kg and 1.6 m. Pieces block the player from 0.12 m diameter.
- Twigs per bundle: 8.
- Fresh wood: moisture 0.45, green density factor 1.4.
- Cutting feel: V-face angle 30°, bite ×1.3, kerf snap 0.08 m, cut-through when held fibres ≤ 0.15, limb zone max(0.25 m, 2 × parent radius), twig sweep 0.5 m.

WHAT TO MEASURE
- validate_glb / validate_skel output.
- F3 frame time on Low.
- The FOREST load log.
- FellingTree.main_us_max.
- Worker job times, logged per job type.
- Window bytes, awake and total piece counts, draw calls of a processed tree.
- Hits per cut by diameter: target about 8 at Ø 0.25 m and 12-18 at Ø 0.40 m.

# Milestones
## M1 Own round trunk, one bark mapping, band on the new trunk (fixes the visible bugs on its own)
Ordered steps. Each step has its own check.

(1) Generator skeleton capture and .skel writer (rings, twig sections, chains, clusters, s_emerge, flare and underground data). validate_skel rebuilds every EZ ring of the UNCHANGED models within 1e-4. Run with --skeleton-only, so the GLBs are untouched in this step.

(2) Main-chain round tube in primitive 0:
- Catmull-Rom centre line, rotation-minimizing frames, ring schedule, chord side rule.
- Flare by (s, θ) with the ellipse fade; analytic normals; lean applied.
- Index remap removes the old main-chain blocks and the underground ring.
- UV=(px,pz), UV2=(s,r_nom), TANGENT and COLOR_0 ids on all bark; COLOR_0 on leaves.
- writeGLB attributes; validate_glb extended with the tri cap.
- Regenerate all 18 GLBs and trees.json; add the *.skel export filter.

(3) Shaders:
- bark_map.gdshaderinc (narrow blend, coherent B branch, single_below).
- tree_bark.gdshaderinc single path.
- trunk_axis.gd and bark_cyl.gdshaderinc deleted, with their calls in forest_scatter.gd:20/821-822/862.
- _bark_material gets bark_tile and single_below by quality.

(4) Band on the new trunk:
- TreeSkeleton loader.
- FellingTree profile code replaced by the analytic polygon SDF with a per-row LUT.
- Surface-Nets vertex attributes plus analytic outer-bark normals computed in the worker.
- felling_wood.gdshader rewritten on the attributes (USE_ATTRS fallback for the chopping block).
- tree_bark_clip discards only trunk tube fragments.
- Bake pipeline otherwise unchanged.
Files: tools/eztree/generate_trees.mjs, tools/eztree/lib_glb_png.mjs, tools/eztree/validate_glb.mjs, tools/eztree/validate_skel.mjs (new), tools/eztree/README.md, assets/nature/trees/**/*.glb, *.skel (new), trees.json, export_presets.cfg, shaders/outdoor/bark_map.gdshaderinc (new), shaders/outdoor/tree_bark.gdshaderinc, shaders/outdoor/tree_bark_clip.gdshader, shaders/outdoor/bark_cyl.gdshaderinc (deleted), scripts/outdoor/trunk_axis.gd (deleted), scripts/outdoor/forest_scatter.gd, scripts/felling/tree_skeleton.gd (new), scripts/felling/felling_tree.gd, shaders/felling/felling_wood.gdshader, scripts/level/cabin.gd (--trunk flag, OWN_FLAGS), scripts/util/test_watchdog.gd
Test: Generator:
- `node generate_trees.mjs --skeleton-only` then validate_skel: all 18 models reproduced within 1e-4.
- Full regeneration, then validate_glb: 2 primitives; attributes present; tube vertices equal the ring table within 1e-4; r_nom > 0; ids contiguous; every cluster and limb base inside its parent tube; tri delta ≤ +1.5k per adult.

Godot --trunk, for each model:
- the imported surface 0 has TEX_UV2, TANGENT and COLOR;
- per-vertex |UV2 − skeleton projection| ≤ 1 mm and COLOR ids exact. If not, set force_disable_compression and rerun;
- no shadow-mesh or LOD vertex lies outside the tube by more than 2 mm (no old 10-gon);
- TreeSkeleton.sdf of the GLB tube vertices is within 0.5 mm;
- at the band edges Y0 and Y1, Surface-Nets vertex attributes vs the nearest tube vertex: |Δs| < 1 mm and |Δθ|·r < 1 mm.

--bark and --forest --shots on 4 species × 3 qualities: no streaks, no mapping change at 2.4-3 m, no ring kinks.

--fell --species=X for all 4 species: the report is still produced, and the fall direction is within ±3° of the pre-M1 run. Shots before and after the first hit show no seam or facets at the band edges or the stump top.

Wind: a shot pair 1 s apart shows the trunk-branch junctions together and the foot still.

F3 on Low at the cabin: ≤ +0.5 ms vs baseline.
Done when: Every validator and the --trunk, --bark, --forest and --fell runs pass on all species. The owner looks at the shots and confirms the trunk is round, has one continuous bark look from the ground to the crown and through the cut band, and shows no seams. The Low frame-time gate holds.

## M2 Lazy standing windows, no load-time bake, felled tree becomes a frozen FelledTree/TreePiece
SdfWindow class: FellingTree's grid code moves into it.

Forest:
- forest._prepare_all_bands and the static bands, bake_* and _use_band are deleted.
- Intact-grid LRU per (file, scale).
- Warm-on-aim from axe._aim (0.15 s rest).
- Slab-lazy meshing with clip_lo/clip_hi ring clips.
- MESHES_PER_FRAME drain for every hit and split.

Cutting code:
- Explicit blade-frame dict (FELL mode = today's vectors).
- _split_job meshes kerf ±1 slabs only, keeps the cropped stem grid as W0, and drops the stump grid after meshing.
- Stump collider centred on the pith.
- _spawn_branches deleted.

Handover:
- FelledTree (serial queue, MAX_WOOD_JOBS).
- TreePiece 0 = RigidBody3D frozen, COM origin plus TreeSpace child, at most 8 shapes, layer 1|64, reusing the FellingTree model plus W0.
- FellingTree freed; Forest/WoodPieces registry.

Axe:
- Aims at pieces (mask 1|64), meta lookup, piece.raycast, marker and overhead pose.
- Chopping lying wood shows the hint 'not yet' (enabled in M3).
Files: scripts/felling/sdf_window.gd (new), scripts/felling/felling_tree.gd, scripts/felling/felled_tree.gd (new), scripts/felling/tree_piece.gd (new), scripts/felling/axe.gd, scripts/outdoor/forest.gd, shaders/outdoor/tree_bark_clip.gdshader, scripts/level/cabin.gd, localization/strings.csv
Test: --fell for all species:
- report tolerances unchanged;
- the load log has no 'felling bands' line, total load is at least 20 s lower on Low, and band memory is 0 MB;
- first-hit latency is logged: under 0.25 s with warm-on-aim, under 0.6 s without;
- main_us_max ≤ 3 ms;
- after settle: exactly 1 TreePiece, frozen, with ≤ 8 shapes, mass within ±5% of the skeleton volume × density, and the FellingTree node gone;
- memory after the fall ≤ +1.5 MB vs pre-fall;
- 200 piece.raycast rays along the trunk agree with the physics hit within 3 mm, including across the W0 boundary;
- a scripted player.place walk into the trunk is blocked;
- screenshots before and after the handover are equal within noise.
Done when: Load time on the laptop drops by about 25 s. Felling feels identical. The felled tree is a single frozen, aimable TreePiece holding a kept stem window, and nothing leaks per felled tree except that piece and its stump.

## M3 Cross-cut anywhere on the lying trunk (bucking into pieces)
New code:
- TubeBuilder (spans, gaps, caps; parity with the generator).
- Parts cache by COLOR cluster id, order-agnostic.
- WoodRules with all size parameters, classify() and to_log_params().

Axe:
- BUCK frame with kerf snapping and auto-alternating V faces (buck_face_deg).
- Tape-mark snapping and tr() hints ('limb the branch first', 'will be kindling').

SdfWindow:
- T-aligned windows created on demand.
- analyze_axial; split with a PackedInt32Array flood fill.
- Seal: chunk merge plus geometric tube truncation.
- Hot/cold int8+zstd; MAX_HOT_WINDOWS.

TreePiece:
- Split into two pieces with the bark/leaves surfaces rebuilt in a worker.
- Hole instance uniforms for in-progress cuts.
- Settle rules: kinematic over 80 kg; dynamic with ShapeCast depenetration below; refreeze.
- MAX_AWAKE_PIECES and MAX_PIECES.

Stump sealed by tube truncation (the Foot clip removed). F3 overlay shows the aimed piece's class, size and mass. New flags --buck and --woodstress.
Files: scripts/felling/tube_builder.gd (new), scripts/felling/tree_parts.gd (new, parts cache), scripts/felling/wood_rules.gd (new), scripts/felling/sdf_window.gd, scripts/felling/tree_piece.gd, scripts/felling/felled_tree.gd, scripts/felling/axe.gd, shaders/outdoor/tree_bark.gdshaderinc (CLIP_HOLES variant), shaders/felling/felling_wood.gdshader, scripts/level/cabin.gd, scripts/util/test_watchdog.gd, localization/strings.csv
Test: --buck [--species=X]: fell, settle, then scripted chop() with BUCK frames at s = 2.0, 3.0 and 4.0 m until each cut splits. Asserts:
- 4 pieces with contiguous spans;
- lengths within ±5 cm of the plan;
- Σ volumes = original within 3% (minus removed voxels);
- hits per cut within the table (~8 at Ø0.25, 12-18 at Ø0.4, power 0.8);
- main_us_max ≤ 3 ms;
- hot windows ≤ cap; windows cold after 20 s with logged bytes;
- all pieces frozen again within 5 s, none below the terrain;
- TubeBuilder full-span vertices within 0.3 mm of the GLB tube surface (order-independent nearest test);
- cut-face shots show rings centred on the pith and continuous bark across the tube/window joins;
- piece table printed with WoodRules class and fire/bench fit.

--woodstress: 3 trees, 40 cuts. Memory within budget, awake ≤ cap, F3 on Low within +1 ms of an idle standing forest.
Done when: The player can cut a felled trunk freely into several pieces with the axe, with the cozy feel (warnings, never hard blocks). The tests pass on all 4 species, and the laptop stays within the main-thread and memory budgets.

### M3 as built (2026-12-04)
What differs from the plan above, and why:
- **Windows** (`sdf_window.gd`): one class for the standing band (a view, frame = tree frame) and the
  bucking windows (local Y = T at the kerf, local X = the direction the V is cut from). Carving,
  meshing with bark attributes, the connected-wood flood fill are shared: the band uses them too
  (the explicit blade frame of M2; --fell unchanged, 36 hits on the test beech).
- **Free strokes** (owner, 2026-12-04: the first, guided version felt "on rails"): as when felling,
  the stroke lands where you aim (into an open cut: its bottom), the edge is the axe's 13 cm, the
  wheel / right click lean the blade along the trunk, towards the player (standing at the cut, the
  left face's strokes lean right: a V) or towards the middle of the cut in progress. The player makes
  the V. Wood cut free (the wedge between two cuts that met, a splinter) falls off as chips: a flood
  fill from the window's two ends after each stroke. The first stroke opens a window centred where its
  V would be (half length 1.9 R + 12 cm, at most 55 cm); strokes must land inside it ("Finish the cut
  you started"). The trunk parts at SNAP_HELD 15 % of fibres; the rest tears with ring slabs. Each
  half is cropped to its wood rows.
- **Pieces draw the whole tree model** (shared one-instance MultiMesh) and keep their part in the
  shader (`tree_piece.gdshaderinc`): the tube by s range and window slabs, branches and leaves by
  the s where they grow on the main chain (a per-model lookup texture from the .skel), twigs in a
  cut's mouth chopped off, buried twig bases inside a window discarded. No TubeBuilder and no parts
  cache yet: they are the optimization if many pieces are near (each piece costs the tree's
  vertices again, most collapsed).
- **Physics**: pieces are frozen kinematic bodies. After a cut a piece without thick limbs lays both
  ends on the terrain (a short tween, lifted where the ground rises between them); one with limbs
  drops only its cut end, turning about its far end. No dynamic pieces yet (they come with carry).
- **Guards** (hints, never blocks of the axe itself): a stroke on the base of a thick limb ("Cut off
  the branch first", until M4), too thin (< 8 cm), too close to an end or another cut, one cut in
  progress per piece (MAX_WINDOWS 3: two cut ends plus the cut in progress).
- **Instance uniforms are scarce**: Godot gives every instance with instance uniforms 16 slots of the
  global buffer (65536 by default: 4096 instances) and the forest's ~4000 tree groups use nearly all
  of it. The buffer is doubled in project.godot; the wood's grain axis is a material uniform (one
  material per window), not an instance one.
- **Worker tasks must be waited for**: a task whose Callable holds a script object (a window) and is
  never waited for outlives the script engine and crashed the game on quit.
- Measured (`--buck`, free V strokes at 35° and power 0.85, all four species): birch 18 cm 5-6
  hits, beech 24-28 cm 8-19, spruce 33-37 cm 17-19, oak 35-38 cm 29-32 (as felling: 36); lengths
  within 2 cm of the plan; worker job ≤ 0.54 s, split ≤ 0.72 s; main thread ≤ 2.8 ms. BUCK_BITE
  (1.2) is the knob if it feels long.
- Not done yet: hot/cold window compression, tape-mark snapping, the "will be kindling" hint, the F3
  overlay of the aimed piece, the TubeBuilder parity test, --woodstress.

## M4 Limbing at the junction, crown and twigs
Generator:
- --round-limbs: thick-limb chains (root R ≥ thick_r) become round tubes with the same attributes.
- Regenerate the GLBs; validate the cap (≤ +2.5k per adult total).

Axe:
- LIMB and SWEEP classification (limb_zone, s_emerge snap, limb_sweep).

Cutting:
- Child-chain windows (COLOR limb-filtered holes, adaptive voxel) for d ≥ limb_window_d; capped snap cuts for thick_d..limb_window_d.
- Stub stays on the parent with a sealed face.
- Detached limb becomes a TreePiece carrying its sub-limbs and clusters.

Twigs:
- Cluster sweep → Twig items (frozen body, layer 64, one capsule, parts-cache mesh trimmed at s_emerge plus a fan cap, group 'twig').
- Brush heap MultiMesh past MAX_TWIGS.
- leaf_wither_min parameter.

Physics: trunk re-settle when its supporting limbs are removed.
Files: tools/eztree/generate_trees.mjs, assets/nature/trees/**, scripts/felling/axe.gd, scripts/felling/sdf_window.gd, scripts/felling/tree_piece.gd, scripts/felling/twig_item.gd (new), scripts/felling/felled_tree.gd, scripts/felling/tree_parts.gd, shaders/outdoor/foliage.gdshader (wither uniform), scripts/level/cabin.gd, localization/strings.csv
Test: --limb on beech, oak and spruce: fell, then scripted cuts at every thick limb junction from the .skel, and sweeps along the trunk. Asserts:
- new limb pieces = thick limbs attached to the main chain;
- each piece owns exactly the expected chain and cluster ids (none lost or duplicated);
- stub length ≤ R_parent + 6 cm;
- no exposed open tube end: every piece end is a sealed window or a cap;
- spruce: N sweeps produce the expected twig items, and the crown loses exactly those cluster ids;
- trunk piece rests within 5 cm of terrain + radius;
- a bucking hit next to an uncut limb returns the guard hint;
- draw calls for one fully limbed beech ≤ 60;
- --bark shots: forest and felled limbs look the same, with no pop when a tree activates.
Done when: Branches come off by cutting near the junction. Twigs and leaves stay on the pieces that carry them or become twig items. The felled tree can be fully broken down into trunk pieces, limb pieces and twigs within the budgets.

### M4 as built (2026-12-08)
What differs from the plan above, and why:
- **No generator change, no SDF windows on limbs.** The thick limbs are not rounded in the GLB
  (`--round-limbs` not done): when a limb starts being cut it leaves the shared model (its bits and
  its sub-limbs' in `hidden_limbs`) and is drawn by its own mesh (`tree_parts.gd`): round bark tubes
  rebuilt from the skeleton's sections (same UV/UV2/TANGENT/COLOR as the model, so the bark looks
  the same), plus the model's own twig clusters and leaves cut out of its surfaces by COLOR (the
  "parts cache", indexed in a worker when the trunk first lies still). Cut faces are wood caps
  (felling_wood with the grain per vertex: CUSTOM0, `grain_custom`).
- **Snap cuts with a visible notch** for every limb, whatever its size: each stroke is worth
  `stroke_worth(power)` (a good one: 1); `strokes_needed = d / LIMB_HIT_D` per species bite
  (beech 8-10 cm: 3, oak 16-18 cm: 4-5, birch 5 cm: 2). The notch is drawn as a gap with a core
  of wood still holding, thinner each stroke, on the side away from the strokes. Free aim: the
  stroke goes where the axe points on the limb's base (within `LIMB_ZONE` of where it leaves the
  trunk, else "Cut it off closer to the trunk"); the first stroke fixes the cut.
- **Aiming**: the trunk piece has a `LimbBases` static body (layer 64, capsules over the limbs'
  bases) so the axe's ray (now mask 1|64) finds them; `raycast` traces trunk and limb bases.
- **The limb that comes off** is a `LimbPiece` (`limb_piece.gd`): stretches of thick chains,
  clusters and leaves, one MultiMesh of 2-3 surfaces. On it the axe strikes twigs off (sweep), cuts
  side branches off near their base and cuts across anywhere (both sides >= LIMB_PIECE_MIN): the
  far part with all on it becomes a new LimbPiece (`far_side`). Pieces thinner than TWIG_D are
  picked up as twigs. Collision: up to 10 capsules, layer 64 (and 1 from BLOCK_D, 12 cm).
- **Twigs (sweep)**: a stroke within LIMB_SWEEP of twig clusters strikes them off, before any cut
  there (trunk: `hidden_cl0/1` bits, ids < 192). Each becomes a twig item on the ground
  (`twig_item.gd`, one MultiMesh, an E area). The stub's twigs fall off with the limb.
- **Bundles (from M5, owner 2026-12-08)**: E picks twigs up (counter, toast "Twigs 3/10"); at
  WoodRules.BUNDLE_N = 10 a bundle of brushwood appears in front of the player
  (`brush_bundle.gd`). Carrying it is M5.
- **Coming to rest** (`TreeParts.rest_pose`): drop until the lowest point touches, tip the way
  the weight pulls until a second point touches, then roll about those two until a third does.
  The trunk piece uses it with its axis plus the limbs and twigs still on it (decimated to 120
  points); points already buried deeper than 15 cm (branches dug in by the fall) are ignored,
  the trunk's never. It re-settles after each limb off and each sweep (the next frames, one
  settle per frame). The old "both ends on the ground, then lift" lifted curved oak trunks 1.4 m.
- **Sounds**: limb off = dry crack, then a soft thud and leaves; twigs = rustle and a leaf burst.
- Measured (`--limb`, beech / oak / spruce): beech 9 of 10 limbs off (one 2.4 m up, out of
  reach), oak 6-8 of 8, spruce 77 of 77 twig clusters in 16 sweeps; the trunk ends on the ground.
  Main thread: limb off ≤ 4.6 ms (mesh build ≤ 2.7 ms), settle ≤ 5 ms in a frame of its own,
  stroke on a branch ≤ 6 ms.
- Not done yet: the build in a worker (strokes on big branches cost 2-6 ms on the main thread),
  the brush heap past MAX_TWIGS (every twig item is 2 draw calls), leaf withering, the --limb
  asserts on cluster ownership and draw calls, limbs on the underside the player cannot reach
  hold the trunk up until it is cut across.

## M5 (Outline) Carry on the shoulder, twig bundles
- carry.gd under player.eyes.
- Pickable pieces get an Area3D on layer 32 in group 'interact_wood' (whitelisted in cabin._update_target); pickability from WoodRules.classify().carry.
- Keys: E pick up, G drop, Q gentle throw.
- Axe put away while carrying; speed scaled by mass; shoulder pose with shadows off; carry_max_len cap so the piece fits the 0.9 m door.
- Twig counter; at bundle_n, a brush bundle item (kindling params).
- Hand-over to fire_station.begin_hold when entering FIRE mode.
Files: scripts/level/carry.gd (new), scripts/level/cabin.gd, scripts/level/player.gd, scripts/felling/tree_piece.gd, scripts/felling/twig_item.gd, localization/strings.csv
Test: --carry flag:
- after --buck, a 0.4 m round shows the prompt and a 3 m log does not;
- pick up, walk through the door and drop inside;
- 8 twigs make one bundle.
Done when: Pieces, branches and twigs can be picked up, carried and dropped, and twigs bundle after N.

## M6 (Outline) Woodpile behind the cabin and vertical splitting on the chopping block
Woodpile:
- woodpile.gd: stack zone x −3..1.8, z −1.15..−2.0 (≤ 1.2 m high); work zone z −2.5..−5.
- Scatter exclusion via a new forest_scatter.add_zone.
- Stacked pieces frozen, then baked into a MultiMesh per row.

Splitting:
- Chopping block placement is an owner decision: move AXE_BLOCK_POS or add a second block.
- SPLIT blade mode (t = −UP, edge across the round).
- Analytic splits: half, quarter, then eighth via LogFactory, with a new split_count parameter and a diameter clamp; built in a worker.
Files: scripts/level/woodpile.gd (new), scripts/level/cabin.gd, scripts/outdoor/forest_scatter.gd, scripts/felling/axe.gd, scripts/fire/log_factory.gd
Test: --woodpile:
- stack 10 pieces: they stay frozen and are merged into the MultiMesh;
- a 0.35 m × 0.4 m round on the block splits into the expected number of LogFactory pieces with correct metrics.
Done when: Wood can be stacked behind the cabin, and rounds can be split vertically into pieces that fit the fireplace.

## M7 (Outline) Indoor use: finite bag stock, fireplace fit, bench blanks
Fireplace:
- The bag becomes an inventory of params, starting empty.
- take_log_from_bag stays as an endless debug supply behind a test flag (fire tests and cabin._stack_logs).
- Fit check against fire_max_len / fire_max_d.
- green_moisture on fresh wood; seasoning per owner decision.

Workbench:
- new_blank_from(params): species colours as wood_grain uniforms, size clamp to carve_max.
Files: scripts/fire/fireplace.gd, scripts/fire/log_bag.gd, scripts/fire/fire_station.gd, scripts/wood/wood_piece.gd, scripts/workbench.gd, shaders/wood_grain.gdshader, localization/strings.csv
Test: - fire_integ_test, fire_motion_test and fire_station_test still pass with the debug supply.
- --indoor: a carried split piece goes into the bag and burns.
- A carried blank starts the bench with the right species and size.
Done when: The fireplace burns only wood the player brought in, and the bench carves blanks made from felled wood.

## M8 (Outline) Persistence
Save to user://:
- forest seed;
- felled tree markers (reload as stumps);
- FelledTree and piece serialize dicts (windows as int8+zstd);
- woodpile rows, bag stock and fireplace state.

Load them back after the forest build.
Files: scripts/util/save_game.gd (new), scripts/felling/felled_tree.gd, scripts/felling/tree_piece.gd, scripts/level/woodpile.gd, scripts/fire/fireplace.gd
Test: --savetest: fell, buck and stack, save, reload the scene. Piece count, spans, transforms and window bytes are equal, and the stumps are present.
Done when: Work done in the forest survives quitting the game.

# Owner decisions (with recommended defaults)
- Piece sizes, to discuss separately. Recommended defaults, all in WoodRules: trunk pieces at least 0.25 m long; limb pieces at least 0.40 m; fireplace limit 0.45 m long × 0.18 m diameter; carving blank limit 0.25 × 0.15 m; rounds thicker than 0.20 m must be split on the block.
- Persistence and the empty bag. Recommended: build persistence last (M8), and until then start each session with a small starter pile of about 6 split logs at the woodpile. Keep the endless bag only as a debug/test supply.
- Chopping block. Recommended: add a second splitting block at the woodpile behind the cabin (north), and keep the current block by the door as the axe rack.
- Fresh wood and drying. Recommended: felled wood starts at moisture 0.45, and drying on the pile waits for persistence. Until then, wood taken from the pile counts as seasoned (0.18) so fires behave as today.
- Bucking feel. Recommended: V-cut faces at 30° (wider V = more wood lost on thick trunks), the cut completes when 15% or fewer fibres hold, and about 12-18 hits for a 40 cm beech. The bow saw and hand saw come later and reuse the same window code with a flat cut.
- Limb cutting. Recommended: branches 8 cm and thicker get a visible axe notch; branches of 5-8 cm come off cleanly after a few hits; anything under 5 cm is a twig, swept off together.
- Leaves after the fall. Recommended: they stay on their twigs and branches and slowly fade (leaf_wither_min = 30 game minutes). Twigs beyond 40 merge into a static brush heap.
- Carry controls. Recommended: E picks up, G drops, Q throws gently. The axe goes back on the shoulder while carrying, speed is scaled by mass, the limit is 35 kg, and 8 twigs make one bundle.
- Whether to regenerate all 18 tree models twice: once for the round trunk (M1) and again for round thick branches (M4). Recommended: yes, the generator output is deterministic and the impostors rebake automatically.
- Triangle budget for the round trunk. Recommended: at most +1.5k triangles per adult tree, accepted only if the F3 frame time on Low rises by 0.5 ms or less. Otherwise reduce the sides and rings with generator flags.

# Risks
- Godot import with the new attributes: UV2, TANGENT and especially COLOR_0 under vertex compression, generate_lods, deduplicate_surfaces and shadow meshes. Their survival is assumed, not proven. Mitigation: the M1 --trunk asserts check that the ids are exact and the s/pxz error is ≤ 1 mm. If not, use force_disable_compression on the tree imports. As a last resort, a separate parts GLB loaded only for felling.
- Parity between JS, GDScript and GLSL formulas: ring table, polygon SDF, flare and bark_map. Drift would bring the seams back. Mitigation: export the ring table (no spline refit in Godot), keep one documented formula per language, and run order-independent parity tests in M1 (validate_glb, --trunk) and M3 (TubeBuilder vs GLB within 0.3 mm).
- GDScript speed on the laptop. Grid fill, Surface Nets, flood fill and tube rebuilds run 0.15-0.5 s per job. First-hit latency depends on warm-on-aim. Mitigation: slab-lazy meshing, small windows, MAX_WOOD_JOBS 2, and latency logged in every test. Surface Nets and the fill are the C++ candidates if the owner ever allows C++.
- Triangle and fill cost on the iGPU: +1.0-1.3k tris per adult near tree plus shadows, and a blend that now covers all bark. Mitigation: chord side rule and ring-step flags, the validate_glb cap, the LOD threshold of 4 on Low, single_below, the narrow blend with a coherent branch, and the M1 F3 gate.
- Physics: unfrozen pieces under Jolt on slopes, pieces left where the scripted landing put them (the fall ignores rocks, trees and the cabin), and trunks dropping when their supporting limbs are cut. Mitigation: kinematic settle for heavy pieces, ShapeCast depenetration, refreeze when asleep, MAX_AWAKE_PIECES. The COM-origin body with a TreeSpace child avoids a custom COM far from the origin.
- Curvature inside windows: a T-aligned window on gnarly limbs relies on the per-row centre LUT, so rings or bark may shift slightly at the window ends. Mitigation: shorter windows on limbs (L_w ≤ 0.4 m), and the per-vertex skeleton projection is the reference.
- Seam lighting where the tube meets a window: the 1-voxel overlap plus analytic normals on outer-bark Surface-Nets vertices should hide it. It still needs one visual tuning pass, using shots from --fell and --buck.
- Regenerating the models rewrites every GLB, trees.json, .import file and impostor, twice (M1, M4). The committed GLBs already differ from the manifest in bytes, so compare geometry. Model names must stay stable (forest_piece.gd, border_plan.gd). Needs npm install and Node v22. EZ-Tree options, including the Deciduous sectionLength quirk, must not change.
- Export packaging: .skel is not a Godot resource and needs the *.skel include filter, or exported builds can fell trees but not cut them.
- Gameplay gaps until M5-M8: no carry, no woodpile, no persistence. With the bag still endless until M7 this is harmless; when the bag starts empty, a starter pile is needed. Spruce has many thin branches, so limbing it may feel long: tune limb_sweep per species.
- Stale state: hit-tree COW grids and the per-file parts caches grow during a session. Mitigation: FellingTree is freed at handover, hot/cold windows are capped, and parts caches are freed when no FelledTree of that model remains.