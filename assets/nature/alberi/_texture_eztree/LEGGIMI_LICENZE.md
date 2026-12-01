# Texture di EZ-Tree — licenze

| File | Origine | Licenza |
|---|---|---|
| `ash_color.png`, `aspen_color.png`, `oak_color.png`, `pine_color.png` | pacchetto npm `@dgreenheck/ez-tree@1.1.0`, `src/lib/assets/leaves/` | MIT (licenza del repository, vedi `LICENSE_EZ-Tree_MIT.txt`) |

Sono rametti con foglie su sfondo trasparente (PNG 1024×1024 a palette, alfa nel canale tRNS),
gambo in basso al centro: vanno sulle card del materiale `foglie` così come sono (UV 0..1).
`pine_color.png` sembra un rametto di abete rosso (Picea): va bene per l'abete.
Sono verdi: per l'autunno vanno tinte nello shader o sostituite (vedi `assets/nature/foglie/`).

## Cortecce

Le cortecce di EZ-Tree **non** sono state copiate. Le loro fonti, per riferimento:
oak = Poly Haven `bark_brown_02` (CC0, già nel progetto in `assets/textures/corteccia/`),
willow = Poly Haven `bark_willow_02` (CC0), birch e pine = TextureCan (CC0).

Tutte le texture di **ambientCG sono CC0** (https://docs.ambientcg.com/license/). Cortecce
disponibili (ricerca API `type=Material&q=bark`, 16 risultati) e uso consigliato:

| ambientCG | Tag ambientCG | Per |
|---|---|---|
| Bark012 | brown, oak | quercia |
| Bark014 | brown, fir, forest | abete |
| Bark004 / Bark009 / Bark005 | light, smooth | faggio (liscia e chiara: da verificare a vista, nessuna è taggata "beech") |
| Bark011 | green, grey, moss | faggio con muschio |
| Bark001, 002, 003, 006, 007, 008, 010, 013, 015, 016 | varie | alternative |

Nessuna corteccia ambientCG è taggata "birch": per la betulla usare la `birch` di TextureCan (CC0,
https://www.texturecan.com/details/221/) o una betulla di Poly Haven, se presente.
