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

# bucking with the axe (a V cut across the lying trunk)
const BUCK_FACE_DEG := 30.0 ## half angle of the V: wider = more wood lost on thick trunks
const BUCK_BITE := 0.8 ## depth of a bite across the trunk, relative to felling
const KERF_SNAP := 0.12 ## hits within this distance of a cut in progress go into it
const SNAP_HELD := 0.15 ## the trunk parts when this fraction of its fibres or fewer still hold
const LIMB_GUARD := 0.05 ## a cut must stay this far from a thick branch's base (beyond its radius)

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
