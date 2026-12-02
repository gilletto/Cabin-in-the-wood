# The Woodworker's Workshop · Fireplace and carving bench in Godot 4.7

[The fireplace](#how-the-fire-changes) · [The carving bench](#the-carving-bench)

The player brings firewood into the cabin, places a piece in the hearth and sits down to watch it burn. From the chair they must be able to recognise the log just added, see which end catches fire and follow its consumption down to the embers. A knot or a gouge mark makes it recognisable even when it starts to blacken.

## How the fire changes

Ideally divide each log into three zones, the two ends and the centre. For each one keep two distinct values, **heat** and **remaining fuel**. Proximity to an ember or to another burning piece heats the exposed zone. During combustion that zone loses material. The heat drops more slowly, so the ember stays visible even after the flame has lowered.

| Moment | What the player sees | How to render it in Godot |
|---|---|---|
| Ignition | The end resting on the ember darkens first. A small flame works its way into the gap between the logs. | Place a few `GPUParticles3D` emitters in the hot zones. A flipbook, a sequence of frames on a texture, gives shape to the tongues of fire. Vary starting phase, height and duration. |
| Charring | The black advances in patches. The farthest end keeps its grain. | Use a `ShaderMaterial` that blends wood and charcoal according to the local consumption. Anchor the mask to the log so the patches rotate together with the piece. |
| Embers and ash | On the bottom, red points, orange cracks and grey crusts alternate. A flake comes off and uncovers a livelier surface. | Create a bed of small dark volumes. A mask limits the emission to the cracks. The ash covers part of the glow and its detachment reveals it. |
| Consumption and collapse | A support point thins out. The log above turns slightly, opens a gap and changes the look of the fire. | For normal wood, gradually deform the mesh towards a consumed shape. At visible thresholds, update the simplified collisions and wake up the `RigidBody3D` resting on it. |
| Dying out | The flames become lower. A few red points remain under the ash and the room slowly darkens. | Reduce the flames as the fuel runs out. Let the glow of the embers and the ambient light of the fireplace decay following the residual heat. |

## Light, air and sound from the chair

- **Light.** A warm short-range `OmniLight3D` lights the inner stone, the floor and the chair leg. Keep the component due to the embers stable. The wider variations follow a flare-up or a log that shifts, so the room stays restful even during a long observation.
- **Sparks and sound.** An `AudioStreamPlayer3D` places the crackle in the hearth. When a support gives way, the same event produces a localised snap and a short puff of sparks with a `one_shot` emitter.
- **Smoke.** When fresh wood is added, let a thread of smoke rise from the contact point. Keep it light so that grain, embers and the movement of the flames stay readable.
- **Hot air.** As a finishing touch, use a small surface with a shader that samples `hint_screen_texture` and slightly distorts the bricks above the fire. In 3D the screen copy precedes the transparent objects. Check the overlap with flames and smoke from the chair and when approaching the fireplace.

## Burning the bench leftovers

**Shaving.** The player picks up a curl of wood and places it on the ember. The edge catches, the flame follows the curve for an instant and the curl folds into a flake. For the first version a short animation of shape and material is enough.

**Carved offcut.** Keep the mesh worked by the player. The exposed zone blackens while the gouge groove stays visible. At an advanced stage the offcut can give way into a few charred fragments. If you want to see the fire erode that exact groove, you can reuse the editable carving volume and update only the consumed zones at intervals. The cost with several burning pieces must be measured on the prototype.

**Log.** It accompanies a pause of several minutes. It can use prepared consumption shapes and simple collisions. During an accelerated test the sequence between blackening, loss of support and discovery of the ember must still be readable.

## First test in Godot

1. Arrange two crossed logs on a bed of embers and choose the framing from the chair.
2. Add flames at two points with different rhythms and a warm light on the edge of the fireplace.
3. Speed up the consumption of the point that supports the upper log. At the collapse make it settle, uncover the ember and produce a snap with a few sparks.
4. Bring the consumption back to a slow pace and watch the fireplace for a minute. Check that it is clear which zone is burning, that the log rests on the visible geometry and that the light variations are pleasant from the chair.

The first milestone is to see **a piece lose its support and reveal an already burning ember**. This single event makes it possible to evaluate wood consumption, light, physics and audio together before investing in air distortion or volumetric erosion.

## Godot 4.7 documentation

- [GPUParticles3D · flames, smoke and sparks](https://docs.godotengine.org/en/4.7/classes/class_gpuparticles3d.html)
- [BaseMaterial3D · emission and materials](https://docs.godotengine.org/en/4.7/classes/class_basematerial3d.html)
- [OmniLight3D · local lighting](https://docs.godotengine.org/en/4.7/classes/class_omnilight3d.html)
- [RigidBody3D · settling of the wood](https://docs.godotengine.org/en/4.7/classes/class_rigidbody3d.html)
- [AudioStreamPlayer3D · positional audio](https://docs.godotengine.org/en/4.7/classes/class_audiostreamplayer3d.html)
- [Screen-reading shaders · air distortion](https://docs.godotengine.org/en/4.7/tutorials/shaders/screen-reading_shaders.html)

## The carving bench

The player clamps a raw block in the vise, steps closer and rests the U-shaped gouge on it. Pushing the mouse digs a groove. If they make a second pass beside the first, a ridge remains between the two grooves. They can turn the piece and decide whether to keep it or take it away with a transverse cut. This is the first interaction to build, before a complete figurine.

### Choosing the technique

| Technique | Where I would use it | Consequence for the player |
|---|---|---|
| Height grid | Tablets, engravings and bas-reliefs on one face | It allows digging a hollow. Each position on the board corresponds to a single height, so an undercut requires another representation. |
| Smooth voxel volume with signed distance field (SDF) | Block in the vise, full-round figurines | Two passes on different faces can meet on the same edge. The resolution of the volume determines how thin a ridge can be. |
| Shapes prepared in stages | Recipes with a predetermined outcome | Each zone can go from raw to finished. The transitions must be prepared for each recipe and the freedom to change shape is limited. |

**Choice for the prototype:** a single volumetric block with an optional guide. I would try Zylann's Voxel Tools extension. A `VoxelBuffer` holds the distance field and a smooth-voxel mesher, such as `VoxelMesherTransvoxel`, derives the mesh from it. GDScript handles input, vise and pass. The gouge profile and the protection of the shape are logic to be developed. [Voxel Tools releases](https://github.com/Zylann/godot_voxel/releases) · [Mesh generation from a buffer](https://voxel-tools.readthedocs.io/en/latest/api/VoxelMesher/)

### From the mouse to the cut

1. **Set up the scene.** A stable `Camera3D` looks at the vise. A `Node3D` acts as the pivot for the block and its `MeshInstance3D`. The left button guides the gouge, the right one rotates the piece with the blade raised. The grain and the guide shape share the block's local coordinates.
2. **Rest the edge.** Project a ray from the cursor and look for the first intersection with the surface of the volume. For a prototype you can advance along the ray within the limits of the block and refine the point where the field changes sign. This lets you touch the bottom of a freshly dug groove right away even if the physical collider is still approximate.
3. **Follow the gesture.** At the start of the pass fix the resting point, inclination and maximum depth. During the push connect the successive positions of the edge with a continuous cut. For the first test a short straight stretch is enough. Keeping the height along the stretch lets the edge cross an empty groove and meet the next ridge. When the mouse is still it does not deepen the cut.
4. **Update the wood.** The gouge removes a channel with a rounded bottom. For a chisel use a flat-bottomed profile. Update the samples inside the volume travelled by the edge and then rebuild the affected surface. With the "inside negative" convention, the subtraction in the field is expressed as `max(wood, -cut)`, where `cut` describes the volume swept by the blade.
5. **Let the shaving appear.** When the cut removes material, extend a curved ribbon along the edge and start the scraping sound. When the edge exits or crosses a void, detach the ribbon and stop the sound. For collectable shavings a light mesh and a simple collider are enough. The fine dust can use particles.

### Guided carving with a model

For the first experiment I would use a mathematical egg. For an owl downloaded online I would choose a closed mesh, with a beak and wings recognisable in silhouette and a license suitable for the project. A wood-material copy can be shown next to the bench. A second copy, converted to SDF before the game, defines the volume to protect. [Mesh conversion with VoxelMeshSDF](https://voxel-tools.readthedocs.io/en/latest/api/VoxelMeshSDF/)

With the guide active only the part of the cut outside the shape is subtracted. With fields in the same space and inside negative, the removable volume is `max(cut, -shape)`. Then the subtraction is applied to the current wood. By switching the guide off you can carve a feather deeper. Switching it back on protects future passes without filling the groove already made. A lighter first aid is to show the reference shape while leaving the player free to go beyond it.

### Look of the wood and cost of the detail

On the raw block I would use an opaque material with longitudinal fibres along the axis. An end-grain wood texture shows the rings on the ends. On the new surfaces these readings can be blended according to the local orientation. It is an approximation for the first tests. For a deep dig, a shader that computes the rings in three dimensions lets you see the grain change with depth. The raking light on the bench reveals the difference between a curved bottom and a flat facet. For sanding and oil, initially a mask updated under the cloth that modifies fine relief, colour and roughness is enough.

With a piece 16 cm long and a gouge 8 mm wide, try 64 and 128 cells along the major axis. The step goes from 2.5 to 1.25 mm and the edge occupies about three or six cells. Halving the step on all three axes multiplies by eight the number of cells of a dense grid. These are configurations to compare on the development PC. Measure the time of the cut and of the mesh rebuild during a long pass. If rebuilding the whole piece causes stutters, divide it into sections and update the touched ones, including the margin the mesher needs on the edges.

### Shavings and performance

A curl grows on the blade, falls on the bench and joins the pile. Visual detail matters in all three moments, while physics is mostly needed during the fall.

#### Finding the cost

Repeat the same pass on the same block, first with shaving generation on and then turning it off. Keep the carving active in both tests. In **Debugger → Profiler** compare time per frame and physics time. In **Monitors** follow the number of nodes, active physics bodies and draw calls. [Godot 4.7 Profiler](https://docs.godotengine.org/en/4.7/tutorials/scripting/debug/the_profiler.html) · [Performance monitors](https://docs.godotengine.org/en/4.7/classes/class_performance.html)

| Symptom | Intervention to check |
|---|---|
| A spike coincides with the detachment of each curl. | Count how many scenes and meshes are created per pass. Reuse the bodies and update a single curl on the blade. |
| The frame stays slow even with the blade still. | If physics time and active bodies increase, limit bodies and collisions. If draw calls increase, group the deposited shavings. |
| The stutters persist with shaving generation turned off. | Measure separately the volume edit, the mesh rebuild and the update of the piece's collider. |

#### From the blade to the fireplace

1. **On the blade.** Extend a single ribbon according to the distance travelled while the edge removes wood. With the mouse still or in the void the growth stops. Release or reaching the chosen length causes the detachment. The quantity produced thus stays independent of the frequency of the mouse events.
2. **During the fall.** As a first configuration to measure, prepare eight reusable `RigidBody3D` with a simple collision shape. Through layers and masks make them collide with the bench and the floor, excluding mutual collisions. If the eight bodies are busy, use a short animated fall for the new fragments. On reuse restore the body's position, velocity and state.
3. **On the bench or on the floor.** When the curl stops, transfer its pose into a `MultiMeshInstance3D` and disable physics, collisions and display of the recycled body. Use two or three shared meshes, one per curl variant, with one MultiMesh per variant. Also impose a limit on the visible instances. Beyond the threshold, the new material makes a small pile grow. [MultiMesh in Godot 4.7](https://docs.godotengine.org/en/4.7/tutorials/performance/using_multimesh.html)
4. **Collecting.** A single interaction area lets you take a handful from the pile and carry it to the fireplace. Reduce its quantity when taking. If you need to pick up a specific curl, reserve the individual interaction for the last two or three products.

#### Test on the bench

Carve for a minute and leave the gouge still for ten seconds. Compare in milliseconds the first and the last pass. The pile must grow, the active bodies must return close to the initial value after the fall and the time per frame must stay stable throughout the session. Repeat under the same conditions after each change to understand which intervention made a difference.

### Playable tests in order of development

1. **Edge.** Dig a block without texture, rotate it by 90 degrees and resume the cut from the other face. The groove must be continuous.
2. **Ridge.** Carve two parallel grooves and cross them sideways. In the void the edge is silent, on the ridge it detaches a shaving, in the second groove the shaving stops.
3. **Shape.** Make the egg emerge with the guide, switch it off and carve a notch. When the guide is switched back on the notch stays visible.
4. **From the bench to the fireplace.** Pick up a shaving and an offcut marked by the gouge. Sitting in front of the fire, the first is consumed quickly while the offcut keeps the groove during the blackening.
