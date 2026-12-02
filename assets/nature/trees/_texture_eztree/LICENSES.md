# EZ-Tree textures — licences

| File | Origin | Licence |
|---|---|---|
| `ash_color.png`, `aspen_color.png`, `oak_color.png`, `pine_color.png` | npm package `@dgreenheck/ez-tree@1.1.0`, `src/lib/assets/leaves/` | MIT (repository licence, see `LICENSE_EZ-Tree_MIT.txt`) |

They are twigs with leaves on a transparent background (1024×1024 palette PNGs, alpha in the tRNS channel),
stalk at the bottom centre: they go on the cards of the `leaves` material as they are (UV 0..1).
`pine_color.png` looks like a Norway spruce (Picea) twig: fine for the spruce.
They are green: for autumn they must be tinted in the shader or replaced (see `assets/nature/leaves/`).

## Barks

The EZ-Tree barks have **not** been copied. Their sources, for reference:
oak = Poly Haven `bark_brown_02` (CC0, already in the project in `assets/textures/bark/`),
willow = Poly Haven `bark_willow_02` (CC0), birch and pine = TextureCan (CC0).

All **ambientCG** textures are CC0 (https://docs.ambientcg.com/license/). Available barks
(API search `type=Material&q=bark`, 16 results) and recommended use:

| ambientCG | ambientCG tags | For |
|---|---|---|
| Bark012 | brown, oak | oak |
| Bark014 | brown, fir, forest | spruce |
| Bark004 / Bark009 / Bark005 | light, smooth | beech (smooth and light: to be checked by eye, none is tagged "beech") |
| Bark011 | green, grey, moss | beech with moss |
| Bark001, 002, 003, 006, 007, 008, 010, 013, 015, 016 | various | alternatives |

No ambientCG bark is tagged "birch": for the birch use the TextureCan `birch` (CC0,
https://www.texturecan.com/details/221/) or a Poly Haven birch, if present.
