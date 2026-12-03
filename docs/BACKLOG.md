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
- **Bucking the felled trunk into firewood logs**, picking them up and carrying them (also to the
  fireplace: see the burn idea).
- **Burning unwanted pieces in the fireplace**: needs pick up / carry / drop interaction.
- **A crate where wood is sold** (from Arbor Simulator's idea): put wood in, it is sold.
- **Felling young trees** (today only adult trees can be felled: young ones are too thin for
  the notch logic).
- Chainsaws: decided against for now (axe only).

### World
- **Seasons**: palettes, terrain mix and snow as parameters of the same forest.
- **Saving**: felled trees, chosen seed, carried/placed objects, fireplace state.

## Polish
- Freeze after "Play": the cabin's _ready still blocks ~1 s (cabin builder, exterior, forest
  nodes, look presets) with the loading screen up; the fireplace's heavy part is already deferred.
- Loading of a seed world ~50-60 s in Low: rounding tree scales to 0.1 instead of 0.05 would
  halve the felling bands to prepare (~15 s less).
- Editor guide (hand_area_gizmo.gd): clearer labels ("border planted by the tool"), and a note
  that anything under HandPlaced counts, anywhere on the map.
- Forest test views for seed worlds: a view of the ford (its position changes with the seed).

## Known issues
- High quality looks murky (volumetric fog + SSAO).
- At "Evening" the canopy stays bright orange.
- Far trees (impostors) differ a little in colour from the near ones.
- Grey saw-tooth hills of the sky at the horizon (autumn_sky.gdshader).
- Medium at the dense border: up to ~40 ms per frame on the laptop (close foliage overdraw).
- Recorded sounds: volumes still to be tuned by ear (stream sound included).
