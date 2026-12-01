# Natura CC0 (bosco d'autunno)

Foto e modelli per il bosco fuori dalla casetta: faggio, quercia, betulla, abete, sentiero e
torrente. Tutto è **CC0** (Poly Haven: tutti gli asset CC0, polyhaven.com/license; ambientCG:
CC0 1.0, ambientcg.com/license), scaricato il 2026-12-01 a 1K per la scheda video integrata.
Come per `assets/textures/`, le foto servono agli stili realistici ("Realistico neutro" e
"Semi-realistico caldo"); per l'esterno lo stile procedurale non si usa.

> **Nel repository ci sono solo le texture impacchettate** (`terreno/_impacchettate/`, quelle che usa
> Terrain3D: colore + altezza, normal + rugosità). Le foto originali delle cartelle `terreno/<strato>/`
> restano solo sul disco (sono in `.gitignore`, ~100 MB, e hanno un `.gdignore` perché Godot non le
> importi). Per rifarle: scaricarle di nuovo dai link qui sotto (1K, PNG) e lanciare
> `python -I tools/bosco/impacchetta_terreno.py`, poi `godot --path . --script res://tools/bosco/genera_bosco.gd`.

## `terreno/` — strati del terreno (Poly Haven, 1K PNG)
Ogni cartella ha colore (`*_diff_1k.png`), altezza (`*_disp_1k.png`), normal **OpenGL**
(`*_nor_gl_1k.png`), rugosità (`*_rough_1k.png`) e in più `*_arm_1k.jpg` (AO, rugosità, metallo).
Alcuni PNG di altezza/rugosità sono a 16 bit e alcuni colori hanno il canale alfa (pieno): per
impacchettarli in Terrain3D vanno bene così.

| Cartella | Cosa è | Foto | Metri per ripetizione | Colore medio (sRGB) |
|---|---|---|---|---|
| `foglie/`   | base del bosco: foglie secche marroni/rame (faggio, quercia) | [dry_decay_leaves](https://polyhaven.com/a/dry_decay_leaves) | 2,0 | 114, 77, 52 |
| `aghi/`     | sotto gli abeti: aghi, rametti e qualche foglia | [forest_leaves_04](https://polyhaven.com/a/forest_leaves_04) | 1,5 | 130, 95, 59 |
| `fango/`    | rive del torrente: fango scuro umido con foglioline | [mud_forest](https://polyhaven.com/a/mud_forest) | 2,35 | 53, 36, 18 |
| `sentiero/` | sentiero di terra battuta con sassi | [forest_ground_04](https://polyhaven.com/a/forest_ground_04) | 3,15 | 106, 90, 68 |
| `erba/`     | radura: erba corta con foglie cadute rossicce | [leafy_grass](https://polyhaven.com/a/leafy_grass) | 2,0 | 151, 132, 89 |
| `roccia/`   | pendii ripidi e sponde: roccia con muschio e licheni | [mossy_rock](https://polyhaven.com/a/mossy_rock) | 3,0 | 109, 107, 87 |
| `ghiaia/`   | letto del torrente: ciottoli di fiume arrotondati | [ganges_river_pebbles](https://polyhaven.com/a/ganges_river_pebbles) | 2,16 | 128, 117, 105 |

## `modelli/` — modelli 3D (Poly Haven, glTF 1K)
Ogni cartella ha `<nome>.gltf`, `<nome>.bin` e `textures/` (colore, normal GL, arm o rugosità, JPG 1K).
Molti file contengono più varianti affiancate (colonna "pezzi"): si possono separare
nell'editor. Misure in metri (larghezza x altezza x profondità dell'intero file). Tutti i materiali
sono a doppia faccia. "MASK" = foglie ritagliate con alpha scissor, "BLEND" = trasparenza vera.

| Cartella | Cosa è | Triangoli | Pezzi | Misure (m) | Alpha |
|---|---|---|---|---|---|
| `rock_moss_set_01/` | 6 massi con muschio (5–16k tri l'uno) | 63 127 | 6 | 8,0 x 1,8 x 6,9 | no |
| `rock_moss_set_02/` | 7 massi con muschio più bassi (~8k tri l'uno) | 57 647 | 7 | 8,3 x 1,4 x 3,4 | no |
| `rock_07/`          | sasso bruno (32 cm) | 14 844 | 1 | 0,17 x 0,14 x 0,32 | no |
| `rock_09/`          | sasso piatto (15 cm) | 12 416 | 1 | 0,07 x 0,03 x 0,15 | no |
| `rock_face_01/`     | parete di roccia stratificata, per sponde alte | 20 174 | 1 | 5,0 x 3,6 x 3,8 | no |
| `rock_face_02/`     | parete di roccia con muschio | 29 566 | 1 | 2,7 x 2,5 x 2,1 | no |
| `fern_02/`          | 4 felci | 6 232 | 4 | 2,0 x 0,43 x 1,7 | MASK |
| `shrub_sorrel_01/`  | acetosella (Oxalis), piantine del sottobosco | 3 319 | 11 | 0,35 x 0,06 x 0,15 | MASK |
| `shrub_03/`         | 4 piantine/rametti giovani (~0,4 m) | 8 287 | 4 | 1,4 x 0,40 x 0,15 | MASK |
| `shrub_02/`         | 4 arbusti del sottobosco (1,2–1,7 m) | 27 254 | 4 | 6,6 x 2,5 x 2,5 | MASK |
| `weed_plant_02/`    | 5 erbacce basse | 11 116 | 5 | 2,1 x 0,08 x 0,29 | MASK |
| `nettle_plant/`     | 6 ortiche (piccole, 6–22 cm) | 31 304 | 6 | 1,1 x 0,22 x 0,10 | MASK |
| `moss_01/`          | 12 ciuffetti di muschio (pochi cm) | 204 | 12 | 0,22 x 0,04 x 0,03 | BLEND |
| `grass_medium_02/`  | 5 ciuffi d'erba (12–43 cm) | 7 842 | 5 | 1,3 x 0,41 x 0,43 | BLEND |
| `dry_branches_medium_01/` | 3 rami secchi a terra (0,8–1,3 m) | 16 803 | 3 | 1,1 x 0,34 x 1,3 | no |
| `tree_stump_01/`    | ceppo con radici | 41 046 | 1 | 1,4 x 0,57 x 1,6 | no |
| `dead_tree_trunk_02/` | tronco caduto (4 m): pesante, usarne 1–2 | 83 128 | 1 | 4,1 x 1,1 x 1,1 | no |

## `foglie/` — atlanti di foglie e fili d'erba (ambientCG, 1K PNG)
Solo le mappe che servono: `*_Color.png`, `*_Opacity.png`, `*_NormalGL.png`, `*_Roughness.png`.
Sono foto (fotogrammetria o "multi-angle"), non procedurali.

| Cartella | Cosa contiene | Fonte |
|---|---|---|
| `LeafSet012/` | quercia, foglie secche color cuoio: 8 foglie, 2 colonne x 4 righe (1024x1024) | [LeafSet012](https://ambientcg.com/view?id=LeafSet012) |
| `LeafSet030/` | quercia a lobi appuntiti, arancio-ruggine-bruno: 16 foglie, 4x4 (1024x1024) | [LeafSet030](https://ambientcg.com/view?id=LeafSet030) |
| `LeafSet028/` | acero piccolo giallo/arancio/rosso/bruno: 16 foglie, 4x4 (1024x512) | [LeafSet028](https://ambientcg.com/view?id=LeafSet028) |
| `LeafSet024/` | faggio **verde** (da ricolorare in rame/giallo): 9 foglie, 3x3 (1024x1024) | [LeafSet024](https://ambientcg.com/view?id=LeafSet024) |
| `Foliage007/` | erba sottile: 9 steli singoli, 3x3 (1024x1024) | [Foliage007](https://ambientcg.com/view?id=Foliage007) |
| `Foliage005/` | 3 lame d'erba orizzontali, 2 verdi e 1 secca (1024x512) | [Foliage005](https://ambientcg.com/view?id=Foliage005) |

Non c'è un atlante di felci fotografato su ambientCG: per le felci si usa `modelli/fern_02/`.
