# Texture CC0

Il gioco funziona anche senza texture: legno del pezzo, tavolo, pavimento, pareti e pietre
sono generati dagli shader. Le foto di queste cartelle **non si applicano da sole**: le usano
gli stili grafici (F6, `scripts/level/look_presets.gd`), e solo nei due stili realistici
("Realistico neutro" e "Semi-realistico caldo"). Lo stile "Attuale" e lo "Stilizzato" restano
tutti procedurali.

## Cartelle usate
| Cartella | Dove va | Foto (Poly Haven) |
|---|---|---|
| `tavolo/`     | piano e gambe del banco, mensole, cornici, sedia, tavolino | `wood_table_worn` 2K (AO/rugosità importata a 1K) |
| `pavimento/`  | pavimento, soffitto, parete dietro il banco, porta         | `wood_floor_worn` 1K |
| `tronchi/`    | tronchi delle pareti, travi del soffitto e del camino      | `rough_wood` 1K |
| `pietra/`     | pietre e mattoni del camino                                | `rock_surface` 1K |
| `corteccia/`  | corteccia sotto il pezzo grezzo (solo la superficie esterna) | `bark_brown_02` 2K, importata a 1K |

Le foto non sostituiscono gli shader: fanno da colore, rugosità e rilievo, e sopra restano le
fughe tra le assi, il profilo dei tronchi, la malta e la fuliggine procedurali. Nello stile caldo
la tinta della foto viene avvicinata a metà strada a quella procedurale di ogni superficie (senza
cambiarne la luminosità) e il rilievo è più morbido. Alcune correzioni sono scelte a mano in
`look_presets.gd`: `TINT_OVERRIDE` e `MIX_OVERRIDE` (tinta e quanto copre la foto, per stile e
cartella), `BARK_DESAT` / `BARK_TINT` (toglie il verde del muschio dalla corteccia) e `CHINK`
(colore della malta tra i tronchi). In qualità Bassa si usa solo il colore delle foto.
I ciocchi del camino hanno una corteccia fotografica per specie (cartella `ciocchi/`, vedi il suo LEGGIMI), sempre negli stili 1 e 2. Il legno intagliato dentro resta sempre procedurale (venatura volumetrica):
una foto non funzionerebbe sulle superfici scolpite.

## Per cambiare una foto
1. Scarica la texture in **JPG**, 1K (2K al massimo per tavolo e corteccia: sulla scheda video
   integrata 4K non serve). Poly Haven: pulsante Download, scegli la risoluzione e JPG;
   ambientCG: "1K-JPG" o "2K-JPG".
2. Metti i file nella cartella giusta al posto di quelli di adesso. Servono il colore
   (`*_diff_*` o `*_Color*`), la normal map **OpenGL** (`*_nor_gl_*` o `*_NormalGL*`, non quella "DX")
   e, se c'è, `*_arm_*` (AO, rugosità, metallo nei canali rosso, verde, blu).
3. Apri il progetto nell'editor (importa le immagini; per la normal map imposta "Normal Map: Enable").
4. Se la foto nuova ha un colore medio diverso, aggiorna `TEX_AVG` in `look_presets.gd`
   (serve allo stile caldo) e, se serve, la scala `TILE` (metri per ripetizione).
   Per il pavimento conta anche quante assi ha la foto in una ripetizione e dove cade la
   prima fuga (`FLOOR_BOARDS`, `FLOOR_BOARD_PHASE`): così ogni asse usa una sola asse della foto
   (la parte centrale, l'84%). I tronchi delle pareti usano `LOG_TILE`.
   Per non sprecare memoria della scheda video la corteccia (e l'AO/rugosità del tavolo) è
   importata a 1024 px: nel file `.import` c'è `process/size_limit=1024`.
   Se la foto nuova dei tronchi ha la venatura in orizzontale, togli `detail_grain_v` per le travi.

Ricordati di aggiornare `CREDITS.md`.

## Altre consigliate (tutte CC0)
- Tavolo: Poly Haven `wood_table_001`, `fine_grained_wood`
- Pavimento: Poly Haven `dark_wooden_planks`
- Pareti: Poly Haven `beam_wall_01`, `brown_planks_04`
- Corteccia: Poly Haven `pine_bark`; ambientCG `Bark014` (abete), `Bark012` (quercia)

Pagine: `https://polyhaven.com/a/<nome>` e `https://ambientcg.com/view?id=<nome>`.
