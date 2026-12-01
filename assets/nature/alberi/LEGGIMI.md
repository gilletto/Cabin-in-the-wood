# Alberi del bosco (autunno)

Modelli GLB generati con **EZ-Tree** di Dan Greenheck (libreria `@dgreenheck/ez-tree@1.1.0`,
licenza MIT) da uno script Node in `tools/eztree/`, senza Godot e senza browser.

## Cosa c'è

| Cartella | Specie | Adulti | Giovani |
|---|---|---|---|
| `faggio/` | faggio (Fagus sylvatica): tronco dritto e liscio, primi rami a ~7 m, chioma a cupola | `faggio_1..3` (18.9–21.5 m) | `faggio_giovane_1..2` (4.4–5.6 m) |
| `quercia/` | quercia (Quercus robur/petraea): tronco grosso, rami storti, chioma larga e irregolare | `quercia_1..3` (14.7–18.4 m) | `quercia_giovane_1..2` (3.5–4.4 m) |
| `betulla/` | betulla (Betula pendula): sottile, leggermente inclinata, chioma ovale e leggera | `betulla_1..3` (14.2–17.7 m) | `betulla_giovane_1..2` (3.7–5.3 m) |
| `abete/` | abete rosso (Picea abies): dritto, conico, rami a palchi fin quasi a terra | `abete_1..3` (19.8–24.2 m) | — |

Ogni GLB ha **una mesh con due superfici**: la 0 con materiale `corteccia`, la 1 con materiale
`foglie`. I materiali dentro il GLB sono solo colori segnaposto, senza texture: in Godot vanno
sostituiti (Importa → Materiali → "Usa esterno", oppure `surface_set_material` / material override
per superficie, o direttamente nella MultiMesh).

- **Unità**: metri, base del tronco nell'origine, +Y in alto.
- **Il tronco continua sotto terra** di 0.5–0.6 m (y negativa), così sui terreni in pendenza non
  si vede la base staccata. Alla base c'è una leggera svasatura con contrafforti.
- **UV corteccia**: U gira attorno al ramo (da 0 a un numero intero di ripetizioni), V scorre lungo
  il ramo, circa 1 m di corteccia per ripetizione → serve una texture **tileabile** con
  ripetizione attiva. Le venature verticali della foto devono andare lungo V.
- **UV foglie**: ogni card (quadrato, due card incrociate per rametto) ha UV complete 0..1, con il
  gambo in basso (v = 1). Vanno con una texture di rametto con alfa (alpha scissor ~0.5),
  materiale a doppia faccia.
- **Triangoli**: corteccia 8.7k–11.4k e foglie 3.4k–6k per albero adulto; giovani 2.5k–3.2k + 1.9k–2.2k.
  Dati precisi in `alberi.json`.

`alberi.json` contiene, per ogni file: altezza, raggio della chioma (95° percentile e massimo),
centro chioma, quota di inizio chioma, raggio del tronco a 0.3 m e a 1.3 m (diametro a petto
d'uomo), inclinazione, bounds, triangoli, seed e **tutte le opzioni** EZ-Tree usate. Torna utile
per le collisioni (capsula del tronco) e per distanziare gli alberi in modo naturale.

## Texture

In `_texture_eztree/` ci sono le 4 texture di foglie di EZ-Tree (ash, aspen, oak, pine; MIT) e la
nota sulle cortecce CC0 (ambientCG, Poly Haven). Le foglie di EZ-Tree sono verdi: per l'autunno
vanno tinte o sostituite con quelle in `assets/nature/foglie/`.

## Licenza

- Il codice di EZ-Tree è MIT (© 2024 Daniel Greenheck, testo in `_texture_eztree/LICENSE_EZ-Tree_MIT.txt`).
  La geometria generata è prodotta dal nostro script con quella libreria: si può usare liberamente
  nel gioco, anche commerciale; conserviamo comunque l'avviso MIT.
- Le PNG delle foglie vengono dal repository di EZ-Tree e ricadono sotto la stessa licenza MIT.
- Lo script `tools/eztree/genera_alberi.mjs` è nostro (contiene un pezzo adattato da EZ-Tree,
  `generateChildBranches`, sotto MIT).

## Rigenerare

Serve Node (v22) con npm:

```sh
cd tools/eztree
npm install
npm run genera     # riscrive questi GLB e alberi.json
npm run valida     # controlla i GLB
```

Per cambiare forma, numero o dimensioni modifica l'oggetto `SPECIES` in `genera_alberi.mjs`
(seed, scala delle varianti, opzioni EZ-Tree). Per vedere il risultato senza aprire Godot:
`node genera_alberi.mjs --out ../../assets/nature/alberi --previews <cartella fuori dal progetto>`
scrive una silhouette PNG per albero. La cartella `tools/eztree/node_modules` non va copiata né
committata.
