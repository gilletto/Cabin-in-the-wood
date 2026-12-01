# tools/eztree — generatore degli alberi

Genera in modo headless (Node, senza browser né Godot) i modelli GLB in
`assets/nature/alberi/` usando la libreria **EZ-Tree** di Dan Greenheck
(`@dgreenheck/ez-tree@1.1.0`, licenza MIT, https://github.com/dgreenheck/ez-tree)
e three.js 0.170.0 (MIT).

## Rigenerare

```sh
cd tools/eztree
npm install                     # crea node_modules/ (NON va committato)
npm run genera                  # = node genera_alberi.mjs --out ../../assets/nature/alberi
npm run valida                  # rilegge i GLB e controlla conteggi, bounds, normali, UV
```

Opzioni utili di `genera_alberi.mjs`:

- `--only faggio,abete` rigenera solo alcune specie;
- `--previews <cartella fuori dal progetto>` scrive una silhouette PNG (vista frontale e laterale,
  12.5 px/m, omino blu = 1.8 m, linee ogni 5 m) per controllare la forma;
- `--modules <percorso node_modules>` se le dipendenze sono installate altrove.

L'uscita è deterministica: stesso seed e stesse opzioni = stessi file, byte per byte.

## File

- `genera_alberi.mjs` — parametri delle specie (oggetto `SPECIES`), generazione, ritocchi, export.
- `lib_glb_png.mjs` — scrittore/lettore GLB e PNG minimi, senza dipendenze.
- `valida_glb.mjs` — validazione.
- `.gdignore` — fa ignorare a Godot questa cartella (node_modules contiene immagini).

## Cosa fa oltre a EZ-Tree

EZ-Tree viene importato così com'è; lo script gli fornisce un `document` finto (le texture del
pacchetto non vengono mai caricate) e sostituisce due metodi del prototipo `Tree`:

1. `generateBranch`: ricalcola le UV della corteccia (U attorno al ramo con ripetizioni intere,
   V lungo il ramo in proporzione ai metri, ~1 m per ripetizione; i rami che proseguono lo stesso
   asse ereditano la V) — l'originale alterna V=0/1 a ogni sezione.
2. `generateChildBranches` (solo abete): rami a palchi/verticilli.

Dopo la generazione: svasatura e contrafforti alla base del tronco, prolungamento del tronco
sotto terra (0.5–0.6 m), normali corrette per le card delle foglie, card più piccole in cima
all'abete, inclinazione leggera (quercia 2.5°, betulla 4°), V capovolta per la convenzione glTF.
