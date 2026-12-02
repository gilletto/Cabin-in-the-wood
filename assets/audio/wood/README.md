# Suoni del legno (banco da intaglio e oggetti del camino)

Registrazioni vere scaricate da [Freesound](https://freesound.org) che hanno preso il posto
dei suoni generati via codice. **Tutte sono CC0 (pubblico dominio)**: si possono usare,
modificare e vendere senza chiedere niente e senza obbligo di citare l'autore. La licenza
è stata controllata due volte (da chi le ha scelte e da un verificatore separato) sulla
pagina di ciascun suono l'1/12/2026. Gli autori sono citati lo stesso, per cortesia, qui e
in `CREDITS.md`.

Come per il camino e il bosco, i file di partenza sono le anteprime pubbliche ad alta
qualità di Freesound (OGG Vorbis ~192 kbps), in `originali/` (escluse da git, Godot non le
importa grazie al file `.gdignore`). L'originale a piena qualità richiede un account.

## Come li usa il gioco

`scripts/fx/sfx.gd` carica da solo tutti i file di questa cartella e li raggruppa per
prefisso (il numero finale è la variante: per aggiungerne una basta un nuovo numero). A
ogni colpo sceglie una variante a caso, mai la stessa due volte di fila, con un filo di
variazione di tono. I volumi dei gruppi si pareggiano in `TRIM_DB` di `sfx.gd`; i volumi dei
singoli gesti sono nelle chiamate `sfx.play(...)`.

| Prefisso | Quando suona |
|---|---|
| `banco_ascia_` | colpo d'ascia sul pezzo (vecchio nome nel codice: `chop`) |
| `banco_scalpello_` | colpo di mazzuolo sullo scalpello (`knock`) |
| `banco_tocco_` | colpo a vuoto, inizio del taglio con la sega, riavvolgimento (`tap`) |
| `banco_coltello_` | coltello che toglie un truciolo (`shave`) |
| `banco_sgorbia_` | sgorbia |
| `banco_due_manici_` | coltello a due manici |
| `banco_raschietto_` | raschietto |
| `banco_sega_` | una corsa della sega (`saw`) |
| `banco_carta_` | carta vetrata (`sand`) |
| `ciocco_urto_` | un ciocco che urta un altro ciocco, la pietra o il pavimento (anche `thud`) |
| `griglia_tocco_` | ferro: ciocco sulla griglia, attizzatoio, ciocco caldo preso con le molle |
| `sacco_fruscio_` | la borsa della legna quando si prende o si rimette un ciocco, il lancio di un ciocco |
| `accendifuoco_` | si appoggia l'accendifuoco tra i ciocchi |

Se un gruppo non ha file `sfx.gd` usa il più simile (per esempio il raschietto usa la carta
vetrata): nessun suono è più generato via codice.

Nella stessa preparazione sono nati anche due suoni che stanno in altre cartelle (sono
nella sezione "Oggetti del camino" qui sotto, perché li costruisce lo stesso script):
`assets/audio/fire/camino_soffio_*.wav` (il "vuff" quando il fuoco prende, usato da
`fire_audio.gd`) e `assets/audio/forest/ascia_fruscio_*.wav` (l'ascia che fende l'aria, usato
da `scripts/felling/axe.gd`).

**Nessuno li ha ascoltati**: sono stati scelti e controllati solo con misure (inviluppo,
spettrogramma, attacco, picco, volume percepito, somiglianza tra varianti). Vale la pena
ascoltarli e sostituire quelli che non convincono: i dubbi sono elencati in ogni sezione.

## Come rifarli

Negli `strumenti/` ci sono gli script che li hanno creati dagli originali (servono numpy e
ffmpeg). Ognuno scrive accanto a sé il suo `manifest_*.json` con sorgente, tratto, modifiche,
picco e LUFS di ogni file:

- `python -I build_banco_colpi.py ../originali ..`
- `python -I build_banco_strisciati.py ../originali ..`
- `python -I build_oggetti_camino.py <cartella assets/audio>` (scrive in `legno/`, `fire/` e `bosco/`)

Per modificarli a mano con Audacity: apri il `.wav` (o l'originale), modifica, **File →
Esporta audio** con lo stesso nome, WAV 16 bit 44100 Hz mono.

## Colpi del banco da intaglio (accetta, scalpello, tocchi)

Sono registrazioni vere da [Freesound](https://freesound.org), **tutte CC0** (licenza "Creative Commons 0"). La licenza è stata controllata sulla pagina di ogni suono l'1/12/2026, e una seconda volta, in modo indipendente, durante la verifica. Come file di partenza si sono usate le anteprime pubbliche ad alta qualità (OGG, circa 192 kbps).

| Prefisso | Quando suona |
|---|---|
| `banco_ascia_` | l'accetta entra nel pezzo sul banco e porta via legno (oggi "chop") |
| `banco_scalpello_` | il mazzuolo batte lo scalpello che entra nel legno (oggi "knock") |
| `banco_tocco_` | colpo a vuoto che non taglia, attrezzo appoggiato, sega che si posa (oggi "tap") |

**Formato.** WAV PCM 16 bit, 44,1 kHz, mono, senza metadati.

**Inizio.** Ogni clip parte 5 ms prima dell'attacco, così il colpo esce nell'istante del gesto.

**Volume.** Le clip sono più corte del blocco EBU di 400 ms, quindi il LUFS è misurato sulla clip seguita da silenzio fino a 1 s. Le varianti di uno stesso prefisso sono pareggiate di volume: quelle più forti di oltre 1,5 LU rispetto alla mediana sono state abbassate, e per questo alcune hanno il picco sotto il valore nominale.

### Accetta sul banco

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_ascia_01.wav` | 0.40 s | [767325](https://freesound.org/people/Hano_van_Dalen/sounds/767325/) di Hano_van_Dalen, 9.396–9.796 s | mono, passa-alto 100 Hz, discesa dopo 80 ms (tau 100 ms), dissolvenze 2/80 ms, picco -3 dBFS (-30.8 LUFS) |
| `banco_ascia_02.wav` | 0.40 s | [767325](https://freesound.org/people/Hano_van_Dalen/sounds/767325/) di Hano_van_Dalen, 13.618–14.018 s | come sopra (-29.7 LUFS) |
| `banco_ascia_03.wav` | 0.55 s | [640450](https://freesound.org/people/mael46/sounds/640450/) di mael46, 0.671–1.221 s | mono, passa-alto 80 Hz, discesa dopo 200 ms (tau 120 ms), dissolvenze 2/80 ms, picco -8.2 dBFS (abbassato di 5.2 dB: il banco risuona e sarebbe stato molto più forte degli altri; -27.5 LUFS) |
| `banco_ascia_04.wav` | 0.30 s | [847817](https://freesound.org/people/ElSchorscho/sounds/847817/) di ElSchorscho, 2.524–2.824 s | mono, passa-alto 100 Hz, discesa dopo 60 ms (tau 80 ms), dissolvenze 2/80 ms, picco -3 dBFS (-28.6 LUFS) |
| `banco_ascia_05.wav` | 0.30 s | [847817](https://freesound.org/people/ElSchorscho/sounds/847817/) di ElSchorscho, 3.448–3.748 s | come sopra (-29.6 LUFS) |
| `banco_ascia_06.wav` | 0.40 s | [847818](https://freesound.org/people/ElSchorscho/sounds/847818/) di ElSchorscho, 2.333–2.733 s | mono, passa-alto 120 Hz, discesa dopo 80 ms (tau 100 ms), dissolvenze 2/80 ms, picco -3 dBFS (-29.4 LUFS) |
| `banco_ascia_07.wav` | 0.40 s | [445782](https://freesound.org/people/DDT197/sounds/445782/) di DDT197, 0.920–1.320 s | come sopra, picco -3.5 dBFS (abbassato di 0.5 dB; -27.5 LUFS) |
| `banco_ascia_08.wav` | 0.40 s | [445782](https://freesound.org/people/DDT197/sounds/445782/) di DDT197, 16.950–17.350 s | come sopra, picco -3.8 dBFS (abbassato di 0.8 dB; -27.5 LUFS) |

### Scalpello battuto col mazzuolo

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_scalpello_01.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) di craigsmith, 3.103–3.423 s | mono, passa-alto 80 Hz, discesa dopo 100 ms (tau 70 ms), dissolvenze 2/80 ms, picco -3 dBFS (-25.5 LUFS) |
| `banco_scalpello_02.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) di craigsmith, 9.376–9.696 s | come sopra (-24.2 LUFS) |
| `banco_scalpello_03.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) di craigsmith, 10.371–10.691 s | come sopra (-24.5 LUFS) |
| `banco_scalpello_04.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) di craigsmith, 12.899–13.219 s | come sopra (-24.6 LUFS) |
| `banco_scalpello_05.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) di craigsmith, 17.551–17.871 s | come sopra (-25.2 LUFS) |
| `banco_scalpello_06.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) di craigsmith, 18.080–18.400 s | come sopra (-23.0 LUFS) |
| `banco_scalpello_07.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) di craigsmith, 20.617–20.937 s | come sopra (-24.2 LUFS) |
| `banco_scalpello_08.wav` | 0.32 s | [675978](https://freesound.org/people/craigsmith/sounds/675978/) di craigsmith, 22.200–22.520 s | come sopra (-23.7 LUFS) |

### Tocchi di legno

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_tocco_01.wav` | 0.20 s | [319213](https://freesound.org/people/worthahep88/sounds/319213/) di worthahep88, 4.105–4.305 s | mono, passa-alto 100 Hz, discesa dopo 60 ms (tau 50 ms), dissolvenze 2/60 ms, picco -7.6 dBFS (abbassato di 1.6 dB; -27.3 LUFS) |
| `banco_tocco_02.wav` | 0.20 s | [319213](https://freesound.org/people/worthahep88/sounds/319213/) di worthahep88, 14.910–15.110 s | come sopra, picco -8.3 dBFS (abbassato di 2.3 dB; -27.3 LUFS) |
| `banco_tocco_03.wav` | 0.20 s | [535629](https://freesound.org/people/leo153/sounds/535629/) di leo153, 2.313–2.513 s | solo canale sinistro (i due canali sono poco correlati), passa-alto 100 Hz, discesa dopo 60 ms (tau 50 ms), dissolvenze 2/60 ms, picco -6 dBFS (-29.3 LUFS) |
| `banco_tocco_04.wav` | 0.20 s | [535629](https://freesound.org/people/leo153/sounds/535629/) di leo153, 8.925–9.125 s | come sopra (-30.0 LUFS) |
| `banco_tocco_05.wav` | 0.15 s | [704935](https://freesound.org/people/AidanSounds/sounds/704935/) di AidanSounds, 0.837–0.987 s | mono, passa-alto 100 Hz, discesa dopo 50 ms (tau 40 ms), dissolvenze 2/45 ms, picco -6 dBFS; finestra corta per lasciare fuori un soffio a 8 kHz (-30.4 LUFS) |
| `banco_tocco_06.wav` | 0.18 s | [676730](https://freesound.org/people/obbus/sounds/676730/) di obbus, 26.145–26.325 s | mono, passa-alto 100 Hz, discesa dopo 50 ms (tau 50 ms), dissolvenze 2/54 ms, picco -6 dBFS (-28.3 LUFS) |

### Registrazioni originali (in `originali/`)

| Numero | Titolo | Autore | Durata | Usato in | Pagina |
|---|---|---|---|---|---|
| 767325 | WOODImpt_Hatchet Chopping Small Log_HvD_OwSFX | Hano_van_Dalen | 14.1 s | `banco_ascia_01-02` | https://freesound.org/people/Hano_van_Dalen/sounds/767325/ |
| 640450 | chop.wav | mael46 | 1.4 s | `banco_ascia_03` | https://freesound.org/people/mael46/sounds/640450/ |
| 847817 | chopping wood_light [459] | ElSchorscho | 4.1 s | `banco_ascia_04-05` | https://freesound.org/people/ElSchorscho/sounds/847817/ |
| 847818 | chopping wood_medium [459] | ElSchorscho | 7.1 s | `banco_ascia_06` | https://freesound.org/people/ElSchorscho/sounds/847818/ |
| 445782 | Wood chopping.WAV | DDT197 | 20.6 s | `banco_ascia_07-08` | https://freesound.org/people/DDT197/sounds/445782/ |
| 675978 | S10-03 Chiseling; Striking chisel with wooden hammer.wav | craigsmith | 26.6 s | `banco_scalpello_01-08` | https://freesound.org/people/craigsmith/sounds/675978/ |
| 319213 | Wood Hitting wood.wav | worthahep88 | 27.2 s | `banco_tocco_01-02` | https://freesound.org/people/worthahep88/sounds/319213/ |
| 535629 | Wooden mallet | leo153 | 12.3 s | `banco_tocco_03-04` | https://freesound.org/people/leo153/sounds/535629/ |
| 704935 | Wooden Tap | AidanSounds | 1.8 s | `banco_tocco_05` | https://freesound.org/people/AidanSounds/sounds/704935/ |
| 676730 | Wooden Impacts.aiff | obbus | 44.0 s | `banco_tocco_06` | https://freesound.org/people/obbus/sounds/676730/ |
| 536736 | Chop.ogg | egomassive | 0.5 s | — (riserva: colpo d'accetta scuro e pesante) | https://freesound.org/people/egomassive/sounds/536736/ |

Per rifarli: `cd strumenti && python -I build_banco_colpi.py ../originali ..` (servono numpy e ffmpeg). Lo script è riproducibile: due esecuzioni danno file identici byte per byte. `manifest_banco_colpi.json` elenca, per ogni file, sorgente, tratto, modifiche, picco e LUFS.

Nessuna clip è stata ascoltata. Sono state scelte e controllate con misure:
- formato e durata;
- saturazione nella clip e nell'originale;
- attacco a 6-10 ms dall'inizio;
- inviluppo a 5 ms, per cercare secondi colpi o rimbalzi nella coda;
- picchi tonali nella coda;
- bande e centroide;
- correlazione fra varianti (tutte sotto 0.65);
- LUFS.

In verifica sono stati sostituiti due colpi dello scalpello:
- il vecchio `_02` (4.17 s) era un colpo doppio, con due transitori a 15 ms;
- il vecchio `_05` (13.39 s) crepitava e aveva un rimbalzo a 50 ms.

Al loro posto ci sono colpi singoli presi dalla stessa registrazione.

**Da ascoltare per primo:**
1. lo scalpello: è un'unica registrazione d'epoca, con banda fino a circa 10 kHz, e potrebbe suonare spento;
2. le accette 01-02 e 04-06: sono molto secche e potrebbero sembrare un "tic";
3. le accette 07-08: l'autore cita un leggero tintinnio metallico.

**Volume fra prefissi:** a parità di picco lo scalpello è circa 4-5 LU più forte dell'accetta, quindi va compensato in `sfx.gd`.

## Banco da intaglio: sfregamenti (coltello, sgorbia, due manici, raschietto, sega, carta vetrata)

Sono registrazioni vere da Freesound, tutte con licenza "Creative Commons 0". La licenza è stata controllata sulla pagina di ogni suono l'1/12/2026. Come per gli altri suoni, i file di partenza sono le anteprime pubbliche in alta qualità (OGG ~192 kbps) e stanno in `originali/`. Lo script `strumenti/build_banco_strisciati.py` le rifà da capo:

    python -I build_banco_strisciati.py ../originali ..

Lo script scrive anche `strumenti/manifest_banco_strisciati.json`, con tratto, modifiche e misure di ogni file.

Il gioco rilancia questi suoni **molte volte al secondo** mentre l'attrezzo scorre:

- coltello, sgorbia e due manici ogni ~12 mm di passata;
- raschietto ogni ~6 mm;
- sega ogni ~70 px di mouse;
- carta ogni 0,2 s.

Le voci si sovrappongono. Per questo sono **frammenti brevi**: un solo gesto, inizio 8 ms prima dell'attacco (niente silenzio in testa), dissolvenza d'uscita di 50-90 ms e nessun secondo colpo in coda. La carta vetrata ha l'attacco morbido (25 ms), così le copie si fondono in una tessitura continua.

| Prefisso | Quando suona |
|---|---|
| `banco_coltello_` | il coltello da intaglio toglie un truciolo |
| `banco_sgorbia_` | la sgorbia scava (timbro più scuro del coltello) |
| `banco_due_manici_` | coltello a due manici / pialla: fetta lunga |
| `banco_raschietto_` | raschietto: velo sottilissimo, fruscio fine |
| `banco_sega_` | una corsa di sega a mano: 01, 03 e 05 sono corse forti (di taglio), 02, 04 e 06 corse leggere (di ritorno), 07 e 08 vengono da un'altra sega |
| `banco_carta_` | una passata di carta vetrata a mano |

Formato: WAV PCM 16 bit, 44,1 kHz, mono, senza metadati. In ogni prefisso si porta prima il picco a -3 dBFS. Poi i frammenti più forti vengono abbassati finché il volume percepito sta in una fascia di 2 dB sopra il più piano: per questo alcuni hanno il picco sotto -3. I frammenti sono più corti del blocco di misura da 400 ms, quindi il volume (LUFS) è misurato con ffmpeg `ebur128` sul frammento ripetuto di seguito fino a 3 s. Il volume medio cambia da un prefisso all'altro: coltello e sgorbia circa -20/-22 LUFS, raschietto -18/-20, sega -17/-19, due manici -16/-18, carta -14/-16. Il bilanciamento tra attrezzi si fa con il volume nel codice.

### Coltello da intaglio

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_coltello_01.wav` | 0.22 s | [594298](https://freesound.org/people/TimoCoetzee200014/sounds/594298/) di TimoCoetzee200014, 2.684–2.905 s | mono, passa-alto 250 Hz (toglie il rombo di fondo), inizio 8 ms prima dell'attacco, coda abbassata dopo 200 ms, dissolvenze 8/60 ms, picco -3 dBFS, poi -0,5 dB |
| `banco_coltello_02.wav` | 0.23 s | 594298 di TimoCoetzee200014, 3.672–3.905 s | come sopra, coda abbassata dopo 170 ms, poi -2,6 dB |
| `banco_coltello_03.wav` | 0.19 s | 594298 di TimoCoetzee200014, 7.184–7.370 s | come sopra, coda abbassata dopo 130 ms, poi -3,9 dB |
| `banco_coltello_04.wav` | 0.17 s | [767324](https://freesound.org/people/Hano_van_Dalen/sounds/767324/) di Hano_van_Dalen, 27.556–27.725 s | mono, passa-alto 200 Hz, inizio 8 ms prima dell'attacco, dissolvenze 8/50 ms, picco -3 dBFS, poi -2,1 dB |
| `banco_coltello_05.wav` | 0.26 s | [481889](https://freesound.org/people/craigsmith/sounds/481889/) di craigsmith, 4.343–4.600 s | mono, passa-alto 300 Hz, passa-basso 11 kHz, coda abbassata dopo 120 ms (tau 60 ms) contro il fruscio del nastro, dissolvenze 8/70 ms, picco -3 dBFS |
| `banco_coltello_06.wav` | 0.23 s | 481889 di craigsmith, 10.003–10.230 s | come sopra, coda abbassata dopo 90 ms |
| `banco_coltello_07.wav` | 0.24 s | 481889 di craigsmith, 11.517–11.760 s | come sopra, coda abbassata dopo 110 ms, poi -0,1 dB |

### Sgorbia

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_sgorbia_01.wav` | 0.19 s | [443536](https://freesound.org/people/checholio/sounds/443536/) di checholio, 0.040–0.228 s (il colpo già tagliato dall'autore) | mono, passa-alto 120 Hz, inizio 8 ms prima dell'attacco (soglia -25 dB: la lama entra in crescendo), dissolvenze 6/50 ms, picco -3 dBFS, poi -1,9 dB |
| `banco_sgorbia_02.wav` | 0.34 s | [443538](https://freesound.org/people/checholio/sounds/443538/) di checholio, 0.028–0.370 s | come sopra (soglia -30 dB), dissolvenze 6/70 ms, poi -1,8 dB |
| `banco_sgorbia_03.wav` | 0.30 s | [443543](https://freesound.org/people/checholio/sounds/443543/) di checholio, 0.100–0.400 s | come sopra (soglia -20 dB), dissolvenze 6/70 ms |
| `banco_sgorbia_04.wav` | 0.24 s | [256953](https://freesound.org/people/Simsym23/sounds/256953/) di Simsym23, 5.260–5.495 s | mono, passa-alto 120 Hz, inizio 8 ms prima dell'attacco, dissolvenze 8/60 ms, picco -3 dBFS |
| `banco_sgorbia_05.wav` | 0.33 s | 256953 di Simsym23, 5.531–5.860 s | come sopra, dissolvenze 8/70 ms, poi -4,2 dB |
| `banco_sgorbia_06.wav` | 0.34 s | 256953 di Simsym23, 6.888–7.225 s | come sopra, dissolvenze 8/70 ms |

### Coltello a due manici / pialla

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_due_manici_01.wav` | 0.49 s | [564163](https://freesound.org/people/walthamstow_walker/sounds/564163/) di walthamstow_walker, 17.070–17.560 s (pialletto su noce, passata completa) | mono, passa-alto 150 Hz, inizio 8 ms prima dell'attacco, dissolvenze 8/90 ms, picco -3 dBFS |
| `banco_due_manici_02.wav` | 0.32 s | 564163 di walthamstow_walker, 14.683–15.000 s (passata breve) | come sopra, dissolvenze 8/80 ms |
| `banco_due_manici_03.wav` | 0.41 s | 564163 di walthamstow_walker, 16.170–16.580 s (fetta che si allarga) | come sopra (soglia -12 dB), dissolvenze 12/90 ms |
| `banco_due_manici_04.wav` | 0.60 s | [204403](https://freesound.org/people/Svanne78/sounds/204403/) di Svanne78, 4.360–4.960 s | mono, passa-alto 150 Hz, seconda metà di una passata lunga di pialla, fino all'uscita dal pezzo, dissolvenze 15/60 ms, picco -3 dBFS |
| `banco_due_manici_05.wav` | 0.53 s | [847375](https://freesound.org/people/DeqstersLab/sounds/847375/) di DeqstersLab, 7.388–7.920 s (passata breve intera) | mono, passa-alto 150 Hz, inizio 8 ms prima dell'attacco, dissolvenze 8/70 ms, picco -3 dBFS |
| `banco_due_manici_06.wav` | 0.49 s | 847375 di DeqstersLab, 10.131–10.620 s (inizio di una passata lunga) | come sopra, dissolvenze 8/80 ms, poi -1,1 dB |

### Raschietto

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_raschietto_01.wav` | 0.25 s | [649080](https://freesound.org/people/lantiphon/sounds/649080/) di lantiphon, 5.708–5.960 s | mono, passa-alto 300 Hz, inizio 8 ms prima dell'attacco, dissolvenze 8/60 ms, picco -3 dBFS, poi -1,3 dB |
| `banco_raschietto_02.wav` | 0.20 s | 649080 di lantiphon, 6.912–7.110 s | come sopra, dissolvenze 8/50 ms |
| `banco_raschietto_03.wav` | 0.21 s | 649080 di lantiphon, 13.716–13.925 s | come sopra, dissolvenze 8/50 ms |
| `banco_raschietto_04.wav` | 0.17 s | [767324](https://freesound.org/people/Hano_van_Dalen/sounds/767324/) di Hano_van_Dalen, 29.866–30.035 s (lama tenuta di traverso) | mono, passa-alto 250 Hz, inizio 8 ms prima dell'attacco (saltati i ticchettii che lo precedono), dissolvenze 8/50 ms, picco -3 dBFS |
| `banco_raschietto_05.wav` | 0.22 s | [847375](https://freesound.org/people/DeqstersLab/sounds/847375/) di DeqstersLab, 6.250–6.470 s (velo sottile, fruscio acuto) | mono, passa-alto 400 Hz, dissolvenze 12/70 ms, picco -3 dBFS, poi -3,2 dB |

### Sega a mano

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_sega_01.wav` | 0.32 s | [566040](https://freesound.org/people/Pagey1969/sounds/566040/) di Pagey1969, 2.285–2.605 s (corsa forte) | mono, passa-alto 120 Hz, inizio 8 ms prima dell'attacco, fine nella valle prima della corsa seguente, dissolvenze 8/60 ms, picco -3 dBFS |
| `banco_sega_02.wav` | 0.38 s | 566040 di Pagey1969, 2.617–2.995 s (corsa leggera) | come sopra, poi -2,5 dB |
| `banco_sega_03.wav` | 0.32 s | 566040 di Pagey1969, 6.671–6.995 s (corsa forte) | come sopra |
| `banco_sega_04.wav` | 0.38 s | 566040 di Pagey1969, 8.425–8.805 s (corsa leggera) | come sopra, poi -0,9 dB |
| `banco_sega_05.wav` | 0.31 s | [566037](https://freesound.org/people/Pagey1969/sounds/566037/) di Pagey1969, 3.883–4.195 s (corsa forte) | come sopra |
| `banco_sega_06.wav` | 0.34 s | 566037 di Pagey1969, 4.195–4.530 s (corsa leggera) | come sopra |
| `banco_sega_07.wav` | 0.23 s | [9887](https://freesound.org/people/Pingel/sounds/9887/) di Pingel, 3.021–3.255 s | mono, passa-alto 150 Hz, inizio 8 ms prima dell'attacco, dissolvenze 8/50 ms, picco -3 dBFS, poi -7,3 dB |
| `banco_sega_08.wav` | 0.30 s | 9887 di Pingel, 5.935–6.235 s | come sopra, dissolvenze 8/60 ms, poi -4,1 dB |

### Carta vetrata

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `banco_carta_01.wav` | 0.22 s | [594403](https://freesound.org/people/Elandre01/sounds/594403/) di Elandre01, 1.230–1.450 s (una passata, da valle a valle) | mono, passa-alto 200 Hz, dissolvenze 25/60 ms, picco -3 dBFS |
| `banco_carta_02.wav` | 0.22 s | 594403 di Elandre01, 2.315–2.530 s | come sopra |
| `banco_carta_03.wav` | 0.27 s | [383444](https://freesound.org/people/deleted_user_7146007/sounds/383444/) di deleted_user_7146007, 1.440–1.705 s | come sopra, poi -0,2 dB |
| `banco_carta_04.wav` | 0.21 s | [542509](https://freesound.org/people/matthewHoldenSound/sounds/542509/) di matthewHoldenSound, 0.845–1.050 s | come sopra |
| `banco_carta_05.wav` | 0.30 s | [204948](https://freesound.org/people/CapsLok/sounds/204948/) di CapsLok, 1.000–1.300 s (tratto centrale di una passata lunga) | come sopra, poi -0,9 dB |
| `banco_carta_06.wav` | 0.28 s | [726831](https://freesound.org/people/reg7783/sounds/726831/) di reg7783, 1.280–1.560 s (due passate corte, grana 60) | come sopra |

In riserva, non usato: [662152](https://freesound.org/people/Nox_Sound/sounds/662152/) di Nox_Sound ("Foley_Wood_Saw_Sequence_Mono"). È una sega ripresa da vicino, con corse rapide di circa 250 ms e timbro più scuro. Sta in `originali/` nel caso le seghe attuali risultino troppo chiare. Anche 564163 ha altre 12 passate pulite di pialletto (9,7–22,7 s) e, più avanti, seghe da taglio e da spacco (3:32–6:54).

### Note

- **Da ascoltare per primi:** `banco_raschietto_`. Su Freesound CC0 non c'è un vero raschietto da ebanista, quindi i frammenti vengono da sfregamenti di legno, da una lama di traverso e da un velo di pialletto. Subito dopo `banco_due_manici_`: non c'è un coltello a due manici in CC0, quindi sono passate di pialla e pialletto, più regolari e "metalliche" di un drawknife.
- `banco_sgorbia_04-06` sono scalpelli che strisciano, non una sgorbia vera. 05 ha un andamento a scatti (stick-slip) e molto grave: è la risonanza del banco.
- `banco_coltello_05-07` (craigsmith) vengono da un vecchio effetto su pista ottica: banda limitata e fruscio abbassato in coda. 01-03 hanno un fondo circa 25 dB sotto il colpo.
- `banco_sega_07` è un po' più corta delle altre: la corsa seguente parte 30 ms dopo.
- Nella verifica del 1/12/2026 ho fatto queste correzioni:
  - `banco_due_manici_01-03`: prima venivano da 379482 (jandobes97, livello molto basso e un "tac" grave sopra il truciolo) e da un tratto di 204403 che finiva con lo schiocco d'uscita. Ora sono tre passate pulite di 564163.
  - `banco_raschietto_04`: l'inizio è spostato sull'evento vero.
  - `banco_sgorbia_01` e `03`: l'avvio muto è accorciato.

## Oggetti attorno al camino e fruscio dell'ascia (gruppo oggetti_camino)

Registrazioni vere da [Freesound](https://freesound.org), **tutte CC0**. La licenza "Creative Commons 0" è stata controllata sulla pagina di ciascun suono l'1/12/2026 e ricontrollata da una verifica indipendente. Come per gli altri suoni: anteprime pubbliche ad alta qualità (OGG ~192 kbps), poi WAV PCM 16 bit, 44,1 kHz, mono, senza metadati. Il prefisso decide il ruolo, il numero è la variante.

| Prefisso | Cartella | Quando suona |
|---|---|---|
| `ciocco_urto_` | `legno/` | un ciocco che urta un altro ciocco, la pietra o il pavimento (chiamata `knock`) |
| `griglia_tocco_` | `legno/` | un ciocco o l'attizzatoio che tocca la griglia di ferro (chiamata `tap`) |
| `sacco_fruscio_` | `legno/` | la borsa porta-legna che si muove quando si prende o si mette un ciocco |
| `accendifuoco_` | `legno/` | si appoggiano accendifuoco, carta e legnetti tra i ciocchi |
| `camino_soffio_` | `fire/` | evento `ignite`: la fiamma che prende, "vuff" morbido (sostituisce il sintetico) |
| `ascia_fruscio_` | `bosco/` | l'ascia che fende l'aria (colpo a vuoto) |

### Ciocchi che urtano

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `ciocco_urto_01.wav` | 0.40 s | [316728](https://freesound.org/people/rombart/sounds/316728/) di rombart, 36.765–37.165 s | mono, colpo a 36.773 s (clip da 8 ms prima), passa-alto 50 Hz, decadimento dopo 80 ms (tau 120 ms), dissolvenze 3/60 ms, picco -3 dBFS |
| `ciocco_urto_02.wav` | 0.40 s | [316728](https://freesound.org/people/rombart/sounds/316728/) di rombart, 6.631–7.031 s | come sopra, colpo a 6.639 s (tau 100 ms) |
| `ciocco_urto_03.wav` | 0.45 s | [316728](https://freesound.org/people/rombart/sounds/316728/) di rombart, 22.519–22.969 s | come sopra, decadimento dopo 140 ms: ciocco appoggiato che si assesta (picco a 50 ms) |
| `ciocco_urto_04.wav` | 0.40 s | [734628](https://freesound.org/people/Vrymaa/sounds/734628/) di Vrymaa, 3.242–3.642 s | mono, colpo a 3.250 s, passa-alto 50 Hz, decadimento dopo 80 ms (tau 100 ms), dissolvenze 3/60 ms, picco -3 dBFS |
| `ciocco_urto_05.wav` | 0.40 s | [734628](https://freesound.org/people/Vrymaa/sounds/734628/) di Vrymaa, 0.408–0.808 s | come sopra, primo contatto a 0.416 s e colpo pieno 40 ms dopo |
| `ciocco_urto_06.wav` | 0.35 s | [801818](https://freesound.org/people/Sadiquecat/sounds/801818/) di Sadiquecat, 0.063–0.413 s | mono, ciocco su una pila di ciocchi, colpo a 0.071 s, passa-alto 50 Hz, decadimento dopo 70 ms (tau 80 ms), picco -3 dBFS |
| `ciocco_urto_07.wav` | 0.35 s | [757204](https://freesound.org/people/HenKonen/sounds/757204/) di HenKonen, 11.066–11.416 s | mono, colpo a 11.074 s, passa-alto 50 Hz, decadimento dopo 70 ms (tau 90 ms), picco -3 dBFS |
| `ciocco_urto_08.wav` | 0.35 s | [757204](https://freesound.org/people/HenKonen/sounds/757204/) di HenKonen, 8.098–8.448 s | come sopra, colpo a 8.106 s |

Volume tra -22,9 e -26,6 LUFS.

### Ferro della griglia

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `griglia_tocco_01.wav` | 0.35 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) di ninjaotter, 19.679–20.029 s | mono, attizzatoio sul ferro, colpo a 19.687 s, passa-alto 120 Hz, decadimento dopo 60 ms (tau 80 ms), dissolvenze 3/60 ms, picco -3 dBFS |
| `griglia_tocco_02.wav` | 0.35 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) di ninjaotter, 29.536–29.886 s | come sopra, colpo singolo a 29.544 s |
| `griglia_tocco_03.wav` | 0.35 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) di ninjaotter, 36.534–36.884 s | come sopra, colpo singolo a 36.542 s |
| `griglia_tocco_04.wav` | 0.35 s | [734558](https://freesound.org/people/itinerantmonk108/sounds/734558/) di itinerantmonk108, 2.506–2.856 s | mono, legno su ghisa, colpo a 2.514 s (non saturato; scartati i colpi saturati del file), passa-alto 100 Hz, decadimento dopo 50 ms (tau 70 ms), abbassato a -25 LUFS (picco -7,6 dBFS) |
| `griglia_tocco_05.wav` | 0.35 s | [734558](https://freesound.org/people/itinerantmonk108/sounds/734558/) di itinerantmonk108, 9.913–10.263 s | come sopra, colpo a 9.921 s, abbassato a -25 LUFS (picco -4,4 dBFS) |
| `griglia_tocco_06.wav` | 0.40 s | [513887](https://freesound.org/people/shelbyshark/sounds/513887/) di shelbyshark, 1.206–1.606 s | mono, ghisa appoggiata sul fornello, colpo a 1.214 s, passa-alto 80 Hz, decadimento dopo 80 ms (tau 90 ms), abbassato a -25 LUFS (picco -4,1 dBFS) |

Volume tra -25,0 e -27,4 LUFS. I tratti di 423288 sono diversi da quelli usati per `camino_attizzatoio_` (10.15–11.45, 21.1–22.3 e 32.85–34.2 s).

### Borsa porta-legna e accendifuoco

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `sacco_fruscio_01.wav` | 0.53 s | [435533](https://freesound.org/people/vintage2005/sounds/435533/) di vintage2005, 0.67–1.20 s | mono, borsa di cuoio maneggiata, passa-alto 100 Hz, dissolvenze 4/150 ms, picco -6 dBFS (originale molto piano: +26 dB, fondo a circa -60 dBFS) |
| `sacco_fruscio_02.wav` | 0.51 s | [435533](https://freesound.org/people/vintage2005/sounds/435533/) di vintage2005, 2.54–3.05 s | come sopra |
| `sacco_fruscio_03.wav` | 0.47 s | [435534](https://freesound.org/people/vintage2005/sounds/435534/) di vintage2005, 3.735–4.20 s | mono, borsa di cuoio sollevata, passa-alto 100 Hz, dissolvenze 4/150 ms, picco -6 dBFS |
| `sacco_fruscio_04.wav` | 0.41 s | [435534](https://freesound.org/people/vintage2005/sounds/435534/) di vintage2005, 9.295–9.70 s | come sopra, dissolvenza finale 120 ms (tagliato prima del gesto seguente) |
| `sacco_fruscio_05.wav` | 0.52 s | [108392](https://freesound.org/people/filmfan87/sounds/108392/) di filmfan87, 5.23–5.75 s | mono, borsa posata, passa-alto 100 Hz, dissolvenze 4/150 ms, picco -6 dBFS |
| `sacco_fruscio_06.wav` | 0.46 s | [380701](https://freesound.org/people/vckhaze/sounds/380701/) di vckhaze, 0.825–1.28 s | mono, tela pesante con fibbie, passa-alto 100 Hz, dissolvenze 4/100 ms, picco -6 dBFS |
| `accendifuoco_01.wav` | 0.61 s | [213066](https://freesound.org/people/ErikH2000/sounds/213066/) di ErikH2000, 8.44–9.05 s | mono, legnetti appoggiati (fruscio, poi tocchi a ~250 ms), passa-alto 80 Hz, dissolvenze 4/150 ms, picco -6 dBFS |
| `accendifuoco_02.wav` | 0.42 s | [213066](https://freesound.org/people/ErikH2000/sounds/213066/) di ErikH2000, 21.835–22.25 s | mono, 2-3 tocchi di legnetti in 180 ms, passa-alto 80 Hz, dissolvenze 4/120 ms, picco -6 dBFS |
| `accendifuoco_03.wav` | 0.39 s | [334201](https://freesound.org/people/WasabiWielder/sounds/334201/) di WasabiWielder, 0.06–0.45 s | mono, carta appallottolata (corta), passa-alto 100 Hz, dissolvenze 4/120 ms, abbassato a -26 LUFS (picco -9,2 dBFS) |
| `accendifuoco_04.wav` | 0.53 s | [151231](https://freesound.org/people/OwlStorm/sounds/151231/) di OwlStorm, 0.095–0.62 s | mono, carta appallottolata, passa-alto 100 Hz, dissolvenze 4/150 ms, picco -6 dBFS |

Volume: borsa tra -24,3 e -27,8 LUFS, accendifuoco tra -26,0 e -28,7 LUFS. Le clip della borsa partono 10 ms prima che il fruscio arrivi a 20 dB sotto il suo massimo, così non c'è attesa dopo il gesto.

### Accensione (in `fire/`)

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `camino_soffio_01.wav` | 1.21 s | [87564](https://freesound.org/people/SGAK/sounds/87564/) di SGAK, 0.19–1.40 s | mono, piccolo fuoco di benzina che prende (due vampate in 0,6 s, molto grave), passa-alto 40 Hz, dissolvenze 4/450 ms, abbassato a -24 LUFS (picco -6,1 dBFS) |
| `camino_soffio_02.wav` | 1.00 s | [637533](https://freesound.org/people/kyles/sounds/637533/) di kyles, 0–1.00 s | mono, fiammata d'accensione del barbecue, passa-alto 40 Hz, dissolvenze 4/300 ms, abbassato a -24 LUFS (picco -6,9 dBFS) |
| `camino_soffio_03.wav` | 0.78 s | [212458](https://freesound.org/people/unfa/sounds/212458/) di unfa, 6.02–6.80 s | mono, solo il "puf" del gas (senza il fiammifero), passa-alto 40 Hz, decadimento dopo 300 ms (tau 150 ms), dissolvenze 4/300 ms, picco -3 dBFS |
| `camino_soffio_04.wav` | 1.50 s | [386166](https://freesound.org/people/ldezem/sounds/386166/) di ldezem, 0–1.50 s | mono, bruciatore a gas che si accende (tonfo) e rugge piano, passa-alto 40 Hz, dissolvenze 4/500 ms, picco -3 dBFS (-28,3 LUFS: la più piana) |

### Fruscio dell'ascia (in `bosco/`)

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `ascia_fruscio_01.wav` | 0.32 s | [728719](https://freesound.org/people/HECKFRICKER/sounds/728719/) di HECKFRICKER, 3.345–3.62 s | mono, bastone agitato, passa-alto 60 Hz, rallentato a 0,85× (2,8 semitoni più grave: più pesante), discesa finale (tau 80 ms), dissolvenze 4/120 ms, picco -6 dBFS |
| `ascia_fruscio_02.wav` | 0.32 s | [728718](https://freesound.org/people/HECKFRICKER/sounds/728718/) di HECKFRICKER, 0.885–1.16 s | come sopra |
| `ascia_fruscio_03.wav` | 0.58 s | [352719](https://freesound.org/people/Dalesome/sounds/352719/) di Dalesome, 0.07–0.56 s | mono, bastone lungo e sottile, passa-alto 60 Hz, rallentato a 0,85×, dissolvenze 4/120 ms, abbassato a -27 LUFS (picco -8,7 dBFS) |
| `ascia_fruscio_04.wav` | 0.28 s | [514162](https://freesound.org/people/ZHR%C3%98/sounds/514162/) di ZHRØ, 0.18–0.42 s | mono, bastone agitato "come un'ascia", passa-alto 60 Hz, rallentato a 0,85×, dissolvenze 4/100 ms, picco -6 dBFS |

Licenza di tutte le sorgenti: [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

### Originali (in `legno/originali/`, `fire/originali/`, `bosco/originali/`)

| Numero | Titolo | Autore | Durata | Usato in | Pagina |
|---|---|---|---|---|---|
| 316728 | Bois-empile.wav | rombart | 41.4 s | `ciocco_urto_01-03` | https://freesound.org/people/rombart/sounds/316728/ |
| 734628 | Wood logs - woodshed | Vrymaa | 15.8 s | `ciocco_urto_04-05` (già in `fire/originali`) | https://freesound.org/people/Vrymaa/sounds/734628/ |
| 801818 | Throwing a log on a pile of logs | Sadiquecat | 3.3 s | `ciocco_urto_06` | https://freesound.org/people/Sadiquecat/sounds/801818/ |
| 757204 | Firewood, handling and clanking | HenKonen | 41.7 s | `ciocco_urto_07-08` | https://freesound.org/people/HenKonen/sounds/757204/ |
| 423288 | Fire Iron, Poking Wood, Fireplace, Indoors, Clanging metal | ninjaotter | 62.9 s | `griglia_tocco_01-03` (già in `fire/originali`) | https://freesound.org/people/ninjaotter/sounds/423288/ |
| 734558 | cast iron wooden spoon | itinerantmonk108 | 21.6 s | `griglia_tocco_04-05` | https://freesound.org/people/itinerantmonk108/sounds/734558/ |
| 513887 | Setting Cast Iron on Stove.mp3 | shelbyshark | 4.3 s | `griglia_tocco_06` | https://freesound.org/people/shelbyshark/sounds/513887/ |
| 435533 | Leather bag handling | vintage2005 | 10.4 s | `sacco_fruscio_01-02` | https://freesound.org/people/vintage2005/sounds/435533/ |
| 435534 | Leather bag being dropped and picked up | vintage2005 | 15.5 s | `sacco_fruscio_03-04` | https://freesound.org/people/vintage2005/sounds/435534/ |
| 108392 | bag being placed.wav | filmfan87 | 8.5 s | `sacco_fruscio_05` | https://freesound.org/people/filmfan87/sounds/108392/ |
| 380701 | canvas bag metal buckels moved around.wav | vckhaze | 2.3 s | `sacco_fruscio_06` | https://freesound.org/people/vckhaze/sounds/380701/ |
| 213066 | Wood Jostling.wav | ErikH2000 | 22.8 s | `accendifuoco_01-02` | https://freesound.org/people/ErikH2000/sounds/213066/ |
| 334201 | Paper Crumple 1 | WasabiWielder | 0.7 s | `accendifuoco_03` | https://freesound.org/people/WasabiWielder/sounds/334201/ |
| 151231 | Crumpling Paper | OwlStorm | 2.2 s | `accendifuoco_04` | https://freesound.org/people/OwlStorm/sounds/151231/ |
| 87564 | Fire.wav | SGAK | 41.5 s | `camino_soffio_01` | https://freesound.org/people/SGAK/sounds/87564/ |
| 637533 | flame burst ignite bbq barbecue.flac | kyles | 1.0 s | `camino_soffio_02` | https://freesound.org/people/kyles/sounds/637533/ |
| 212458 | Gas Ignition with a Match | unfa | 14.1 s | `camino_soffio_03` | https://freesound.org/people/unfa/sounds/212458/ |
| 386166 | Gas furnace - Ignition happy | ldezem | 3.0 s | `camino_soffio_04` | https://freesound.org/people/ldezem/sounds/386166/ |
| 728719 | Medium Stick Whooshes, Multiple Takes 02 | HECKFRICKER | 6.7 s | `ascia_fruscio_01` | https://freesound.org/people/HECKFRICKER/sounds/728719/ |
| 728718 | Medium Stick Whooshes, Multiple Takes 01 | HECKFRICKER | 7.8 s | `ascia_fruscio_02` | https://freesound.org/people/HECKFRICKER/sounds/728718/ |
| 352719 | Woosh (stick swung in the air) | Dalesome | 0.6 s | `ascia_fruscio_03` | https://freesound.org/people/Dalesome/sounds/352719/ |
| 514162 | Swinging axe.mp3 | ZHRØ | 0.5 s | `ascia_fruscio_04` (file `freesound_514162_ZHRO.ogg`) | https://freesound.org/people/ZHR%C3%98/sounds/514162/ |
| 489885 | STACKING - MOVING - SPLIT FIREWOOD.wav | douglasbruce@look.ca | 47.2 s | — (riserva: legna spaccata impilata) | https://freesound.org/people/douglasbruce@look.ca/sounds/489885/ |
| 686478 | empty frying pan movement on metal grate | heyimalush | 21.2 s | — (riserva: ghisa su griglia, ma strisciate lunghe) | https://freesound.org/people/heyimalush/sounds/686478/ |
| 145122 | thin metal plate against wood, stone and metal.flac | qubodup | 30.1 s | — (riserva: colpi puliti di lamiera) | https://freesound.org/people/qubodup/sounds/145122/ |
| 427979 | Short Whoosh, 13x | Kinoton | 14.3 s | — (riserva: 13 fruscii di bambù, più acuti) | https://freesound.org/people/Kinoton/sounds/427979/ |

### Come sono stati preparati

Script: `legno/strumenti/build_oggetti_camino.py` (numpy + ffmpeg). Uso: `python -I build_oggetti_camino.py <cartella assets/audio> [<uscita>]`, per esempio da `legno/strumenti/`: `python -I build_oggetti_camino.py ../..`. Lo script cerca gli originali nelle tre cartelle `originali/` e scrive in `legno/`, `fire/` e `bosco/` solo i sei prefissi qui sopra. Il file `manifest_oggetti_camino.json`, accanto allo script, elenca per ogni file la sorgente, il tratto, le modifiche, il picco, il LUFS e i controlli. Rilanciato, lo script rifà le stesse clip byte per byte. In sintesi:

- **colpi** (ciocchi, griglia): attacco trovato in automatico (primo campione sopra metà del picco locale), clip da 8 ms prima, finestra di 0,35–0,45 s con la coda naturale, poi una discesa esponenziale che abbassa il fondo. Lo script controlla che l'originale non sia saturato nel tratto e che non ci sia un secondo colpo nella coda;
- **gesti morbidi** (borsa, accendifuoco, soffi, fruscii dell'ascia): la clip parte 10 ms prima che il livello salga a 20–30 dB sotto il picco del gesto, poi passa-alto e dissolvenza finale lunga;
- **ascia**: bastoni agitati, rallentati a 0,85× per un suono più grave e pesante;
- **volume**: colpi e soffi a picco -3 dBFS, fruscii a -6 dBFS. Per non avere varianti molto più forti delle altre c'è un tetto di volume per prefisso (griglia -25, accendifuoco -26, soffio -24, ascia -27 LUFS): le clip che lo superano a picco pieno vengono abbassate fino al tetto, quindi il loro picco è più basso.

Nessuna registrazione è stata ascoltata da chi le ha preparate: sono state scelte con misure (inviluppo, bande, centroide, saturazione, attacco, coda). **Vale la pena ascoltarle**, a cominciare da `camino_soffio_01` e `_04` e da `griglia_tocco_04-05`.
