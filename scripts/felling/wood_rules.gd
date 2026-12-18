extends RefCounted
## Sizes and limits of felled wood, in one place (docs/design/destructible_trees.md, WoodRules).
## Metres and kilograms. The owner tunes these; nothing here blocks the player hard: pieces out of
## a limit are only marked (too big for the fireplace, needs splitting on the block, ...).

const TRUNK_MIN_D := 0.15 ## thinner than this the main chain counts as a big branch
const BUCK_MIN_D := 0.08 ## the axe cuts across the trunk down to this diameter (thinner: later, saws)
const PIECE_MIN_LEN := 0.25 ## shortest log worth keeping (shorter: kindling)
const FIRE_MAX_LEN := 0.45 ## the fireplace takes logs up to this long...
const FIRE_MAX_D := 0.18 ## ...and this thick (thicker: split them first)
const CARVE_MAX_LEN := 0.25 ## a carving blank fits the bench up to this long...
const CARVE_MAX_D := 0.15 ## ...and this thick
const MUST_SPLIT_D := 0.20 ## rounds thicker than this are split on the block before use
const CARRY_MAX_KG := 35.0 ## heaviest piece carried on the shoulder
const CARRY_MAX_LEN := 1.6 ## longest piece carried (it must fit through the door)
const HAND_MAX_KG := 8.0 ## carried in one hand
const BLOCK_D := 0.12 ## pieces at least this thick block the player (thinner: only the axe sees them)

# bucking with the axe (cutting across the lying trunk: free strokes from above, the player makes the V)
const BUCK_BITE := 1.2 ## depth of a stroke from above, relative to felling (the swing comes down)
const SNAP_HELD := 0.15 ## the trunk parts when this fraction of its fibres or fewer still hold
const LIMB_GUARD := 0.05 ## a cut must stay this far from a thick branch's base (beyond its radius)

# limbing (cutting branches off a felled tree, and cutting them up)
const LIMB_ZONE_MIN := 0.25 ## a branch is cut off within this far from where it leaves the trunk...
const LIMB_ZONE_K := 2.0 ## ...or this many radii of the trunk there, if more
const LIMB_HIT_D := 0.04 ## a good stroke cuts this much of a branch's diameter (hits = d / this)
const LIMB_CUT_MIN_D := 0.03 ## thinner wood is not cut with the axe (twigs: struck off whole)
const LIMB_PIECE_MIN := 0.25 ## shortest piece of a branch worth cutting off
const LIMB_SWEEP := 0.5 ## a stroke on the wood strikes off the twigs growing this close to it
const TWIG_D := 0.05 ## a piece of branch thinner than this is picked up as twigs
const BUNDLE_N := 10 ## twigs picked up make a bundle of brushwood (owner, 2026-12-08)

## Green wood density (kg/m3): heavier than seasoned, full of water.
const GREEN_DENSITY := {"beech": 980.0, "oak": 1010.0, "birch": 880.0, "spruce": 720.0}


## What a piece is good for: {carry ("shoulder" / "hand" / "no"), fire_ok, carve_ok, needs_split,
## kindling, label}.
static func classify(length: float, d: float, mass: float) -> Dictionary:
	var carry := "no"
	if mass <= HAND_MAX_KG and length <= 1.0:
		carry = "hand"
	elif mass <= CARRY_MAX_KG and length <= CARRY_MAX_LEN:
		carry = "shoulder"
	var kindling := length < PIECE_MIN_LEN or d < 0.05
	var needs_split := d > MUST_SPLIT_D
	var fire_ok := length <= FIRE_MAX_LEN and d <= FIRE_MAX_D
	var carve_ok := length <= CARVE_MAX_LEN and d <= CARVE_MAX_D
	var label := "log"
	if kindling:
		label = "kindling"
	elif length <= FIRE_MAX_LEN * 1.3:
		label = "round" if needs_split else "firewood"
	elif mass > CARRY_MAX_KG:
		label = "heavy log"
	return {"carry": carry, "fire_ok": fire_ok, "carve_ok": carve_ok, "needs_split": needs_split,
		"kindling": kindling, "label": label}
