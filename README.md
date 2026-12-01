# Woodland: prototipo del banco da lavoro

Lavorazione libera del legno in prima persona, Godot 4.7 (GDScript, Forward+, Jolt).

## Avvio
Apri la cartella con Godot 4.7 e premi F5 (scena principale: `scenes/workbench.tscn`).

## Comandi
| Comando | Azione |
|---|---|
| Tasto sinistro | usa l'attrezzo |
| Tasto destro + trascina | ruota il pezzo |
| Alt + tasto sinistro + trascina | ruota il pezzo (comodo sul trackpad) |
| Maiusc + tasto destro (o Alt + Maiusc + sinistro) | sposta il pezzo |
| Trackpad: pizzico o due dita | avvicinati / allontanati (con Maiusc: sposta lo sguardo) |
| Pannello "Vista" a sinistra | allinea il pezzo: Sopra, Sotto, Davanti, Dietro, Sinistra, Destra, 3/4 |
| Tastierino 7 / 1 / 3 (Ctrl = opposta), 5 | le stesse viste, come in Blender |
| Frecce | ruota il pezzo a scatti di 15° (con Ctrl: 90°) |
| Maiusc + ← / → | gira il pezzo nel piano dello schermo (in piedi / sdraiato); con Ctrl: 90° |
| Pulsanti ‹ 90° / 90° › | come sopra, dal pannello "Vista" |
| P | visuale prospettica / ortogonale |
| V | sega: taglio verticale / orizzontale sullo schermo |
| Rotellina | avvicinati / allontanati |
| Tasto centrale o WASD | sposta lo sguardo |
| Q / E | gira il pezzo |
| 1-8 o clic sulle icone | cambia attrezzo |
| Z (tieni premuto) | riavvolgi: un passo, poi sempre più veloce (fino a 100 gesti). Non durante un gesto; i gesti che non tolgono legno non contano |
| T | grana della carta vetrata: grossa (spiana creste e gradini) / fine (liscia) |
| G | sagoma guida: spenta → visibile → visibile e protetta |
| M | forma da intagliare: cucchiaio, uovo, coniglietto (pezzo grezzo nuovo) |
| K / Ctrl+K | cronometro: avvia-pausa / azzera (anche con i pulsanti in alto) |
| 8 | raschietto (rifinitura) |
| Maiusc (tenuto) con coltello, sgorbia, due manici | passata sottile (0,6 / 1 / 0,8 mm) per gli ultimi millimetri |
| C | cucchiaio campione: la sagoma già intagliata nel legno, appoggiata sul banco a sinistra |
| F4 | qualità grafica: Bassa / Media / Alta |
| F6 | stile grafico (confronto): Attuale / Realistico neutro / Semi-realistico caldo / Stilizzato |
| Ctrl+Z | annulla |
| R | rimetti a posto pezzo e vista |
| N | nuovo pezzo grezzo |
| Canc | pulisci il tavolo |
| F3 / H | contatore prestazioni / aiuto |

Gesti: ascia = tieni premuto e rilascia; scalpello = clic; coltello e sgorbia = trascina;
sega = clicca sulla linea celeste e muovi il mouse avanti e indietro lungo la linea; carta vetrata = strofina.
La sega verticale scende dall'alto dello schermo; quella orizzontale (V) entra dal lato del pezzo più
vicino al cursore. In tutti e due i casi la lama avanza lungo la linea e taglia tutto lo spessore man
mano, quindi il solco che vedi è dritto fino in fondo.
Il piano della sega si blocca al clic e non segue il mouse (muovere il mouse fa solo segare). Se si
clicca mentre il pezzo sta ancora girando verso una vista, il taglio vale per la posa finale, quindi
resta dritto. Lasciando il tasto il cursore torna sul solco; ricliccando entro 3 mm dal solco la lama
riprende lo stesso taglio alla stessa profondità invece di aprirne uno nuovo accanto.
Mentre si sega si può girare il pezzo per guardare il taglio: tasto destro + trascina, oppure Alt
premuto (trackpad), frecce, Q/E o le viste. Il piano del taglio è attaccato al pezzo e gira con lui; da
qualunque angolazione un clic dentro il solco riprende il taglio. La linea celeste è sottile e
leggera, mentre si sega copre solo il tratto ancora da tagliare e sparisce quando il piano non è
visto di taglio.
Prova: `godot --path . -- --sega --shots=<cartella>`.

Coltello e due manici in vista ortogonale lavorano "come li vedi":
- vicino al contorno del pezzo (entro ~6 mm) la lama si appoggia sul profilo e lo rifila in linea
  retta di 2,2 mm per passata, per tutto lo spessore: il contorno che vedi è quello che tagli, così
  si seguono le linee a matita. Si può partire anche appena fuori dal legno;
- in mezzo a una faccia la lama si appoggia piatta sulla faccia rivolta verso di te e la spiana
  di 2,2 mm lungo il gesto.
In prospettiva (vista 3/4 o rotazione libera) il coltello è libero come prima.
Prova: `godot --path . -- --coltello --shots=<cartella>`.

Coltello e sgorbia mantengono la quota della passata: attraversano un solco vuoto senza
ricaderci e riprendono sulla cresta. Il piano della passata è quello medio della superficie
attorno al cursore (circa 6 mm), così un piccolo colpo sotto il cursore non lo storce.
Sulla lama cresce un solo ricciolo, che si stacca al rilascio, quando il filo esce nel
vuoto o quando diventa troppo lungo.

Anteprima del taglio (coltello e sgorbia): impronta della lama + freccia nella direzione
del taglio. Celeste = pronto, giallo = sta togliendo legno, grigio = la lama passa nel vuoto.
Il coltello taglia in linea retta: la direzione si blocca dopo 3 mm e la lama può solo
avanzare; per cambiare direzione si rilascia e si riparte.

Visuale ortogonale: le viste delle facce (Sopra, Davanti, ecc.) passano da sole in ortogonale,
senza prospettiva, come negli editor 3D: una linea dritta sullo schermo è dritta anche sul pezzo.
La vista 3/4, la rotazione libera con il tasto destro e R tornano in prospettiva; le frecce
(scatti di 15°) non cambiano la visuale. Con la sega selezionata una striscia celeste, larga
quanto il taglio, mostra dove scenderà la lama: in ortogonale è una riga verticale dritta.

La sagoma guida (`scripts/wood/guide_shapes.gd`, per ora un cucchiaio) si vede attraverso il
legno; in modalità "protetta" gli attrezzi tolgono solo il legno fuori dalla sagoma.
Con la sagoma accesa il legno è anche segnato "a matita", come farebbe un intagliatore:
- linea a matita grigio-grafite: la sagoma vista dall'alto (sulle facce sopra e sotto), il
  profilo di lato (sulle facce laterali) e, più avanti nel lavoro, il punto esatto dove la
  superficie incontra la forma finale. Il legno di scarto fuori dal contorno resta pulito;
- linee blu (curve di livello): quanto manca alla forma, una ogni 1,5 mm (più marcata ogni
  3 mm). Scavando la coppa gli anelli si stringono e spariscono;
- rosso pieno (l'unico rosso): si è scavato troppo, più di 1 mm dentro la forma;
- accanto al cursore: "mancano 4,5 mm", "sulla forma" oppure "troppo: 1,3 mm".

Coltello: il filo sta di traverso al taglio, la lama quasi coricata e il manico verso di te
(come nell'intaglio vero). Il piano del taglio ignora i punti oltre i bordi del pezzo, così
la lama non "salta" sul legno dietro.

A fine gesto le lamine di legno più sottili di circa 2 mm si staccano e diventano trucioli,
e un controllo in background fa cadere i pezzi rimasti isolati (prima succedeva solo con la sega).

Carta vetrata: smussa e spiana come lo strumento "ammorbidisci" di un editor di terreni, ma
segue la curva del pezzo e **non aggiunge mai legno**. Sotto la carta calcola una superficie
liscia (piano più curvatura) appoggiata sulle valli, come un tampone che tocca prima le creste,
e abbassa solo ciò che sporge: creste, gradini e faccette si spianano, la curva del manico e
della coppa resta, gli spigoli vivi si arrotondano. Dove è già liscio quasi non consuma.
La grana grossa spiana i segni grossi, la fine rifinisce le ondine.
Prova: `godot --path . -- --carta --shots=<cartella>` (solchi da sgorbia profondi 2 mm:
dislivello da 1,4 a 0,5 mm, zona liscia consumata di 0,05 mm, nessuna cella riempita).

## Forme
`scripts/wood/guide_shapes.gd`: cucchiaio, uovo sdraiato (60 × 40 mm) e coniglietto seduto
(alto 85 mm lungo il pezzo: si lavora con il pezzo in piedi). I segni a matita ci sono anche
sulle testate (vista di testa), per le forme lavorate in piedi.

## Raschietto (8)
Attrezzo di rifinitura: strofinando abbassa la superficie sotto di sé di un velo uniforme
(0,4 mm per passata, 0,15 mm con Maiusc, impronta di 12 mm) seguendo la curva, concava o
convessa. Serve per gli ultimi decimi dopo il coltello; tocca solo la faccia sotto la lama,
non il lato opposto di una parte sottile. Con la sagoma accesa l'impronta diventa rossa dove
consumeresti la forma.

## Coltello in ortogonale: taglia fino al cursore
Sul contorno il nuovo bordo passa dove clicchi: da 0,4 a 5 mm sotto il bordo (6 mm il due manici).
Lontano dalla linea si prendono fette grosse, vicino sottili; la linea dell'anteprima è il
contorno che resterà. Cliccando fuori dal legno resta la passata standard di 2,2 mm.

## Cronometro
In alto al centro (K avvia/pausa, Ctrl+K azzera): per misurare quanto ci si mette a intagliare una
forma e confrontarlo con la stima del giocatore automatico (obiettivo: uovo ~10 minuti,
cucchiaio e coniglietto 10-15).

## Anteprima: cosa lascerà la passata
Con la sagoma accesa coltello, sgorbia e due manici prevedono quanto legno resterà sopra la forma
dopo la passata, guardando tutta la fetta che la lama porta via (anche sopra la lama, ai lati e
1 mm avanti) e la linea dritta su cui scorre davvero il coltello. Celeste = va bene, arancio =
ultima passata, rosso = andresti oltre la forma di più di 1 mm; accanto al cursore compare
"questa passata va oltre di X mm". La carta vetrata dice "qui consumi la forma".

## Tolleranza
Una sola tolleranza per anteprime, scritte e segni sul legno (`TOL_ON` / `TOL_OVER` in
`wood_piece.gd`): sei "sulla forma" se resta al massimo 0,6 mm di legno sopra la forma o se
hai scavato al massimo 1 mm dentro. Il rosso compare solo oltre 1 mm. È un gioco rilassato:
i decimi di millimetro che a occhio non si vedono non contano. `surface_report()` riporta
`entro_tolleranza_pct`, la parte di superficie "sulla forma" per il gioco.

## Misure e analisi
`surface_report()` misura la superficie vera (punto di superficie interpolato su ogni spigolo
della griglia, distanza dalla forma matematica). `godot --path . -- --analisi` mostra il limite
della rappresentazione: un pezzo intagliato alla perfezione ha errore 0,004-0,009 mm, quindi la
griglia SDF da 1,5 mm non è un limite. (Le vecchie misure "scarto" ed "entro 0,75 mm" si leggono
sui nodi della griglia e premiano chi lascia legno: vanno guardate con cautela.)
Prova del giocatore attento (si ferma sul rosso, passate sottili per gli ultimi mm):
`godot --path . -- --spoon --orto --forma=uovo|coniglietto|cucchiaio --shots=<cartella>`
(`--distratto` = il comportamento di prima, che non guarda l'anteprima).

## Stili grafici a confronto (F6)
F6 (nella casetta, anche al banco, e nel banco da solo) passa tra quattro "look" per scegliere a
occhio, sul proprio computer, la direzione grafica:
- **Attuale**: tutto procedurale, esattamente come prima (è lo stile di partenza);
- **Realistico neutro**: le foto CC0 di `assets/textures/` (Poly Haven) a piena forza su
  pavimento, tavolo, tronchi delle pareti, pietre del camino e corteccia del pezzo grezzo; luci
  più bianche (~5000 K), niente viraggio;
- **Semi-realistico caldo** (quello consigliato): le stesse foto ma addomesticate (rilievo più
  morbido, tinta avvicinata a quella procedurale senza scurire, corteccia senza il verde del
  muschio, tavolo con un po' del miele procedurale sotto la foto), lanterna e lume caldi
  (~2700-2900 K), Sole dorato, viraggio caldo leggero, un filo di bagliore e di nebbia (la nebbia
  solo in qualità Alta);
- **Stilizzato**: niente foto, colori più piatti e morbidi, meno rilievo e meno nodi, un po' più
  di luce ambiente (i neri restano).

Restano procedurali in tutti gli stili i ciocchi del camino e la legna che brucia, il tappeto,
la stoffa e gli oggetti (vasetti, libri, ferro): il confronto riguarda assi, pareti, pietre e il
pezzo sul banco. In qualità Bassa le foto danno solo il colore (niente normal map né AO/rugosità:
una lettura per pixel invece di tre); la prima volta che si passa a uno stile con le foto
c'è un attimo di attesa mentre si caricano.

Il legno intagliato dentro resta sempre procedurale: la foto della corteccia va solo sulla
superficie esterna del pezzo grezzo, nei due stili realistici. Lo stile cambia solo colori,
intensità e texture: occlusione ambientale, nebbia e bagliore restano accesi o spenti dalla
qualità (F4). Con `--look=N` (0-3) si parte da uno stile diverso.
Foto di confronto: `godot --path . res://scenes/cabin.tscn -- --looks --shots=<cartella>` salva per
ogni stile la stanza (`look0_a_casetta.png` ...), il camino acceso, il pezzo grezzo al banco e lo
stesso pezzo dopo qualche passata; `godot --path . res://scenes/workbench.tscn -- --looks --shots=<cartella>`
fa solo le foto del banco. Alla fine controlla che lo stile 0 rimetta tutto com'era.

## Come è fatto
- `scripts/wood/wood_piece.gd`: il pezzo è una griglia SDF (celle da 1,5 mm). Gli attrezzi tolgono
  materiale; si ricalcolano solo i blocchetti toccati, sui thread. Dopo un taglio di sega un controllo
  in background trova le parti staccate, che diventano ritagli (`offcut.gd`).
- `scripts/wood/surface_nets.gd`: trasforma la griglia in triangoli. È la parte da portare in C++
  se il contatore lo chiederà.
- `shaders/wood_grain.gdshader`: venatura volumetrica (anelli, alburno, corteccia, fibre) calcolata
  dalla posizione 3D: ogni taglio mostra la venatura giusta, senza texture.
- `scripts/tools/tool_controller.gd`: gesti e modelli degli attrezzi.
- `scripts/fx/chip_system.gd`: trucioli con la fisica, poi "congelati" in MultiMesh quando si fermano.
- `scripts/ui/hud.gd`: barra degli attrezzi e contatore dei millisecondi.
- `scripts/level/look_presets.gd`: gli stili grafici (F6). Trova ambienti, luci (non quelle del
  fuoco) e materiali di assi, tronchi, pietre e legno del pezzo, ricorda i valori di partenza e
  imposta i parametri `detail_*` / `bark_*` / `stylize` degli shader; carica le foto una volta sola
  e calcola il viraggio caldo come piccola LUT 3D.

Sgorbia: segue la superficie com'era all'inizio della passata (non sprofonda nel solco che
sta scavando) e scava sempre con lo stesso angolo; ogni passata toglie ~3 mm, entrando piano.
Coltello a due manici (7): come il coltello ma con lama da 36 mm e 3 mm di presa, per sgrossare.

## Cucchiaio campione
Con C compare sul banco il cucchiaio finito, ricavato direttamente dalla sagoma (legno del
pezzo grezzo ∩ sagoma), con la stessa venatura. Serve per confrontare forma e proporzioni.
`godot --path . -- --campione --shots=<cartella>` lo fotografa da più lati.

## Prova del cucchiaio
`godot --path . -- --spoon --shots=<cartella>`: un giocatore automatico intaglia il cucchiaio
della sagoma (solo visibile, non protetta) con tutti gli attrezzi, salva le foto e stampa quanto
del cucchiaio è intatto, quanto legno in eccesso resta e una stima del tempo per un giocatore.
Con `--orto` dopo la sega rifila contorno (vista Sopra) e profilo (vista Davanti) con il coltello in
ortogonale, come un giocatore che segue le linee a matita; con `--solo-sega` si ferma dopo la sega.

## Test automatico
`godot --path . -- --autotest --shots=<cartella>` usa tutti gli attrezzi da solo, salva degli screenshot
e stampa i tempi. Con `--perf` confronta il costo per frame in diverse configurazioni.

## Da fare più avanti
- Camino (dopo il prototipo del legno): bruciare i pezzi intagliati che non piacciono.
  Serve interazione con l'ambiente: raccogliere gli oggetti, portarli in giro e lasciarli
  cadere (per esempio nel camino). I ritagli (`offcut.gd`) hanno già la loro griglia SDF.

## Note sulla fisica
Il pezzo e i trucioli sono di pochi millimetri: in `project.godot` le impostazioni di Jolt
(`penetration_slop`, `speculative_contact_distance`) sono ridotte alla scala dei millimetri.
Con i valori predefiniti (2 cm) i trucioli facevano crollare il frame rate.

## Casetta e camino
Ora la scena principale è `scenes/cabin.tscn`: una casetta di tronchi la sera, con il banco
e un camino. `scenes/workbench.tscn` si apre ancora da sola, come prima.

**A piedi**: WASD cammina, Maiusc corre, il mouse guarda. Con il mirino sul banco, sul camino
o sulla sedia, E entra. F accende il fuoco guardando il camino. Esc libera il mouse (un clic lo
riprende), F3 prestazioni, F4 qualità, F6 stile grafico.

**Banco**: tutto come prima. Esc torna nella stanza.

**Camino** (cursore libero):
- clic sulla sacca: prendi un ciocco (Maiusc: legnetti). Trascina un ciocco per spostarlo; un
  clic breve lo tiene in mano e il clic dopo lo posa piano;
- rotella o Q/E lo girano, Maiusc+rotella lo inclina, R lo raddrizza;
- tasto destro: lo lasci, o lo rimetti nella sacca se sei vicino; Spazio lo lancia piano;
- Alt+clic (o rotella premuta): attizzatoio, anche sulle braci;
- F accende (diavolina sotto il pezzo più basso e sottile), 1-4 tempo x1/x3/x10/x30,
  H aiuti, tasto destro trascinato per guardarti intorno, Esc per tornare a camminare.

**Seduto**: il mouse guarda (entro un certo angolo). F accende, 1-4 cambia il tempo, E o Esc
ti alza.

### Cosa simula
- **Ciocchi**: tondi, mezzi, quarti, nodosi e legnetti di faggio, quercia, betulla e abete,
  con umidità diverse. Ognuno ha una forma SDF e toppe di superficie (tratti da 4 cm × 8 settori)
  con temperatura, acqua, gas di pirolisi, spessore del carbone, cenere e fiamma.
- **Bilancio di calore** (`combustion.gd`):
  - irraggiamento fra i ciocchi con fattori di vista, fiamme che salgono e scaldano chi sta
    sopra, braci sotto, pareti del focolare che si scaldano;
  - accensione pilotata a ~330 °C, la legna umida resta a 100 °C finché non asciuga;
  - il carbone isola e rallenta le fiamme, poi brucia come brace e diventa cenere.
- **Comportamenti che ne nascono**: un ciocco da solo si spegne, due o tre vicini (meglio uno di
  traverso sopra) si tengono accesi. I ciocchi si consumano, si spaccano e crollano, e il carbone
  cade nel letto di braci, che riaccende la legna nuova. Scoppiettii, sfrigolii e scintille
  vengono dagli eventi del modello.
- **Fiamme**: fluido sulla scheda video (compute shader: galleggiamento, vortici, combustione con
  l'ossigeno, i ciocchi come ostacoli), disegnato con raymarching e colore di corpo nero. Senza
  RenderingDevice (Compatibility o headless) si usano particelle.
- Il tempo: 1 s di gioco a x1 vale 6 s di fuoco vero; un fuoco ben fatto dura una decina di
  minuti a x1.

### Prove
- `godot --path . -- --casetta --shots=<cartella>`: giro della casetta, banco, camino, sedia,
  costi per qualità.
- `godot --path . -- --camino --shots=<cartella> [--tempo=10]`: catasta dalla sacca, accensione,
  foto dalla postazione e dalla sedia, stato del fuoco stampato.
- `godot --headless --path . res://scenes/tests/fire_model_test.tscn --fixed-fps 60 -- --scenario=three_logs`:
  il modello di combustione da solo. Scenari: `lone_log`, `three_logs`, `kindling_teepee`,
  `wet_log`, `embers_relight`, `collapse`, `perf`.
- `godot --headless --path . res://scenes/tests/fire_integ_test.tscn --fixed-fps 60 -- --catasta=incrociata --tempo=10`:
  il camino vero senza finestra, con lo stato di ogni ciocco.
- Altre scene di prova in `scenes/tests/fire_*.tscn`: fluido, aspetto del legno, postazione.
- Qualsiasi altro flag (`--views`, `--spoon`, ...) porta subito al banco, come prima.

### File
- `scripts/level/`: casetta, giocatore, HUD e costruzione delle pareti.
- `scripts/fire/`: `fireplace.gd` e `fire_station.gd` (camino e interazione),
  `hearth_builder.gd`, `log_bag.gd`, `log_factory.gd` e `firewood.gd` (i ciocchi),
  `combustion.gd`, `ember_bed.gd`, `fire_sim.gd` (fluido), `fire_fx.gd` e `fire_audio.gd`
  (luce, scintille, suoni registrati con quelli sintetizzati come riserva),
  `bark_textures.gd` (corteccia fotografica e differenze del legno interno).
- `shaders/fire/`: kernel `sim_*.glsl`, `fire_volume`, legno che brucia, braci, pietra, sacca.
- `shaders/level/`: pareti, cielo, tappeto.

### Texture e suoni: da dove vengono
Tutto CC0, l'elenco completo è in `CREDITS.md`.
- Cortecce dei ciocchi: `assets/textures/ciocchi/LEGGIMI.md` (faggio ambientCG Bark005, quercia
  Poly Haven jolcham_oak_bark_01, betulla cgbookcase Birch Bark 01, abete ambientCG Bark014).
  Si vedono solo negli stili realistici (F6), come la corteccia del pezzo sul banco.
- Texture della casetta e del banco: `assets/textures/LEGGIMI.md`.
- Suoni del camino: `assets/audio/fire/LEGGIMI.md` (15 registrazioni Freesound, con link, autore
  e tagli di ogni file; gli originali sono in `assets/audio/fire/originali/`).
- Suoni del banco e degli oggetti del camino (sacco, ciocchi, griglia, accendifuoco):
  `assets/audio/legno/LEGGIMI.md`. Passi (legno in casa; fuori foglie, erba, terra, fango,
  ghiaia, roccia, acqua secondo la texture del terreno): `assets/audio/passi/LEGGIMI.md`.
  Tutte registrazioni Freesound CC0: nessun suono è più generato via codice, tranne le riserve
  di `fire_audio.gd` che non suonano finché ci sono i file.

### Da fare (camino)
Rimandato su richiesta, da riprendere:
- **Verifica finale** del movimento nuovo delle fiamme (rumore che evolve, aria della stanza):
  a tutte le qualità e a x1/x10/x30, nella casetta. Prova: `scripts/tests/fire_motion_test.gd`
  (`--mirror`, `--real`). Se le lingue sembrano più sottili: `vorticity` da 16 a ~20 in `fire_sim.gd`.
- **Suoni**: ascoltati e approvati per ora, controllo completo alla fine. Ricontrollare le licenze
  sulle pagine Freesound. L'attizzatoio ancora non suona quando si attizza (va collegato in
  `fire_station.gd`); il suono di accensione ora c'è (`camino_soffio_*.wav`), il suo volume in `fire_audio.gd` era tarato sul sintetico: da ascoltare.
  Peso: ~26 MB di WAV + 31 MB di originali (si possono convertire in OGG).
- **Brace nei ciocchi**: manca una fase affidabile in cui il ciocco resta intero e cova; oggi il
  carbone cade nel letto di braci.
- **Cedimento**: la prova `collapse` riesce 2 volte su 4.
- **Catasta**: il fuoco dipende molto dalla disposizione (quella incrociata va sempre).
- **Lanci**: un legnetto lanciato contro il ferro della griglia a volte entra di qualche mm.
- **Sacca**: mostra sempre gli stessi 5 ciocchi e non cambia quando ne prendi uno; decidere se
  deve mostrare i ciocchi veri e avere una quantità limitata.
- **Scarti del banco nel camino**: prendere i ritagli e i pezzi intagliati e bruciarli
  (servono raccogliere, portare e lasciare cadere; i ritagli hanno già la loro griglia SDF).
- **Prestazioni**: in qualità Alta la scheda video arriva a ~21 ms; le mesh dei ciocchi che si
  consumano sono ancora costruite sul thread principale.
