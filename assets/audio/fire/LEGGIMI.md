# Suoni del camino

Registrazioni vere di camini e fuochi di legna, scaricate da [Freesound](https://freesound.org).
**Tutte sono CC0 (pubblico dominio)**: si possono usare, modificare e vendere senza
chiedere niente e senza obbligo di citare l'autore. La licenza è stata controllata sulla
pagina di ciascun suono il 25/11/2026. Gli autori sono citati lo stesso, per cortesia,
qui e in `CREDITS.md`.

I file sono le anteprime pubbliche ad alta qualità di Freesound (OGG Vorbis ~192 kbps):
l'originale a piena qualità (WAV/FLAC) richiede un account. Se un suono ti piace e vuoi
rifarlo meglio, accedi a Freesound e scarica l'originale dalla stessa pagina.

## Come li usa il gioco

`scripts/fire/fire_audio.gd` carica da solo tutti i file di questa cartella che
iniziano con uno dei prefissi qui sotto (in ordine alfabetico, qualsiasi numero di
varianti). Se un gruppo non ha file, usa il suono sintetizzato in codice di prima.

| Prefisso | Quando suona |
|---|---|
| `camino_loop_calmo_` | letto continuo, entra appena c'è fiamma e cala un po' quando il fuoco si fa vivo (ne sceglie uno a caso per camino) |
| `camino_loop_vivo_` | letto continuo, cresce con la potenza del fuoco (rombo del tiraggio) |
| `camino_crepitio_` | crepitii brevi a caso (Poisson), più fitti col fuoco vivo e con l'abete |
| `camino_scoppio_` | evento `pop` della combustione (scoppi di resina/vapore); un po' anche nei crolli |
| `camino_sfrigolio_loop_` | loop del vapore: sale a ogni evento `hiss` (legna umida) e si spegne in ~1 s |
| `camino_sfrigolio_` | sfrigolii brevi su alcuni eventi `hiss` e quando una fiamma si spegne |
| `camino_crollo_` | evento `collapse` (un ciocco che crolla o si assesta) |
| `camino_brace_` | ticchettii radi delle braci quando le fiamme calano |
| `camino_attizzatoio_` | evento `stir` (attizzatoio) |
| `camino_soffio_` | evento `ignite`: il "vuff" quando il fuoco prende (4 file, preparati con i suoni del banco: vedi `assets/audio/legno/LEGGIMI.md`) |

Regole del codice: tono a caso ±6%, volume a caso, piccolo spostamento della
posizione, mai lo stesso file due volte di fila, al massimo 10 voci insieme.
I letti partono da un punto a caso del file e si alternano in dissolvenza; a fuoco
spento resta solo qualche ticchettio delle braci. Volume generale: proprietà
`volume_db` del nodo FireAudio; i livelli dei singoli gruppi sono le costanti
`BED_CALM_DB`, `BED_LIVE_DB`, `HISS_DB` e i numeri in `_on_event()`.

## I file

Formato di tutti: WAV PCM 16 bit, 44,1 kHz, mono (in 3D il motore fa da solo lo
stereo). Godot li importa compressi QOA (circa 5 volte più piccoli).

### Letti in loop

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `camino_loop_calmo_01.wav` | 90.00 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) di BonnyOrbit, 8–100 s | mono, passa-alto 35 Hz, tratto 8-100 s, anello con dissolvenza incrociata di 2 s, volume percepito -32 dB(A) FS, limitatore a -1 dBFS |
| `camino_loop_calmo_02.wav` | 90.00 s | [800660](https://freesound.org/people/Sadiquecat/sounds/800660/) di Sadiquecat, 20–112 s | mono, passa-alto 40 Hz, tratto 20-112 s, anello con dissolvenza incrociata di 2 s, volume percepito -32 dB(A) FS, limitatore a -1 dBFS |
| `camino_loop_vivo_01.wav` | 90.00 s | [496130](https://freesound.org/people/petebuchwald/sounds/496130/) di petebuchwald, 30–122 s | mono, passa-alto 30 Hz, tratto 30-122 s, anello con dissolvenza incrociata di 2 s, volume percepito -31 dB(A) FS, limitatore a -1 dBFS |

### Vapore

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `camino_sfrigolio_loop_01.wav` | 11.00 s | [213802](https://freesound.org/people/laribum/sounds/213802/) di laribum, 0–12.5 s | mono, passa-alto 900 Hz (tolto il rombo), anello con dissolvenza di 1,5 s, volume percepito -30 dB(A) FS |
| `camino_sfrigolio_01.wav` | 4.75 s | [870180](https://freesound.org/people/bassimat/sounds/870180/) di bassimat, 0.15–4.9 s | mono, tratto 0,15-4,9 s, passa-alto 250 Hz, dissolvenza finale 0,6 s, picco -3 dBFS |
| `camino_sfrigolio_02.wav` | 2.20 s | [660297](https://freesound.org/people/Ambient-X/sounds/660297/) di Ambient-X, 15.35–17.55 s | mono, tratto 15.35-17.55 s, passa-alto 1 kHz, dissolvenze 150/500 ms, picco -3 dBFS |
| `camino_sfrigolio_03.wav` | 2.20 s | [660297](https://freesound.org/people/Ambient-X/sounds/660297/) di Ambient-X, 18.5–20.7 s | mono, tratto 18.50-20.70 s, passa-alto 1 kHz, dissolvenze 150/500 ms, picco -3 dBFS |

### Scoppi

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `camino_scoppio_01.wav` | 0.45 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) di cribbler, 28.47–28.92 s | mono, colpo a 28.476 s, finestra 450 ms, passa-alto 120 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |
| `camino_scoppio_02.wav` | 0.45 s | [418274](https://freesound.org/people/29chaza/sounds/418274/) di 29chaza, 14.935–15.385 s | mono, colpo a 14.941 s, finestra 450 ms, passa-alto 150 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |
| `camino_scoppio_03.wav` | 0.45 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) di 16FThumaF, 91.643–92.093 s | mono, colpo a 91.649 s, finestra 450 ms, passa-alto 150 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |
| `camino_scoppio_04.wav` | 0.45 s | [138018](https://freesound.org/people/martats/sounds/138018/) di martats, 16.002–16.452 s | mono, colpo a 16.008 s, finestra 450 ms, passa-alto 150 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |
| `camino_scoppio_05.wav` | 0.45 s | [220786](https://freesound.org/people/mltrig/sounds/220786/) di mltrig, 32.16–32.61 s | mono, colpo a 32.166 s, finestra 450 ms, passa-alto 150 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |
| `camino_scoppio_06.wav` | 0.45 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) di cribbler, 8.055–8.505 s | mono, colpo a 8.061 s, finestra 450 ms, passa-alto 120 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |
| `camino_scoppio_07.wav` | 0.45 s | [418274](https://freesound.org/people/29chaza/sounds/418274/) di 29chaza, 0.549–0.999 s | mono, colpo a 0.555 s, finestra 450 ms, passa-alto 150 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |
| `camino_scoppio_08.wav` | 0.45 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) di 16FThumaF, 84.902–85.352 s | mono, colpo a 84.908 s, finestra 450 ms, passa-alto 150 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |
| `camino_scoppio_09.wav` | 0.45 s | [220786](https://freesound.org/people/mltrig/sounds/220786/) di mltrig, 22.884–23.334 s | mono, colpo a 22.890 s, finestra 450 ms, passa-alto 150 Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS |

### Crepitii

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `camino_crepitio_01.wav` | 0.18 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) di cribbler, 2.161–2.341 s | mono, colpo a 2.167 s, finestra 180 ms, passa-alto 120 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_02.wav` | 0.18 s | [418274](https://freesound.org/people/29chaza/sounds/418274/) di 29chaza, 9.914–10.094 s | mono, colpo a 9.920 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_03.wav` | 0.18 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) di 16FThumaF, 98.992–99.172 s | mono, colpo a 98.998 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_04.wav` | 0.18 s | [138018](https://freesound.org/people/martats/sounds/138018/) di martats, 107.97–108.15 s | mono, colpo a 107.976 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_05.wav` | 0.18 s | [220786](https://freesound.org/people/mltrig/sounds/220786/) di mltrig, 18.652–18.832 s | mono, colpo a 18.658 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_06.wav` | 0.18 s | [563766](https://freesound.org/people/florianreichelt/sounds/563766/) di florianreichelt, 38.054–38.234 s | mono, colpo a 38.060 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_07.wav` | 0.18 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) di cribbler, 32.342–32.522 s | mono, colpo a 32.348 s, finestra 180 ms, passa-alto 120 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_08.wav` | 0.18 s | [418274](https://freesound.org/people/29chaza/sounds/418274/) di 29chaza, 10.67–10.85 s | mono, colpo a 10.676 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_09.wav` | 0.18 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) di 16FThumaF, 95.722–95.902 s | mono, colpo a 95.728 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_10.wav` | 0.18 s | [138018](https://freesound.org/people/martats/sounds/138018/) di martats, 99.306–99.486 s | mono, colpo a 99.312 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_11.wav` | 0.18 s | [592380](https://freesound.org/people/cribbler/sounds/592380/) di cribbler, 6.283–6.463 s | mono, colpo a 6.289 s, finestra 180 ms, passa-alto 120 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |
| `camino_crepitio_12.wav` | 0.18 s | [499032](https://freesound.org/people/16FThumaF/sounds/499032/) di 16FThumaF, 80.466–80.646 s | mono, colpo a 80.472 s, finestra 180 ms, passa-alto 150 Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS |

### Braci

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `camino_brace_01.wav` | 0.05 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) di BonnyOrbit, 68.857–68.907 s | mono, colpo a 68.860 s, passa-alto 2,5 kHz, dissolvenze 2/20 ms, picco -3 dBFS |
| `camino_brace_02.wav` | 0.05 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) di BonnyOrbit, 88.058–88.108 s | mono, colpo a 88.061 s, passa-alto 2,5 kHz, dissolvenze 2/20 ms, picco -3 dBFS |
| `camino_brace_03.wav` | 0.05 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) di BonnyOrbit, 102.554–102.604 s | mono, colpo a 102.557 s, passa-alto 2,5 kHz, dissolvenze 2/20 ms, picco -3 dBFS |
| `camino_brace_04.wav` | 0.07 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) di BonnyOrbit, 81.226–81.301 s | mono, colpo a 81.229 s, passa-alto 2,5 kHz, dissolvenze 2/20 ms, picco -3 dBFS |
| `camino_brace_05.wav` | 0.07 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) di BonnyOrbit, 107.267–107.337 s | mono, colpo a 107.270 s, passa-alto 2,5 kHz, dissolvenze 2/20 ms, picco -3 dBFS |
| `camino_brace_06.wav` | 0.05 s | [484338](https://freesound.org/people/BonnyOrbit/sounds/484338/) di BonnyOrbit, 75.131–75.181 s | mono, colpo a 75.134 s, passa-alto 2,5 kHz, dissolvenze 2/20 ms, picco -3 dBFS |

### Crolli

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `camino_crollo_01.wav` | 1.00 s | [681416](https://freesound.org/people/ventousawins/sounds/681416/) di ventousawins, 6.524–7.524 s | mono, colpo a 6.532 s, passa-alto 45 Hz, dissolvenza finale 250 ms, picco -2 dBFS |
| `camino_crollo_02.wav` | 1.00 s | [681416](https://freesound.org/people/ventousawins/sounds/681416/) di ventousawins, 3.202–4.202 s | mono, colpo a 3.210 s, passa-alto 45 Hz, dissolvenza finale 250 ms, picco -2 dBFS |
| `camino_crollo_03.wav` | 1.41 s | [734628](https://freesound.org/people/Vrymaa/sounds/734628/) di Vrymaa, 10.028–11.435 s | mono, colpo a 10.036 s, passa-alto 45 Hz, dissolvenza finale 250 ms, picco -2 dBFS |
| `camino_crollo_04.wav` | 1.41 s | [734628](https://freesound.org/people/Vrymaa/sounds/734628/) di Vrymaa, 8.17–9.577 s | mono, colpo a 8.178 s, passa-alto 45 Hz, dissolvenza finale 250 ms, picco -2 dBFS |

### Attizzatoio

| File | Durata | Sorgente (autore, tratto usato) | Modifiche |
|---|---|---|---|
| `camino_attizzatoio_01.wav` | 1.30 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) di ninjaotter, 10.15–11.45 s | mono, tratto 10.15-11.45 s, passa-alto 80 Hz, dissolvenze 10/150 ms, picco -3 dBFS |
| `camino_attizzatoio_02.wav` | 1.20 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) di ninjaotter, 21.1–22.3 s | mono, tratto 21.1-22.3 s, passa-alto 80 Hz, dissolvenze 10/150 ms, picco -3 dBFS |
| `camino_attizzatoio_03.wav` | 1.35 s | [423288](https://freesound.org/people/ninjaotter/sounds/423288/) di ninjaotter, 32.85–34.2 s | mono, tratto 32.85-34.2 s, passa-alto 80 Hz, dissolvenze 10/150 ms, picco -3 dBFS |

Licenza di tutte le sorgenti: [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

## Le registrazioni originali

In `originali/` ci sono le anteprime scaricate, intere e non toccate, con il numero
Freesound nel nome (Godot non le importa: c'è un file `.gdignore`). Servono per
ritagliare di nuovo un suono in Audacity.

| Numero | Titolo | Autore | Durata | Campionamento originale | Pagina |
|---|---|---|---|---|---|
| 484338 | Fireplace crackling wood little flame.wav | BonnyOrbit | 124.2 s | 48000 Hz | https://freesound.org/people/BonnyOrbit/sounds/484338/ |
| 800660 | Inside fireplace (Crackling) | Sadiquecat | 169.6 s | 48000 Hz | https://freesound.org/people/Sadiquecat/sounds/800660/ |
| 496130 | Fireplace for Six Minutes (Stereo) | petebuchwald | 369.5 s | 44100 Hz | https://freesound.org/people/petebuchwald/sounds/496130/ |
| 213802 | burning-fire-steam.wav | laribum | 12.5 s | 44100 Hz | https://freesound.org/people/laribum/sounds/213802/ |
| 870180 | Water Poured onto a Burning Fireplace – Hissing Steam and Sizzling Embers | bassimat | 15.4 s | 48000 Hz | https://freesound.org/people/bassimat/sounds/870180/ |
| 660297 | Campfire deer camp - hot air leaking from wet wood - part 3.wav | Ambient-X | 37.8 s | 44100 Hz | https://freesound.org/people/Ambient-X/sounds/660297/ |
| 592380 | Fireplace snappy | cribbler | 36.2 s | 48000 Hz | https://freesound.org/people/cribbler/sounds/592380/ |
| 418274 | Fire_Wood_Crackle_Dry.WAV | 29chaza | 18 s | 44100 Hz | https://freesound.org/people/29chaza/sounds/418274/ |
| 499032 | 13_Fire in fireplace.wav | 16FThumaF | 102.8 s | 48000 Hz | https://freesound.org/people/16FThumaF/sounds/499032/ |
| 138018 | fireplace | martats | 170.7 s | 44100 Hz | https://freesound.org/people/martats/sounds/138018/ |
| 220786 | Fire with wet wood.wav | mltrig | 33.8 s | 48000 Hz | https://freesound.org/people/mltrig/sounds/220786/ |
| 563766 | fire crackles | florianreichelt | 50.9 s | 48000 Hz | https://freesound.org/people/florianreichelt/sounds/563766/ |
| 681416 | wooden log drop | ventousawins | 7.8 s | 44100 Hz | https://freesound.org/people/ventousawins/sounds/681416/ |
| 734628 | Wood logs - woodshed | Vrymaa | 15.8 s | 44100 Hz | https://freesound.org/people/Vrymaa/sounds/734628/ |
| 423288 | Fire Iron, Poking Wood, Fireplace, Indoors, Clanging metal | ninjaotter | 62.9 s | 48000 Hz | https://freesound.org/people/ninjaotter/sounds/423288/ |

## Come modificarli con Audacity

1. Apri il file `camino_....wav` (o l'originale in `originali/` se vuoi ritagliare un altro pezzo).
2. Modifica. Per i letti in loop: lascia inizio e fine "morbidi" (vedi sotto).
3. **File → Esporta audio**, stesso nome e stessa cartella, sovrascrivendo:
   - formato *WAV (Microsoft)*, codifica *Signed 16-bit PCM*, 44100 Hz;
   - mono va benissimo (Tracce → Mix → Mix stereo in mono, se serve).
   - In alternativa *OGG Vorbis* qualità 5-6 con lo stesso nome base (`.ogg`): il gioco
     legge anche quelli. Togli però il `.wav` con lo stesso nome, se no li carica entrambi.
4. Torna nell'editor di Godot: reimporta da solo. Fatto.

Consigli:

- **Nomi**: il prefisso decide il ruolo. Per aggiungere una variante basta un nuovo
  numero (`camino_scoppio_10.wav`); per toglierne una, cancella il file e il suo `.import`.
- **Volume**: i suoni brevi sono normalizzati a picco -3 dBFS, i crolli a -2 dBFS, i letti a
  un volume percepito simile tra loro con i picchi sotto -1 dBFS. Se cambi il volume di un
  file, tienilo vicino a questi valori; per il mix generale è meglio toccare le costanti
  nel codice o `volume_db`.
- **Loop senza clic**: i quattro file `..._loop_...` sono già chiusi ad anello (la coda
  sfuma nell'inizio con 2 s di dissolvenza incrociata). Se li accorci in Audacity, rifai
  la chiusura: copia gli ultimi 2 s, cancellali, incollali in una nuova traccia all'inizio,
  e fai *Effetti → Dissolvenza in uscita* su quelli e *Dissolvenza in entrata* sull'inizio
  originale; poi mixa. Oppure rilancia lo script (sotto).
- Il loop è attivato nel `.import` (`edit/loop_mode=2`, "Forward") e comunque anche dal
  codice. Se aggiungi un nuovo letto `..._loop_...` funziona anche senza toccare il `.import`.
- Per i suoni brevi, se senti la compressione QOA sui transitori, nell'editor seleziona il
  file → pannello Importa → *Compress Mode: Disabled* → Reimporta.

## Come sono stati preparati (rifarli da capo)

In `strumenti/` c'è lo script Python che li ha creati dagli originali (`build.py`, con
`audtools.py` e `analyze.py`; serve numpy e ffmpeg). `manifest.json` elenca, per ogni
file, sorgente, tratto e modifiche. Riassunto:

- tutto mono, 44,1 kHz, filtro passa-alto per togliere rombi del microfono/vento;
- **letti**: 90 s presi dalla parte più regolare, chiusi ad anello con dissolvenza
  incrociata di 2 s a potenza costante, volume percepito pareggiato (pesatura A), e un
  limitatore che abbassa di qualche dB solo i pochi crepitii più forti (picchi a -1 dBFS):
  gli scoppi "veri", con tutta la loro forza, arrivano dai file singoli;
- **scoppi e crepitii**: trovati in automatico come colpi netti sopra il fondo, scartati
  quelli saturati nell'originale e quelli con un secondo colpo nella coda; finestra di
  450 ms (scoppi, con la coda di scintille) o 180 ms (crepitii), poi una discesa
  esponenziale che abbassa il fruscio del letto registrato sotto il colpo;
- **braci**: i crepitii più piccoli e secchi del fuoco quasi spento, solo gli acuti (>2,5 kHz);
- **sfrigolio**: il loop dal vapore di 213802 (solo gli acuti), gli sbuffi brevi dalle
  finestre di 660297 dove il fruscio è più forte e continuo, più l'acqua sul fuoco di 870180;
- **crolli**: tonfi di ciocchi (681416) e di legna su legna (734628), 1-1,4 s con la coda;
- **attizzatoio**: tre tratti di 423288 dove si sente il ferro che smuove ciocchi bruciati
  (scelti dove il suono non è "metallico": il resto del file ha colpi su metallo).

Nessuna registrazione è stata ascoltata da chi li ha preparati (sono stati scelti e
controllati con misure: picco, RMS, saturazione, offset, giunzione dei loop, spettro):
**vale la pena ascoltarli** e sostituire quelli che non convincono.
