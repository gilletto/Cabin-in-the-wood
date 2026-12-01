# Crediti

## Icone
- `assets/icons/hatchet.png`, `assets/icons/chisel.png`, `assets/icons/hand-saw.png`:
  Delapouite, https://game-icons.net, licenza CC BY 3.0
  (https://creativecommons.org/licenses/by/3.0/). Convertite a runtime in bianco su trasparente.
- Le icone di coltello, sgorbia e carta vetrata sono disegnate nel progetto
  (`scripts/ui/tool_icons.gd`).

## Texture
Foto PBR da Poly Haven, licenza CC0 (https://polyhaven.com/license): non serve citarle, ma è
buona abitudine. Si vedono solo negli stili grafici realistici (F6); lo stile "Attuale" è tutto procedurale.
- `assets/textures/tavolo/`: Wood Table Worn, https://polyhaven.com/a/wood_table_worn (2K; la mappa AO/rugosità importata a 1K)
- `assets/textures/pavimento/`: Wood Floor Worn, https://polyhaven.com/a/wood_floor_worn (1K)
- `assets/textures/tronchi/`: Rough Wood, https://polyhaven.com/a/rough_wood (1K)
- `assets/textures/pietra/`: Rock Surface, https://polyhaven.com/a/rock_surface (1K)
- `assets/textures/corteccia/`: Bark Brown 02, https://polyhaven.com/a/bark_brown_02 (file 2K, importati a 1K)

## Suoni
- Generati via codice (`scripts/fx/sfx.gd`), provvisori.

## Suoni del camino
Registrazioni da Freesound, tutte con licenza CC0 (pubblico dominio,
https://creativecommons.org/publicdomain/zero/1.0/): non serve citarle, ma è buona abitudine.
Tagliate e ritoccate per il gioco in `assets/audio/fire/` (dettagli per file in `assets/audio/fire/LEGGIMI.md`).
- BonnyOrbit, "Fireplace crackling wood little flame.wav", https://freesound.org/people/BonnyOrbit/sounds/484338/
- Sadiquecat, "Inside fireplace (Crackling)", https://freesound.org/people/Sadiquecat/sounds/800660/
- petebuchwald, "Fireplace for Six Minutes (Stereo)", https://freesound.org/people/petebuchwald/sounds/496130/
- laribum, "burning-fire-steam.wav", https://freesound.org/people/laribum/sounds/213802/
- bassimat, "Water Poured onto a Burning Fireplace – Hissing Steam and Sizzling Embers", https://freesound.org/people/bassimat/sounds/870180/
- Ambient-X, "Campfire deer camp - hot air leaking from wet wood - part 3.wav", https://freesound.org/people/Ambient-X/sounds/660297/
- cribbler, "Fireplace snappy", https://freesound.org/people/cribbler/sounds/592380/
- 29chaza, "Fire_Wood_Crackle_Dry.WAV", https://freesound.org/people/29chaza/sounds/418274/
- 16FThumaF, "13_Fire in fireplace.wav", https://freesound.org/people/16FThumaF/sounds/499032/
- martats, "fireplace", https://freesound.org/people/martats/sounds/138018/
- mltrig, "Fire with wet wood.wav", https://freesound.org/people/mltrig/sounds/220786/
- florianreichelt, "fire crackles", https://freesound.org/people/florianreichelt/sounds/563766/
- ventousawins, "wooden log drop", https://freesound.org/people/ventousawins/sounds/681416/
- Vrymaa, "Wood logs - woodshed", https://freesound.org/people/Vrymaa/sounds/734628/
- ninjaotter, "Fire Iron, Poking Wood, Fireplace, Indoors, Clanging metal", https://freesound.org/people/ninjaotter/sounds/423288/

## Cortecce dei ciocchi del camino
Texture CC0 (pubblico dominio), in `assets/textures/ciocchi/<specie>/` (dettagli in
`assets/textures/ciocchi/LEGGIMI.md`):
- faggio: ambientCG "Bark 005", https://ambientcg.com/view?id=Bark005 (1K)
- quercia: Poly Haven "Jolcham Oak Bark 01", https://polyhaven.com/a/jolcham_oak_bark_01 (1K)
- betulla: cgbookcase "Birch Bark 01", https://www.cgbookcase.com/textures/birch-bark-01 (1K)
- abete: ambientCG "Bark 014", https://ambientcg.com/view?id=Bark014 (1K)

## Bosco esterno
Tutto CC0 o MIT, dettagli in `assets/nature/LEGGIMI.md` e `assets/nature/alberi/LEGGIMI.md`.
- Strati del terreno, rocce, piante, ceppi, tronchi caduti: Poly Haven (CC0), https://polyhaven.com
- Atlanti di foglie e fili d'erba: ambientCG (CC0 1.0), https://ambientcg.com
- Alberi: generati con EZ-Tree di Dan Greenheck (MIT), https://github.com/dgreenheck/ez-tree
  (`tools/eztree/`); le foglie PNG di EZ-Tree sono MIT (`assets/nature/alberi/_texture_eztree/`).
  Le cortecce sono quelle CC0 dei ciocchi del camino.
- Terreno: Terrain3D di Cory Petkovsek, Roope Palmroos e contributori (MIT),
  https://github.com/TokisanGames/Terrain3D (`addons/terrain_3d/`).
