# Suoni del bosco (taglio degli alberi e ambiente)

Registrazioni vere scaricate da [Freesound](https://freesound.org).
**Tutte sono CC0 (pubblico dominio)**: si possono usare, modificare e vendere senza
chiedere niente e senza obbligo di citare l'autore. La licenza ("Creative Commons 0") è
stata controllata sulla pagina di ciascun suono l'1/12/2026. Gli autori sono citati lo
stesso, per cortesia, qui e in `CREDITS.md`.

Come per il camino, i file di partenza sono le anteprime pubbliche ad alta qualità di
Freesound (OGG Vorbis ~192 kbps): l'originale a piena qualità (WAV/FLAC) richiede un
account. Se un suono ti piace e vuoi rifarlo meglio, accedi a Freesound e scarica
l'originale dalla stessa pagina.

Per ora nessuno script del gioco li carica: i nomi seguono la stessa regola del camino
(il prefisso decide il ruolo, il numero è la variante), così un futuro `bosco_audio.gd`
può caricarli tutti per prefisso.

| Prefisso | Quando suona |
|---|---|
| `ascia_colpo_` | colpo d'ascia pieno nel tronco |
| `ascia_colpo_leggero_` | colpo debole o di striscio (6 dB più piano dei colpi pieni, apposta) |
| `ascia_fruscio_` | l'ascia che fende l'aria (4 file, preparati con i suoni del banco: vedi `assets/audio/legno/LEGGIMI.md`) |
| `albero_scricchiolio_` | l'albero sta per cadere: il legno geme e la cerniera si strappa |
| `albero_caduta_` | l'albero cade: rami che fischiano/frusciano e schianto a terra |
| `albero_tonfo_` | tonfo secco di un tronco pesante sul terreno (rimbalzo, rotolata) |
| `foglie_fruscio_` | fruscio di rami e foglie (chioma che si assesta, cespugli) |
| `bosco_ambiente_` | letto in loop: bosco calmo, uccelli lontani, vento leggero |
| `torrente_` | letto in loop: ruscello |

## I file

Formato: WAV PCM 16 bit, 44,1 kHz; mono tutti tranne `bosco_ambiente_01` (stereo, è un
letto non posizionato). Godot li importa compressi QOA. Le durate sono in secondi; il
"tratto" è la parte dell'originale usata.

### Colpi d'ascia

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `ascia_colpo_01.wav` | 0.70 s | [706978](https://freesound.org/people/JesterWhoo/sounds/706978/) di JesterWhoo, 4.456–5.156 s | mono, colpo a 4.466 s, passa-alto 50 Hz, decadimento dopo 100 ms (tau 160 ms) per abbassare il fondo (uccelli, vento), dissolvenze 5/80 ms, picco -3 dBFS |
| `ascia_colpo_02.wav` | 0.70 s | [706978](https://freesound.org/people/JesterWhoo/sounds/706978/) di JesterWhoo, 9.174–9.874 s | come sopra, colpo a 9.184 s |
| `ascia_colpo_03.wav` | 0.70 s | [706978](https://freesound.org/people/JesterWhoo/sounds/706978/) di JesterWhoo, 14.055–14.755 s | come sopra, colpo a 14.065 s |
| `ascia_colpo_04.wav` | 0.70 s | [708273](https://freesound.org/people/MioMeg/sounds/708273/) di MioMeg, 1.605–2.305 s | come sopra, colpo a 1.615 s |
| `ascia_colpo_05.wav` | 0.70 s | [708273](https://freesound.org/people/MioMeg/sounds/708273/) di MioMeg, 10.05–10.75 s | come sopra, colpo a 10.060 s |
| `ascia_colpo_06.wav` | 0.60 s | [753925](https://freesound.org/people/xkeril/sounds/753925/) di xkeril, 5.863–6.463 s | mono, colpo a 5.873 s, passa-alto 50 Hz, decadimento dopo 80 ms (tau 140 ms), dissolvenze 5/80 ms, picco -3 dBFS |
| `ascia_colpo_leggero_01.wav` | 0.60 s | [708203](https://freesound.org/people/Kate_is_yellow/sounds/708203/) di Kate_is_yellow, 1.977–2.577 s | mono, colpo a 1.987 s, passa-alto 60 Hz, decadimento dopo 60 ms (tau 120 ms), dissolvenze 5/80 ms, picco -9 dBFS |
| `ascia_colpo_leggero_02.wav` | 0.60 s | [708203](https://freesound.org/people/Kate_is_yellow/sounds/708203/) di Kate_is_yellow, 3.571–4.171 s | come sopra, colpo a 3.581 s |

### L'albero che cade

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `albero_scricchiolio_01.wav` | 3.00 s | [140047](https://freesound.org/people/felix.blume/sounds/140047/) di felix.blume, 9.25–12.25 s | mono, passa-alto 35 Hz, dissolvenze 30/600 ms, picco -3 dBFS. Gemito profondo del tronco (sotto i 350 Hz) |
| `albero_scricchiolio_02.wav` | 3.00 s | [869103](https://freesound.org/people/ozymandias37/sounds/869103/) di ozymandias37, 2.45–5.45 s | mono, passa-alto 60 Hz, passa-basso 12 kHz (tolto un fischio acuto del telefono), dissolvenze 10/400 ms, picco -3 dBFS. Schiocchi secchi in serie: fibre che si strappano |
| `albero_scricchiolio_03.wav` | 2.85 s | [670300](https://freesound.org/people/bruno.auzet/sounds/670300/) di bruno.auzet, 0–2.85 s | mono, passa-alto 50 Hz, dissolvenze 10/400 ms, picco -3 dBFS. Crepitio del tronco che comincia a piegarsi |
| `albero_caduta_01.wav` | 6.00 s | [670300](https://freesound.org/people/bruno.auzet/sounds/670300/) di bruno.auzet, 2.6–8.6 s | mono, passa-alto 30 Hz, dissolvenze 20/1200 ms, picco -2 dBFS. Fruscio della chioma, schianto a ~3.3 s; tagliate fuori le voci ("bravo") dopo i 10 s |
| `albero_caduta_02.wav` | 5.20 s | [869103](https://freesound.org/people/ozymandias37/sounds/869103/) di ozymandias37, 5.5–10.7 s | mono, passa-alto 30 Hz, passa-basso 12 kHz, dissolvenze 50/1200 ms, picco -2 dBFS. Pino secco: scrocchi e schianto a ~1.4 s |
| `albero_caduta_03.wav` | 6.00 s | [515313](https://freesound.org/people/matt_beer/sounds/515313/) di matt_beer, 1.2–7.2 s | mono, passa-alto 60 Hz (vento sul microfono), dissolvenze 20/1200 ms, picco -2 dBFS. Schiocco, fruscio e tonfo smorzato a ~2.4 s |
| `albero_tonfo_01.wav` | 1.26 s | [550918](https://freesound.org/people/Profispiesser/sounds/550918/) di Profispiesser, 0.744–2.0 s | mono, passa-alto 30 Hz, dissolvenze 5/300 ms, picco -2 dBFS |
| `albero_tonfo_02.wav` | 1.09 s | [584891](https://freesound.org/people/KrystianPawlowski/sounds/584891/) di KrystianPawlowski, 3.911–5.0 s | mono, passa-alto 30 Hz, dissolvenze 5/300 ms, picco -2 dBFS |
| `foglie_fruscio_01.wav` | 3.20 s | [445788](https://freesound.org/people/DDT197/sounds/445788/) di DDT197, 5.6–8.8 s | mono, passa-alto 80 Hz, dissolvenze 150/600 ms, picco -3 dBFS |

### Letti in loop

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `bosco_ambiente_01.wav` | 50.00 s | [627064](https://freesound.org/people/KaleidacousticsAudio/sounds/627064/) di KaleidacousticsAudio, 110–162 s | stereo (registrazione binaurale), passa-alto 150 Hz (rombo del vento sui microfoni), anello con dissolvenza incrociata di 2 s, picco -6 dBFS (circa -27 LUFS) |
| `torrente_01.wav` | 29.00 s | [734931](https://freesound.org/people/Vrymaa/sounds/734931/) di Vrymaa, 0.5–31.5 s | mono, passa-alto 60 Hz, anello con dissolvenza incrociata di 2 s, picco -6 dBFS (circa -28 LUFS) |

Licenza di tutte le sorgenti: [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

## Le registrazioni originali

In `originali/` ci sono le anteprime scaricate, intere e non toccate, con il numero
Freesound nel nome (Godot non le importa: c'è un file `.gdignore`). Servono per
ritagliare di nuovo un suono in Audacity. Ci sono anche alcune registrazioni scaricate
come alternative e non usate (tutte CC0, controllate allo stesso modo).

| Numero | Titolo | Autore | Durata | Usato in | Pagina |
|---|---|---|---|---|---|
| 706978 | Chopping a tree trunk with an Axe. OWI.wav | JesterWhoo | 16.0 s | `ascia_colpo_01-03` | https://freesound.org/people/JesterWhoo/sounds/706978/ |
| 708273 | Hitting tree stump with Axe | MioMeg | 11.5 s | `ascia_colpo_04-05` | https://freesound.org/people/MioMeg/sounds/708273/ |
| 753925 | Axe chopping wood | xkeril | 12.9 s | `ascia_colpo_06` | https://freesound.org/people/xkeril/sounds/753925/ |
| 708203 | Hitting Axe into Tree: Outside tree, large tree, birds chirping in the background, slow swings… | Kate_is_yellow | 4.8 s | `ascia_colpo_leggero_01-02` | https://freesound.org/people/Kate_is_yellow/sounds/708203/ |
| 140047 | A tree is creaking in the patagonian forest of Argentina in a deep creaky sound. | felix.blume | 272.0 s | `albero_scricchiolio_01` | https://freesound.org/people/felix.blume/sounds/140047/ |
| 869103 | Tall dead tree splintering then falling to ground with crashing Impact | ozymandias37 | 10.7 s | `albero_scricchiolio_02`, `albero_caduta_02` | https://freesound.org/people/ozymandias37/sounds/869103/ |
| 670300 | tree cut down.wav | bruno.auzet | 13.7 s | `albero_scricchiolio_03`, `albero_caduta_01` | https://freesound.org/people/bruno.auzet/sounds/670300/ |
| 515313 | timber tree falling 1 | matt_beer | 9.5 s | `albero_caduta_03` | https://freesound.org/people/matt_beer/sounds/515313/ |
| 550918 | FXSaSc Wood Tree Trunk Impact Ground Forest 5 Variants | Profispiesser | 17.9 s | `albero_tonfo_01` | https://freesound.org/people/Profispiesser/sounds/550918/ |
| 584891 | big log on dirt throwing.wav | KrystianPawlowski | 14.8 s | `albero_tonfo_02` | https://freesound.org/people/KrystianPawlowski/sounds/584891/ |
| 445788 | Rustling foliage.WAV | DDT197 | 19.4 s | `foglie_fruscio_01` | https://freesound.org/people/DDT197/sounds/445788/ |
| 627064 | Ambiance_Forest (Birds, wind).wav | KaleidacousticsAudio | 220.1 s | `bosco_ambiente_01` | https://freesound.org/people/KaleidacousticsAudio/sounds/627064/ |
| 734931 | River - Light stream, daytime | Vrymaa | 32.1 s | `torrente_01` | https://freesound.org/people/Vrymaa/sounds/734931/ |
| 401730 | Felling a tree with an axe | tomattka | 15.8 s | — (colpi fitti e rimbombanti, alcuni saturati) | https://freesound.org/people/tomattka/sounds/401730/ |
| 410768 | axe chopping (in the forest) | Selector | 191.0 s | — (tanti colpi, vicini e lontani: buona riserva) | https://freesound.org/people/Selector/sounds/410768/ |
| 354104 | splitting an old tree trunk, close up, one single crack, H6.wav | Bini_trns | 5.5 s | — (un solo schiocco a 2.4 s) | https://freesound.org/people/Bini_trns/sounds/354104/ |
| 139952 | A Tree Falling Down.wav | ecfike | 4.5 s | — (saturato nell'originale) | https://freesound.org/people/ecfike/sounds/139952/ |
| 515312 | timber tree falling 2 | matt_beer | 6.1 s | — | https://freesound.org/people/matt_beer/sounds/515312/ |
| 150203 | falling gumtree.wav | ianoboe | 30.6 s | — (caduta a 22–27 s) | https://freesound.org/people/ianoboe/sounds/150203/ |
| 635053 | Rustling Foliage in Forest | sillygrizzlies | 7.1 s | — | https://freesound.org/people/sillygrizzlies/sounds/635053/ |
| 570492 | Ambiance_Natural_Forest_Birds_Wind_Loop_Stereo.wav | Nox_Sound | 29.9 s | — (già in loop, molto vento) | https://freesound.org/people/Nox_Sound/sounds/570492/ |
| 405140 | Autumn leaves falling on forest floor, moderate wind (loopable) | Mjeno | 19.5 s | — (foglie che cadono, si ripete già da solo) | https://freesound.org/people/Mjeno/sounds/405140/ |
| 853672 | The sound of a babbling brook | hoshisato | 31.5 s | — (più gorgogliante, ma molto rombo) | https://freesound.org/people/hoshisato/sounds/853672/ |
| 394304 | Bubble, murmur of small stream in Sweden, Spring (01) | dankri2 | 17.4 s | — | https://freesound.org/people/dankri2/sounds/394304/ |

## Come modificarli con Audacity

Come per il camino (vedi `assets/audio/fire/LEGGIMI.md`): apri il `.wav` (o l'originale
in `originali/`), modifica, **File → Esporta audio** con lo stesso nome, WAV 16 bit
44100 Hz, mono per i suoni brevi. Per aggiungere una variante basta un nuovo numero
(`ascia_colpo_07.wav`).

- **Volume**: colpi, scricchiolii e fruscio a picco -3 dBFS; cadute e tonfi a -2 dBFS;
  i colpi leggeri a -9 dBFS apposta (sono più deboli). I due letti sono a picco -6 dBFS:
  il volume percepito (circa -27/-28 LUFS) è deciso dal picco, per non schiacciare gli
  uccelli e gli spruzzi con un limitatore. Il mix generale va fatto nel codice.
- **Loop senza clic**: i due letti sono già chiusi ad anello (2 s di dissolvenza
  incrociata). Nel `.import` va attivato il loop (`edit/loop_mode=2`) o lo fa il codice.

## Come sono stati preparati (rifarli da capo)

In `strumenti/` c'è lo script che li ha creati dagli originali (`build.py`; serve numpy
e ffmpeg): `python -I build.py ../originali ..` . `manifest.json` elenca, per ogni file,
sorgente, tratto, modifiche, picco e LUFS. Riassunto:

- **colpi d'ascia**: l'inizio del colpo trovato in automatico vicino al punto scelto,
  10 ms prima del colpo, finestra di 0,6–0,7 s con la coda naturale; poi una discesa
  esponenziale che abbassa il fondo (uccelli, vento) dopo i primi 60–100 ms; scartati i
  colpi saturati e quelli con un secondo colpo nella coda;
- **scricchiolii, cadute, tonfi, fruscio**: tratti scelti guardando lo spettrogramma,
  solo filtri (passa-alto contro il rombo del vento, passa-basso a 12 kHz dove c'era un
  fischio del registratore) e dissolvenze;
- **letti**: tratto più calmo e senza eventi (niente voci, aerei o colpi), chiuso ad
  anello con dissolvenza incrociata a potenza costante.

Nessuna registrazione è stata ascoltata da chi li ha preparati (sono stati scelti e
controllati con misure e spettrogrammi: picco, saturazione, colpi nella coda, giunzione
dei loop): **vale la pena ascoltarli** e sostituire quelli che non convincono.
