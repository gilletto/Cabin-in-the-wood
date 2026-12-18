# Changelog

Short list per version. The readable story is in `docs/devlog/`.

## Unreleased
- Felled trees no longer sway in the wind; moss stays on its side while falling.
- Fixed: a tree could stay half-fallen when hitting fast.
- The stream sounds quieter and muffled inside the cabin.
- Round tree trunks with one continuous bark: no streaks, no seam at the axe band.
- Faster loading: trees are made ready for the axe around the player, not all at start.
- The falling tree breaks the branches it lands on, depending on its weight and their thickness.
- The fall sounds start when the trunk moves; the crash lines up with the impact.
- Bigger trees hit harder: louder impact, more cracks, more leaves, the crown quivers.
- Stumps look like real ones: axe bites as facets, two levels with a torn step between them,
  slabs along the rings, warmer wood, rings on the end grain, chips on and around the stump.
- Each stroke leaves chips on the ground; thin torn fibres on the hinge (Medium/High).
- The butt of the felled trunk slides off the stump.
- The felled trunk is solid along its real shape; the axe can aim at it.
- Cut the felled trunk into logs anywhere with the axe: free strokes from above, you make the V.
- Fixed: swirling lines on the end grain (chopping block, stump tops).
- The wood groans while the tree falls, until the crash; no creak under the last strokes.
- Limbing: cut the branches off the felled trunk near where they grow; a notch opens, the branch
  falls, a stub with its rings stays.
- Branches on the ground can be cut again: side branches off, cuts across, twigs struck off.
- Twigs struck off fall to the ground; pick them up with E: 10 make a bundle of brushwood.
- The trunk settles on what still holds it up, and lies down once bare.
- Fixed: trees next to a felled one stayed flat photos up close.
- Jump with Space; crouch holding C or Ctrl (slower, quieter steps; you stay down under low beams).
- With the felling report the hinge creaks at once, then the fall: the creak goes down under the
  rustle of the fall and fades out just before the crash.
- The felled tree starts moving sooner after the last stroke (the split takes ~0.8 s, was ~2.5 s).

## v0.1.0 — 2026-12-03
- Carving bench: free-form carving, saw, sanding, guide shapes.
- Cabin with a simulated fireplace (fire, combustion, sounds).
- Autumn forest around the cabin: terrain, trees, stream, path, quality presets (F4).
- Tree felling with the axe: notch, hinge, fall, stump.
- Worlds from a seed and start screen; English and Italian.
