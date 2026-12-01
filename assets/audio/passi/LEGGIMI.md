# Passi

Registrazioni vere di passi scaricate da [Freesound](https://freesound.org), al posto dei
passi generati via codice. **Tutte sono CC0 (pubblico dominio)**: si possono usare,
modificare e vendere senza chiedere niente e senza obbligo di citare l'autore. La licenza
è stata controllata due volte sulla pagina di ciascun suono l'1/12/2026. Gli autori sono
citati lo stesso, per cortesia, qui e in `CREDITS.md`. Le anteprime intere sono in
`originali/` (escluse da git, ignorate da Godot).

## Come li usa il gioco

`scripts/level/player.gd` carica tutti i file della cartella per prefisso e a ogni passo
guarda su cosa poggiano i piedi:

| Dove | Prefisso |
|---|---|
| pavimento della casetta, portico, gradino, ceppi e tronchi | `passo_legno_` (ogni tanto anche `asse_scricchiolio_`, solo qui) |
| terreno con texture foglie | `passo_foglie_` |
| terreno con texture erba | `passo_erba_` |
| terreno con texture sentiero o aghi | `passo_terra_` |
| terreno con texture fango | `passo_fango_` |
| terreno con texture ghiaia | `passo_ghiaia_` |
| terreno con texture roccia, massi e pietre del guado | `passo_roccia_` |
| dentro il torrente (a meno di 0,5 m dal centro dell'acqua) | `passo_acqua_` |

Fuori conta la texture del terreno sotto il giocatore (Terrain3D: quella di base, o quella
sovrapposta dove domina). Se una superficie non ha file si usa la più simile (alla fine
`passo_legno_`). Variante a caso, mai la stessa due volte di fila, tono e volume variati di
poco; correndo i passi sono più forti. Il volume di ogni superficie è in `STEP_DB` di
`player.gd` (pareggiato a misura sul volume dei vecchi passi: le foglie restano un filo più
forti, l'erba più piana).

**Nessuno li ha ascoltati**: scelti e controllati solo con misure. I dubbi sono elencati in
ogni sezione; i primi da ascoltare sono l'acqua, l'erba e i passi di legno 04-06.

## Come rifarli

Negli `strumenti/` ci sono gli script (servono numpy e ffmpeg), ognuno col suo
`manifest_*.json`:

- `python -I build_passi_legno.py ../originali ..`
- `python -I build_passi_esterno_morbidi.py ../originali ..` (foglie, erba, terra)
- `python -I build_passi_esterno_duri.py ../originali ..` (ghiaia, fango, roccia, acqua)

## Passi sul pavimento di legno e assi che scricchiolano

| Prefisso | Quando suona |
|---|---|
| `passo_legno_` | un passo del giocatore sul tavolato della casetta (e sul portico o sul gradino di legno) |
| `asse_scricchiolio_` | ogni tanto, insieme a un passo: un'asse del pavimento che scricchiola sotto il peso |

Tutte le clip sono mono, WAV 16 bit, 44,1 kHz.

- **Passi.** Partono 5 ms prima dell'attacco, perché il gioco li suona nel momento esatto del passo. Hanno il picco a -3 dBFS; poi le varianti più forti sono state abbassate perché il volume percepito stia entro 2 dB: tutte tra -30 e -28 LUFS. Il volume è misurato con 0,5 s di silenzio intorno, perché le clip sono più corte del blocco di 400 ms della norma.
- **Scricchiolii.** Hanno il picco a -6 dBFS e anche loro sono uniformati entro 2 dB (tra -22,5 e -20,5 LUFS).

Le clip sono costruite da `strumenti/build_passi_legno.py` (`python -I build_passi_legno.py ../originali ..`), che scrive anche `strumenti/manifest_passi_legno.json`.

### Passi

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `passo_legno_01.wav` | 0.42 s | [485421](https://freesound.org/people/IENBA/sounds/485421/) di IENBA, 7.196–7.616 s | mono, attacco a 7.201 s, passa-alto 60 Hz, decadimento da 100 ms dopo il picco (tau 90 ms), dissolvenze 3/60 ms, picco -3 dBFS poi -0.9 dB |
| `passo_legno_02.wav` | 0.42 s | [485421](https://freesound.org/people/IENBA/sounds/485421/) di IENBA, 12.500–12.920 s | come sopra; qui il passo comincia col colpo di tallone e la pianta arriva 100 ms dopo |
| `passo_legno_03.wav` | 0.42 s | [485421](https://freesound.org/people/IENBA/sounds/485421/) di IENBA, 16.359–16.779 s | come sopra |
| `passo_legno_04.wav` | 0.40 s | [614291](https://freesound.org/people/jb_stems/sounds/614291/) di jb_stems, 5.707–6.107 s | mono, attacco a 5.712 s, passa-alto 60 Hz, bassi -6 dB sotto 150 Hz (mensola fino a 320 Hz: l'originale rimbomba molto più degli altri), decadimento da 120 ms dopo il picco (tau 80 ms), dissolvenze 3/60 ms, picco -3 dBFS poi -3.3 dB |
| `passo_legno_05.wav` | 0.40 s | [614291](https://freesound.org/people/jb_stems/sounds/614291/) di jb_stems, 12.193–12.593 s | come sopra, poi -2.5 dB |
| `passo_legno_06.wav` | 0.40 s | [614291](https://freesound.org/people/jb_stems/sounds/614291/) di jb_stems, 26.890–27.290 s | come sopra, poi -2.0 dB |
| `passo_legno_07.wav` | 0.40 s | [543685](https://freesound.org/people/Nox_Sound/sounds/543685/) di Nox_Sound, 7.846–8.246 s (stivali) | mono, attacco a 7.851 s, passa-alto 70 Hz (tolto un rombo sotto i 60 Hz nella coda), decadimento da 100 ms dopo il picco (tau 80 ms), dissolvenze 3/60 ms, picco -3 dBFS |
| `passo_legno_08.wav` | 0.40 s | [543685](https://freesound.org/people/Nox_Sound/sounds/543685/) di Nox_Sound, 11.256–11.656 s (scarpe da città) | come sopra, poi -1.8 dB |
| `passo_legno_09.wav` | 0.40 s | [543685](https://freesound.org/people/Nox_Sound/sounds/543685/) di Nox_Sound, 23.047–23.447 s (scarponi da montagna) | come sopra, poi -1.4 dB |
| `passo_legno_10.wav` | 0.30 s | [521589](https://freesound.org/people/Fission9/sounds/521589/) di Fission9, 0.927–1.227 s | mono, attacco a 0.932 s, passa-alto 60 Hz, decadimento da 80 ms dopo il picco (tau 70 ms), dissolvenze 3/60 ms, picco -3 dBFS poi -2.2 dB. È uno scarpone su un'asse cava: va bene anche per il portico |

### Assi che scricchiolano

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `asse_scricchiolio_01.wav` | 0.47 s | [822745](https://freesound.org/people/Nox_Sound/sounds/822745/) di Nox_Sound, 2.173–2.640 s | mono (da stereo 96 kHz), passa-alto 80 Hz, dissolvenze 10/60 ms, picco -6 dBFS. Scatti fitti con un gemito basso; finisce prima dello scricchiolio successivo |
| `asse_scricchiolio_02.wav` | 0.74 s | [822745](https://freesound.org/people/Nox_Sound/sounds/822745/) di Nox_Sound, 9.650–10.385 s | mono (da stereo 96 kHz), passa-alto 80 Hz, dissolvenze 10/80 ms, picco -6 dBFS. Serie di scatti del legno che slitta |
| `asse_scricchiolio_03.wav` | 0.63 s | [802577](https://freesound.org/people/qubodup/sounds/802577/) di qubodup, tutto | mono, passa-alto 80 Hz, dissolvenza in entrata di 20 ms (l'originale comincia già a pieno volume) e in uscita di 100 ms, picco -6 dBFS poi -0.6 dB. Cigolio tonale e lungo |
| `asse_scricchiolio_04.wav` | 0.85 s | [506665](https://freesound.org/people/Rudmer_Rotteveel/sounds/506665/) di Rudmer_Rotteveel, 0.046–0.900 s | mono, passa-alto 80 Hz, dissolvenze 5/150 ms, picco -6 dBFS. Un solo scricchiolio con la coda che si spegne |
| `asse_scricchiolio_05.wav` | 0.77 s | [646696](https://freesound.org/people/SoundDesignForYou/sounds/646696/) di SoundDesignForYou, 0.085–0.850 s | mono, passa-alto 80 Hz, dissolvenze 5/80 ms, picco -6 dBFS. Scatti secchi e regolari |

Gli scricchiolii partono 6 ms prima del primo millisecondo sopra il picco -30 dB, tranne la 03, che parte dall'inizio del file.

Licenza di tutte le sorgenti: [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). L'ho controllata sulla pagina di ciascun suono l'1/12/2026 e poi ricontrollata nella verifica.

### Le registrazioni originali (in `originali/`)

| Numero | Titolo | Autore | Durata | Usato in | Pagina |
|---|---|---|---|---|---|
| 485421 | Footsteps on wood floor | IENBA | 18.0 s | `passo_legno_01-03` | https://freesound.org/people/IENBA/sounds/485421/ |
| 614291 | Boot Footsteps on wooden surface | jb_stems | 57.5 s | `passo_legno_04-06` | https://freesound.org/people/jb_stems/sounds/614291/ |
| 543685 | Footsteps_Wood_Walk_Mono.wav | Nox_Sound | 24.5 s | `passo_legno_07-09` | https://freesound.org/people/Nox_Sound/sounds/543685/ |
| 521589 | Hiking Boot Footsteps on Wooden Planks | Fission9 | 2.5 s | `passo_legno_10` | https://freesound.org/people/Fission9/sounds/521589/ |
| 822745 | Foley_Creak_Wood_Floor_Sequence_Stereo | Nox_Sound | 20.7 s | `asse_scricchiolio_01-02` | https://freesound.org/people/Nox_Sound/sounds/822745/ |
| 802577 | Creaking Floorboards 05 | qubodup | 0.63 s | `asse_scricchiolio_03` | https://freesound.org/people/qubodup/sounds/802577/ |
| 506665 | Wood Creak Single V10 | Rudmer_Rotteveel | 1.2 s | `asse_scricchiolio_04` | https://freesound.org/people/Rudmer_Rotteveel/sounds/506665/ |
| 646696 | Creaking Wooden Floor [8] | SoundDesignForYou | 1.0 s | `asse_scricchiolio_05` | https://freesound.org/people/SoundDesignForYou/sounds/646696/ |
| 459970 | Footsteps on hollow wood | florianreichelt | 27.0 s | riserva (passi su legno cavo, per il portico) | https://freesound.org/people/florianreichelt/sounds/459970/ |
| 802579 | Creaking Floorboards 07 | qubodup | 0.88 s | riserva (altro cigolio tonale) | https://freesound.org/people/qubodup/sounds/802579/ |

### Note

Nessuno le ha ascoltate: le scelte vengono solo da misure (inviluppo, bande, attacchi, centroide, picco, LUFS, correlazione tra varianti). Conviene ascoltare per prime:

1. **passo_legno_04-05.** Anche dopo la mensola sui bassi sono i passi più cupi (centroide di circa 170 Hz, contro 240-420 Hz degli altri). Se stonano accanto agli altri, abbassa ancora i bassi (`JB_SHELF` nello script) o togli queste varianti.
2. **passo_legno_02.** È l'unico passo col colpo pieno 100 ms dopo l'inizio (prima c'è il tallone).
3. **asse_scricchiolio_03.** È un cigolio acuto e tonale: potrebbe sembrare una porta o un mobile.
4. **asse_scricchiolio_01, 02 e 05.** Sono gemiti bassi (120-200 Hz) e sulle casse di un portatile potrebbero sentirsi poco.

I nuovi passi sono più piani di quelli sintetici: forse conviene alzare di 2-4 dB il volume dei passi nel gioco.

## Passi all'aperto: foglie, erba, terra

Un passo per file, isolato da registrazioni vere di camminate (scarpe o scarponi, passo normale). Ogni clip parte 6 ms prima dell'attacco, perché il gioco la suona nel momento esatto del passo, e finisce prima del passo successivo con una dissolvenza a coseno. Tutte le clip sono mono (media dei due canali), con la componente continua tolta e un passa-alto a 70 Hz (120 Hz per IlMotografo). Ogni clip è stata portata a un picco di -3 dBFS. Poi, dentro ogni prefisso, le clip più forti sono state abbassate fino a stare entro 1,5 dB dalla più piano. Nulla è stato alzato, quindi nessun picco supera -3 dBFS.

I LUFS sono misurati con ffmpeg (ebur128) sulla clip ripetuta 10 volte di fila. Un passo dura meno del blocco di misura di 400 ms: da solo verrebbe letto come -70. I prefissi hanno volutamente livelli diversi: foglie ≈ -22 LUFS, terra ≈ -27, erba ≈ -28. Il bilanciamento fra le superfici lo fa il codice (`STEP_DB` in `player.gd`). Le terre sono circa 5 dB più piano delle foglie.

| Prefisso | Quando suona |
|---|---|
| `passo_foglie_` | passo su foglie secche autunnali: scricchiolio croccante (0,3–0,6 s) |
| `passo_erba_` | passo sull'erba: fruscio morbido con un piccolo tonfo (0,29–0,44 s) |
| `passo_terra_` | passo su terra battuta o sentiero: appoggio asciutto e un po' granuloso (0,25–0,45 s) |

### Foglie secche

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `passo_foglie_01.wav` | 0.58 s | [423377](https://freesound.org/people/troycavas/sounds/423377/) di troycavas, 5.571–6.151 s | mono, passa-alto 70 Hz, inizio 6 ms prima dell'attacco, dissolvenze 3/120 ms, picco -3 dBFS (-22.0 LUFS) |
| `passo_foglie_02.wav` | 0.58 s | [423377](https://freesound.org/people/troycavas/sounds/423377/) di troycavas, 19.439–20.019 s | come sopra, poi -0.6 dB (-21.6 LUFS). Attacco morbido, massimo a 245 ms |
| `passo_foglie_03.wav` | 0.45 s | [423377](https://freesound.org/people/troycavas/sounds/423377/) di troycavas, 27.880–28.330 s | come sopra (-21.8 LUFS) |
| `passo_foglie_04.wav` | 0.42 s | [833012](https://freesound.org/people/JoelMcDaniel/sounds/833012/) di JoelMcDaniel, 2.531–2.951 s | come sopra, tetto 420 ms per lasciare fuori un secondo fruscio, poi -3.7 dB (-21.6 LUFS) |
| `passo_foglie_05.wav` | 0.38 s | [833012](https://freesound.org/people/JoelMcDaniel/sounds/833012/) di JoelMcDaniel, 20.217–20.597 s | come sopra, poi -1.3 dB (-21.6 LUFS) |
| `passo_foglie_06.wav` | 0.49 s | [833012](https://freesound.org/people/JoelMcDaniel/sounds/833012/) di JoelMcDaniel, 13.134–13.624 s | come sopra (-21.8 LUFS) |
| `passo_foglie_07.wav` | 0.46 s | [833012](https://freesound.org/people/JoelMcDaniel/sounds/833012/) di JoelMcDaniel, 16.479–16.939 s | come sopra (-23.1 LUFS) |
| `passo_foglie_08.wav` | 0.30 s | [861414](https://freesound.org/people/bassimat/sounds/861414/) di bassimat, 11.229–11.529 s | come sopra, dissolvenza 105 ms, poi -3.7 dB (-21.6 LUFS) |
| `passo_foglie_09.wav` | 0.53 s | [679104](https://freesound.org/people/IlMotografo/sounds/679104/) di IlMotografo, 9.689–10.219 s | passa-alto 120 Hz (colpi bassi del registratore tenuto in mano), poi -1.8 dB (-21.6 LUFS). Scarponi su foglie di castagno |
| `passo_foglie_10.wav` | 0.58 s | [679104](https://freesound.org/people/IlMotografo/sounds/679104/) di IlMotografo, 8.429–9.009 s | come sopra, poi -2.7 dB (-21.6 LUFS) |

### Erba

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `passo_erba_01.wav` | 0.39 s | [685286](https://freesound.org/people/emilgasi/sounds/685286/) di emilgasi, 34.136–34.526 s | mono, passa-alto 70 Hz, inizio 6 ms prima dell'attacco, dissolvenze 3/70 ms, picco -3 dBFS (-29.6 LUFS). Più secca delle altre |
| `passo_erba_02.wav` | 0.39 s | [682128](https://freesound.org/people/HenKonen/sounds/682128/) di HenKonen, 2.017–2.407 s | come sopra, poi -1.8 dB (-28.1 LUFS) |
| `passo_erba_03.wav` | 0.44 s | [682128](https://freesound.org/people/HenKonen/sounds/682128/) di HenKonen, 3.938–4.378 s | come sopra, poi -1.9 dB (-28.1 LUFS) |
| `passo_erba_04.wav` | 0.43 s | [682128](https://freesound.org/people/HenKonen/sounds/682128/) di HenKonen, 0.558–0.988 s | come sopra, poi -3.6 dB (-28.1 LUFS). Fruscio che cresce, massimo a 180 ms |
| `passo_erba_05.wav` | 0.29 s | [682128](https://freesound.org/people/HenKonen/sounds/682128/) di HenKonen, 4.627–4.917 s | come sopra, poi -2.5 dB (-28.1 LUFS) |
| `passo_erba_06.wav` | 0.41 s | [485487](https://freesound.org/people/Master_64/sounds/485487/) di Master_64, 8.141–8.551 s | come sopra, poi -0.6 dB (-28.1 LUFS) |
| `passo_erba_07.wav` | 0.33 s | [485487](https://freesound.org/people/Master_64/sounds/485487/) di Master_64, 3.273–3.603 s | come sopra, poi -2.8 dB (-28.1 LUFS) |
| `passo_erba_08.wav` | 0.43 s | [485487](https://freesound.org/people/Master_64/sounds/485487/) di Master_64, 9.830–10.260 s | come sopra, poi -1.6 dB (-28.1 LUFS) |
| `passo_erba_09.wav` | 0.43 s | [485487](https://freesound.org/people/Master_64/sounds/485487/) di Master_64, 4.791–5.221 s | come sopra, poi -4.5 dB (-28.1 LUFS) |

### Terra battuta e sentiero

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `passo_terra_01.wav` | 0.35 s | [682127](https://freesound.org/people/HenKonen/sounds/682127/) di HenKonen, 0.129–0.479 s | mono, passa-alto 70 Hz, inizio 6 ms prima dell'attacco, dissolvenze 3/70 ms, picco -3 dBFS, poi -5.3 dB (-27.0 LUFS). Strada sterrata |
| `passo_terra_02.wav` | 0.45 s | [682127](https://freesound.org/people/HenKonen/sounds/682127/) di HenKonen, 1.095–1.545 s | come sopra, poi -5.1 dB (-27.0 LUFS) |
| `passo_terra_03.wav` | 0.34 s | [682127](https://freesound.org/people/HenKonen/sounds/682127/) di HenKonen, 2.652–2.992 s | come sopra, poi -5.8 dB (-27.0 LUFS) |
| `passo_terra_04.wav` | 0.32 s | [682127](https://freesound.org/people/HenKonen/sounds/682127/) di HenKonen, 3.130–3.450 s | come sopra, poi -3.9 dB (-27.0 LUFS) |
| `passo_terra_05.wav` | 0.30 s | [580700](https://freesound.org/people/AgnesLenz/sounds/580700/) di AgnesLenz, 8.818–9.118 s | come sopra, poi -3.3 dB (-27.0 LUFS) |
| `passo_terra_06.wav` | 0.29 s | [580700](https://freesound.org/people/AgnesLenz/sounds/580700/) di AgnesLenz, 11.810–12.100 s | come sopra, poi -2.4 dB (-27.0 LUFS) |
| `passo_terra_07.wav` | 0.37 s | [580700](https://freesound.org/people/AgnesLenz/sounds/580700/) di AgnesLenz, 9.351–9.721 s | come sopra (-28.5 LUFS) |
| `passo_terra_08.wav` | 0.25 s | [580700](https://freesound.org/people/AgnesLenz/sounds/580700/) di AgnesLenz, 9.775–10.025 s | come sopra, poi -6.4 dB (-27.0 LUFS) |
| `passo_terra_09.wav` | 0.44 s | [353799](https://freesound.org/people/monte32/sounds/353799/) di monte32, 4.182–4.622 s | come sopra, poi -4.7 dB (-27.0 LUFS). Terra con un po' di ghiaino |
| `passo_terra_10.wav` | 0.41 s | [353799](https://freesound.org/people/monte32/sounds/353799/) di monte32, 3.207–3.617 s | come sopra, poi -1.6 dB (-27.0 LUFS) |

Gli originali sono in `originali/`, con nome `freesound_<id>_<autore>.ogg`. Lì ci sono anche due riserve non usate:

- [419312](https://freesound.org/people/James.Keeble/sounds/419312/) di James.Keeble: passi su foglie secche in un bosco.
- [389454](https://freesound.org/people/lzmraul/sounds/389454/) di lzmraul: tonfi sordi su terra. Li ho tolti alla verifica perché, alternati con gli altri passi, sembravano un'altra superficie.

Lo script è `strumenti/build_passi_esterno_morbidi.py`. Si lancia dalla cartella `passi` con `python -I strumenti/build_passi_esterno_morbidi.py originali .` e scrive `strumenti/manifest_passi_esterno_morbidi.json`.

**Note.** Le licenze CC0 sono state verificate il 1/12/2026 sulla pagina di ogni sorgente. Le cose da ascoltare per prime:

1. `passo_erba_01` (emilgasi) è più secca e scricchiolante delle altre erbe.
2. `passo_erba_08` ha un po' di alte frequenze: potrebbe esserci un rametto.
3. Le foglie sono tagliate mentre lo scricchiolio è ancora in corso, con una dissolvenza di 120 ms: ascoltare `passo_foglie_01`, `02` e `10`.
4. Il volume della terra è ora circa 5 dB sotto le foglie.

## Passi all'aperto: ghiaia, fango, roccia, acqua

Un file = **un passo** (il gioco ne suona uno per passo). Ogni clip parte 5 ms prima
dell'attacco del passo, trovato in automatico vicino al punto scelto a mano, e finisce
quando il passo si è spento, sempre prima del passo successivo della registrazione.
Formato: WAV PCM 16 bit, 44,1 kHz, mono; le sorgenti stereo sono state mescolate a mono.
Ogni clip è stata portata a picco -3 dBFS. Poi, dentro ogni prefisso, le clip più forti
sono state abbassate per avere lo stesso volume (LUFS): per questo molti picchi stanno
sotto i -3 dBFS.

| Prefisso | Quando suona | Volume (LUFS) |
|---|---|---|
| `passo_ghiaia_` | sentiero di ghiaia, sassolini | circa -28,3 (da -28,3 a -28,9) |
| `passo_fango_` | fango, terra bagnata | circa -26,4 (da -26,3 a -27,8; circa 2,5 dB più forte degli altri) |
| `passo_roccia_` | roccia o pietra all'aperto | circa -29,1 (da -29,1 a -30,7) |
| `passo_acqua_` | acqua bassa del ruscello | circa -29,0 (da -28,9 a -30,6) |

I LUFS delle clip più corte di 0,4 s sono misurati aggiungendo silenzio fino a 0,4 s
(un blocco di misura EBU R128), perché sotto quella durata ffmpeg dà -70.

### Ghiaia

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `passo_ghiaia_01.wav` | 0.42 s | [556002](https://freesound.org/people/Nox_Sound/sounds/556002/) di Nox_Sound, 3.697–4.117 s | mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -3.1 dB (volume del gruppo) |
| `passo_ghiaia_02.wav` | 0.37 s | [556002](https://freesound.org/people/Nox_Sound/sounds/556002/) di Nox_Sound, 4.777–5.147 s | come sopra, poi -1.1 dB |
| `passo_ghiaia_03.wav` | 0.45 s | [556002](https://freesound.org/people/Nox_Sound/sounds/556002/) di Nox_Sound, 7.015–7.465 s | come sopra, senza correzione (è la più piana, -28.9 LUFS) |
| `passo_ghiaia_04.wav` | 0.38 s | [556002](https://freesound.org/people/Nox_Sound/sounds/556002/) di Nox_Sound, 11.554–11.934 s | come sopra, poi -2.0 dB |
| `passo_ghiaia_05.wav` | 0.30 s | [521588](https://freesound.org/people/Fission9/sounds/521588/) di Fission9, 0.098–0.398 s | mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -4.6 dB |
| `passo_ghiaia_06.wav` | 0.31 s | [521588](https://freesound.org/people/Fission9/sounds/521588/) di Fission9, 0.856–1.166 s | come sopra, poi -1.1 dB |
| `passo_ghiaia_07.wav` | 0.31 s | [521588](https://freesound.org/people/Fission9/sounds/521588/) di Fission9, 1.561–1.871 s | come sopra, poi -4.3 dB |
| `passo_ghiaia_08.wav` | 0.30 s | [854495](https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/854495/) di serøutōnin--deprivəd, 0.258–0.558 s | stereo mescolato a mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -2.0 dB |
| `passo_ghiaia_09.wav` | 0.30 s | [854495](https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/854495/) di serøutōnin--deprivəd, 5.875–6.175 s | come sopra, poi -1.7 dB |
| `passo_ghiaia_10.wav` | 0.32 s | [854495](https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/854495/) di serøutōnin--deprivəd, 11.697–12.017 s | come sopra, poi -2.8 dB |

### Fango

Il risucchio del piede che si stacca resta nella clip: fa parte dello stesso passo.
Sono tutti passi camminati (niente corsa).

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `passo_fango_01.wav` | 0.53 s | [548384](https://freesound.org/people/Nox_Sound/sounds/548384/) di Nox_Sound, 1.006–1.536 s | mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -2.6 dB |
| `passo_fango_02.wav` | 0.43 s | [548384](https://freesound.org/people/Nox_Sound/sounds/548384/) di Nox_Sound, 2.109–2.539 s | come sopra, poi -5.4 dB |
| `passo_fango_03.wav` | 0.60 s | [548384](https://freesound.org/people/Nox_Sound/sounds/548384/) di Nox_Sound, 3.076–3.676 s | come sopra, poi -3.7 dB |
| `passo_fango_04.wav` | 0.33 s | [548384](https://freesound.org/people/Nox_Sound/sounds/548384/) di Nox_Sound, 4.236–4.566 s | come sopra, senza correzione (è la più piana, -27.8 LUFS) |
| `passo_fango_05.wav` | 0.60 s | [488068](https://freesound.org/people/BenDrain/sounds/488068/) di BenDrain, 0.202–0.802 s | mono, passa-alto 90 Hz (rombo del vento), coda smorzata dopo il picco (tau 120 ms) per abbassare il fondo, dissolvenze 3/60 ms, picco -3 dBFS poi -0.5 dB |
| `passo_fango_06.wav` | 0.42 s | [488068](https://freesound.org/people/BenDrain/sounds/488068/) di BenDrain, 1.896–2.316 s | come sopra, poi -1.8 dB |
| `passo_fango_07.wav` | 0.30 s | [611278](https://freesound.org/people/xkeril/sounds/611278/) di xkeril, 0.389–0.689 s | mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -2.2 dB |
| `passo_fango_08.wav` | 0.30 s | [611278](https://freesound.org/people/xkeril/sounds/611278/) di xkeril, 13.640–13.940 s | come sopra, poi -1.0 dB |

### Roccia

L'attacco è il colpo del tacco: il fruscio che a volte lo precede è stato lasciato fuori.

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `passo_roccia_01.wav` | 0.20 s | [521590](https://freesound.org/people/Fission9/sounds/521590/) di Fission9, 0.096–0.296 s | mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -1.9 dB |
| `passo_roccia_02.wav` | 0.20 s | [521590](https://freesound.org/people/Fission9/sounds/521590/) di Fission9, 0.693–0.893 s | come sopra, poi -1.0 dB |
| `passo_roccia_03.wav` | 0.20 s | [521590](https://freesound.org/people/Fission9/sounds/521590/) di Fission9, 1.256–1.456 s | come sopra, poi -1.7 dB |
| `passo_roccia_04.wav` | 0.20 s | [521590](https://freesound.org/people/Fission9/sounds/521590/) di Fission9, 2.396–2.596 s | come sopra, senza correzione (-30.7 LUFS, 1.6 dB sotto il gruppo: alzarla supererebbe -3 dBFS) |
| `passo_roccia_05.wav` | 0.20 s | [770085](https://freesound.org/people/Vrymaa/sounds/770085/) di Vrymaa, 0.476–0.676 s | mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -4.6 dB |
| `passo_roccia_06.wav` | 0.20 s | [770085](https://freesound.org/people/Vrymaa/sounds/770085/) di Vrymaa, 2.676–2.876 s | come sopra, poi -2.1 dB |
| `passo_roccia_07.wav` | 0.27 s | [770085](https://freesound.org/people/Vrymaa/sounds/770085/) di Vrymaa, 3.752–4.022 s | come sopra, poi -2.6 dB |
| `passo_roccia_08.wav` | 0.20 s | [770085](https://freesound.org/people/Vrymaa/sounds/770085/) di Vrymaa, 5.950–6.150 s | come sopra, poi -2.5 dB |

### Acqua bassa

Nell'acqua un passo è una serie di schizzi. La clip parte dallo spruzzo principale (il
piede che entra), cercato nei 60 ms prima del massimo; gli schizzi più piccoli di prima
sono rimasti fuori. La registrazione 369580 non ha quasi energia sotto i 150-200 Hz: sono
schizzi "sottili", senza tonfo grave.

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `passo_acqua_01.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) di Adielees9, 3.768–4.068 s | stereo mescolato a mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -2.6 dB |
| `passo_acqua_02.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) di Adielees9, 6.077–6.377 s | come sopra, senza correzione (è la più piana, -30.6 LUFS) |
| `passo_acqua_03.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) di Adielees9, 8.327–8.627 s | come sopra, poi -1.9 dB |
| `passo_acqua_04.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) di Adielees9, 10.417–10.717 s | come sopra, poi -1.5 dB |
| `passo_acqua_05.wav` | 0.30 s | [369580](https://freesound.org/people/Adielees9/sounds/369580/) di Adielees9, 12.495–12.795 s | come sopra, poi -2.6 dB |
| `passo_acqua_06.wav` | 0.30 s | [531566](https://freesound.org/people/patchytherat/sounds/531566/) di patchytherat, 3.833–4.133 s | stereo mescolato a mono, passa-alto 70 Hz, dissolvenze 3/60 ms, picco -3 dBFS poi -2.2 dB (è una pozzanghera) |

### Originali (in `originali/`)

| Numero | Titolo | Autore | Durata | Usato in | Pagina |
|---|---|---|---|---|---|
| 556002 | Footsteps_Mountain_Boots_Gravel_Mono.wav | Nox_Sound | 54.0 s | `passo_ghiaia_01-04` | https://freesound.org/people/Nox_Sound/sounds/556002/ |
| 521588 | Hiking Boot Footsteps on Gravel | Fission9 | 2.7 s | `passo_ghiaia_05-07` | https://freesound.org/people/Fission9/sounds/521588/ |
| 854495 | Isolated footstep sounds on gravel // Walking on rough gravel road // 18 takes | serøutōnin--deprivəd (file: `seroutonin--deprived`) | 13.1 s | `passo_ghiaia_08-10` | https://freesound.org/people/ser%C3%B8ut%C5%8Dnin--depriv%C9%99d/sounds/854495/ |
| 548384 | Footsteps_Mountain_Boots_Mud_Mono.wav | Nox_Sound | 14.6 s | `passo_fango_01-04` | https://freesound.org/people/Nox_Sound/sounds/548384/ |
| 488068 | Footsteps_Mud_01.wav | BenDrain | 5.5 s | `passo_fango_05-06` | https://freesound.org/people/BenDrain/sounds/488068/ |
| 611278 | Footsteps on slush | xkeril | 19.0 s | `passo_fango_07-08` | https://freesound.org/people/xkeril/sounds/611278/ |
| 521590 | Hiking Boot Footsteps on Stone | Fission9 | 3.5 s | `passo_roccia_01-04` | https://freesound.org/people/Fission9/sounds/521590/ |
| 770085 | Footsteps Rock - Wet boots, walk & run | Vrymaa | 30.7 s | `passo_roccia_05-08` | https://freesound.org/people/Vrymaa/sounds/770085/ |
| 369580 | Slow Water Footsteps | Adielees9 | 12.8 s | `passo_acqua_01-05` | https://freesound.org/people/Adielees9/sounds/369580/ |
| 531566 | puddle footsteps.wav | patchytherat | 11.1 s | `passo_acqua_06` | https://freesound.org/people/patchytherat/sounds/531566/ |
| 488069 | Footsteps_Mud_02.wav | BenDrain | 5.7 s | — (riserva: altri passi nel fango, stessa sessione) | https://freesound.org/people/BenDrain/sounds/488069/ |
| 591732 | Walking On Rock Path 1 Slow | deadrobotmusic | 74.5 s | — (riserva: sentiero sassoso, a metà tra ghiaia e roccia) | https://freesound.org/people/deadrobotmusic/sounds/591732/ |
| 627004 | Walking through water | rosenberg3 | 8.1 s | — (riserva: guado in un ruscello che scorre, con il rumore dell'acqua sotto) | https://freesound.org/people/rosenberg3/sounds/627004/ |

Tutte CC0: licenza controllata sulla pagina di ciascun suono l'1/12/2026 e ricontrollata
nella verifica lo stesso giorno.

### Come sono stati preparati

Lo script è `strumenti/build_passi_esterno_duri.py` (serve numpy e ffmpeg). Si lancia dalla
cartella `strumenti/` con `python -I build_passi_esterno_duri.py ../originali ..` e scrive
`manifest_passi_esterno_duri.json` (sorgente, tratto, modifiche, picco, LUFS e attacco di
ogni file). Due esecuzioni danno file identici. In breve:

- **attacco**: primo millisecondo in cui l'inviluppo, con un passa-alto a 150 Hz, supera
  -20 dB rispetto al picco del passo. Per roccia e acqua l'attacco si cerca solo poco prima
  del picco (30 e 60 ms). In tutte le clip il segnale passa i -20 dB dal picco entro 5–6 ms
  dall'inizio;
- **fine**: quando il passo scende 36 dB sotto il picco o torna al fondo della registrazione,
  con almeno 0,3 s (0,2 s per la roccia). Non si va mai oltre il passo successivo,
  rilevato dopo una pausa di quiete;
- **controlli**: nessun campione vicino a 0 dBFS nei tratti usati; nessun passo duplicato
  (dentro `521590` due passi sono copie identiche, a 1.811 e 3.018 s, e sono stati
  scartati; `770085` si ripete uguale ogni 7.08 s, e sono stati usati solo passi del primo
  giro); varianti dello stesso prefisso mai quasi uguali (correlazione massima 0.73, tra
  due tonfi di roccia).

Correzioni della verifica: `passo_fango_04` era un passo di corsa (6.75 s) ed è diventato
il quarto passo camminato (4.24 s). `passo_acqua_02` partiva a passo già cominciato (7.26 s,
dopo due spruzzi forti) e aveva un secondo spruzzo forte nella coda: ora è lo spruzzo netto
a 6.10 s.

Nessuno ha ascoltato questi suoni: sono stati scelti e controllati solo con misure
(inviluppi, spettrogrammi, picchi, LUFS). **Vale la pena ascoltarli**, a cominciare
dall'acqua e da `passo_fango_05/06` (sotto c'era vento).
