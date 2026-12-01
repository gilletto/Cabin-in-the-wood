# La bottega del falegname · Camino e banco da intaglio in Godot 4.7

[Il camino](#come-cambia-il-fuoco) · [Il banco da intaglio](#il-banco-da-intaglio)

Il giocatore porta la legna nella casetta, appoggia un pezzo nel focolare e si siede a guardarlo bruciare. Dalla sedia deve poter riconoscere il ciocco appena aggiunto, vedere quale estremità prende fuoco e seguire il suo consumo fino alle braci. Un nodo o un segno di sgorbia lo rende riconoscibile anche quando comincia ad annerire.

## Come cambia il fuoco

Dividere idealmente ogni ciocco in tre zone, le due estremità e il centro. Per ciascuna conservare due valori distinti, **calore** e **combustibile residuo**. La vicinanza alla brace o a un altro pezzo acceso scalda la zona esposta. Durante la combustione quella zona perde materiale. Il calore scende più lentamente, così la brace rimane visibile anche dopo che la fiamma si è abbassata.

| Momento | Cosa vede il giocatore | Come renderlo in Godot |
|---|---|---|
| Accensione | L’estremità appoggiata sulla brace scurisce per prima. Una piccola fiamma si fa strada nella fessura tra i ciocchi. | Posizionare pochi emettitori `GPUParticles3D` nelle zone calde. Un flipbook, una sequenza di fotogrammi su una texture, dà forma alle lingue di fuoco. Variare fase iniziale, altezza e durata. |
| Carbonizzazione | Il nero avanza a chiazze. L’estremità più lontana conserva la sua venatura. | Usare uno `ShaderMaterial` che mescola legno e carbone in base al consumo locale. Ancorare la maschera al ciocco affinché le macchie ruotino insieme al pezzo. |
| Brace e cenere | Sul fondo si alternano punti rossi, fenditure arancioni e croste grigie. Una scaglia si stacca e scopre una superficie più viva. | Creare un letto di piccoli volumi scuri. Una maschera delimita l’emissione nelle crepe. La cenere copre parte del bagliore e il suo distacco lo rivela. |
| Consumo e cedimento | Un punto d’appoggio si assottiglia. Il ciocco sopra ruota di poco, apre un varco e cambia l’aspetto del fuoco. | Per la legna normale, deformare gradualmente la mesh verso una forma consumata. A soglie visibili, aggiornare le collisioni semplificate e risvegliare i `RigidBody3D` appoggiati. |
| Spegnimento | Le fiamme diventano più basse. Sotto la cenere restano pochi punti rossi e la stanza si scurisce lentamente. | Ridurre le fiamme con l’esaurirsi del combustibile. Far decadere il bagliore delle braci e la luce ambientale del camino seguendo il calore residuo. |

## Luce, aria e suono dalla sedia

- **Luce.** Una `OmniLight3D` calda a breve raggio illumina la pietra interna, il pavimento e la gamba della sedia. Tenere stabile la componente dovuta alle braci. Le variazioni più ampie seguono una fiammata o un ciocco che si sposta, così la stanza resta riposante anche durante un’osservazione lunga.
- **Faville e suono.** Un `AudioStreamPlayer3D` colloca il crepitio nel focolare. Quando cede un appoggio, lo stesso evento produce uno schiocco localizzato e un breve sbuffo di faville con un emettitore `one_shot`.
- **Fumo.** All’aggiunta di legna fresca, far salire un filo di fumo dal punto di contatto. Tenerlo leggero per lasciare leggibili venatura, brace e movimento delle fiamme.
- **Aria calda.** Come rifinitura, usare una piccola superficie con uno shader che campiona `hint_screen_texture` e deforma appena i mattoni sopra il fuoco. In 3D la copia dello schermo precede gli oggetti trasparenti. Verificare la sovrapposizione con fiamme e fumo dalla sedia e avvicinandosi al camino.

## Bruciare gli scarti del banco

**Truciolo.** Il giocatore raccoglie un ricciolo di legno e lo posa sulla brace. Il bordo si accende, la fiamma segue per un istante la curva e il ricciolo si ripiega in una scaglia. Per la prima versione basta una breve animazione di forma e materiale.

**Ritaglio intagliato.** Conservare la mesh lavorata dal giocatore. La zona esposta si annerisce mentre il solco della sgorbia resta visibile. In fase avanzata il ritaglio può cedere in pochi frammenti carbonizzati. Se si vuole vedere il fuoco erodere quel preciso solco, si può riutilizzare il volume modificabile dell’intaglio e aggiornare a intervalli solo le zone consumate. Il costo con più pezzi accesi va misurato sul prototipo.

**Ciocco.** Accompagna una pausa di diversi minuti. Può usare forme di consumo preparate e collisioni semplici. Durante una prova accelerata deve comunque essere leggibile la sequenza fra annerimento, perdita di sostegno e scoperta della brace.

## Prima prova in Godot

1. Sistemare due ciocchi incrociati sopra un letto di brace e scegliere l’inquadratura dalla sedia.
2. Aggiungere fiamme in due punti con ritmi diversi e una luce calda sul bordo del camino.
3. Accelerare il consumo del punto che sostiene il ciocco superiore. Al cedimento farlo assestare, scoprire la brace e produrre uno schiocco con poche faville.
4. Riportare il consumo a un ritmo lento e osservare il camino per un minuto. Controllare che si capisca quale zona sta bruciando, che il ciocco poggi sulla geometria visibile e che le variazioni di luce siano gradevoli dalla sedia.

Il primo traguardo è vedere **un pezzo perdere l’appoggio e rivelare brace già accesa**. Questo singolo evento permette di valutare insieme consumo del legno, luce, fisica e audio prima di investire nella distorsione dell’aria o nell’erosione volumetrica.

## Documentazione Godot 4.7

- [GPUParticles3D · fiamme, fumo e faville](https://docs.godotengine.org/en/4.7/classes/class_gpuparticles3d.html)
- [BaseMaterial3D · emissione e materiali](https://docs.godotengine.org/en/4.7/classes/class_basematerial3d.html)
- [OmniLight3D · illuminazione locale](https://docs.godotengine.org/en/4.7/classes/class_omnilight3d.html)
- [RigidBody3D · assestamento della legna](https://docs.godotengine.org/en/4.7/classes/class_rigidbody3d.html)
- [AudioStreamPlayer3D · audio posizionale](https://docs.godotengine.org/en/4.7/classes/class_audiostreamplayer3d.html)
- [Screen-reading shaders · distorsione dell’aria](https://docs.godotengine.org/en/4.7/tutorials/shaders/screen-reading_shaders.html)

## Il banco da intaglio

Il giocatore stringe nella morsa un blocco grezzo, si avvicina e appoggia la sgorbia a U. Spingendo il mouse scava un solco. Se esegue una seconda passata di fianco alla prima, tra i due solchi rimane una cresta. Può girare il pezzo e decidere se conservarla o portarla via con un taglio trasversale. Questa è la prima interazione da costruire, prima di una statuetta completa.

### Scelta della tecnica

| Tecnica | Dove la userei | Conseguenza per il giocatore |
|---|---|---|
| Griglia di altezze | Tavolette, incisioni e bassorilievi su una faccia | Permette di scavare una conca. A ogni posizione sulla tavola corrisponde una sola altezza, quindi un sottosquadro richiede un’altra rappresentazione. |
| Volume di voxel lisci con campo di distanza (SDF) | Blocco nella morsa, statuette a tutto tondo | Due passate su facce diverse possono incontrarsi sullo stesso spigolo. La risoluzione del volume determina quanto può essere sottile una cresta. |
| Forme preparate a stadi | Ricette con un esito prestabilito | Ogni zona può passare dal grezzo al finito. Occorre preparare le transizioni per ciascuna ricetta e la libertà di cambiare sagoma è limitata. |

**Scelta per il prototipo:** un solo blocco volumetrico con guida attivabile. Proverei l’estensione Voxel Tools di Zylann. Un `VoxelBuffer` conserva il campo di distanza e un mesher per voxel lisci, come `VoxelMesherTransvoxel`, ne ricava la mesh. GDScript gestisce input, morsa e passata. Il profilo della sgorbia e la protezione della sagoma sono logica da sviluppare. [Release di Voxel Tools](https://github.com/Zylann/godot_voxel/releases) · [Generazione della mesh da un buffer](https://voxel-tools.readthedocs.io/en/latest/api/VoxelMesher/)

### Dal mouse al taglio

1. **Impostare la scena.** Una `Camera3D` stabile guarda la morsa. Un `Node3D` funge da perno per il blocco e la sua `MeshInstance3D`. Il tasto sinistro guida la sgorbia, il destro ruota il pezzo a lama sollevata. La venatura e la sagoma guida condividono le coordinate locali del blocco.
2. **Appoggiare il filo.** Dal cursore proiettare un raggio e cercare il primo incontro con la superficie del volume. Per un prototipo si può avanzare lungo il raggio entro i limiti del blocco e affinare il punto dove il campo cambia segno. Questo permette di toccare subito il fondo di un solco appena scavato anche se il collider fisico è ancora approssimativo.
3. **Seguire il gesto.** All’inizio della passata fissare punto di appoggio, inclinazione e profondità massima. Durante la spinta collegare le posizioni successive del filo con un taglio continuo. Per il primo test basta un breve tratto rettilineo. Mantenere la quota lungo il tratto consente al filo di attraversare un solco vuoto e incontrare la cresta successiva. Da fermo il mouse non approfondisce il taglio.
4. **Aggiornare il legno.** La sgorbia asporta un canale con fondo arrotondato. Per uno scalpello usare un profilo a fondo piatto. Aggiornare i campioni compresi nel volume percorso dal filo e poi ricostruire la superficie interessata. Con la convenzione “interno negativo”, la sottrazione nel campo si esprime come `max(legno, -taglio)`, dove `taglio` descrive il volume spazzato dalla lama.
5. **Far nascere il truciolo.** Quando il taglio rimuove materiale, prolungare un nastro curvo lungo il filo e avviare il suono di raschiamento. Quando il filo esce o attraversa un vuoto, staccare il nastro e interrompere il suono. Per i trucioli raccoglibili bastano una mesh leggera e un collider semplice. La polvere minuta può usare particelle.

### Intaglio guidato con un modello

Per il primo esperimento userei un uovo matematico. Per un gufo scaricato online sceglierei una mesh chiusa, con becco e ali riconoscibili in silhouette e una licenza adatta al progetto. Si può mostrare una copia con materiale ligneo accanto al banco. Una seconda copia, convertita in SDF prima della partita, definisce il volume da proteggere. [Conversione delle mesh con VoxelMeshSDF](https://voxel-tools.readthedocs.io/en/latest/api/VoxelMeshSDF/)

Con la guida attiva si sottrae soltanto la parte del taglio esterna alla sagoma. Con campi nello stesso spazio e interno negativo, il volume asportabile è `max(taglio, -sagoma)`. Poi si applica la sottrazione al legno attuale. Spegnendo la guida si può incidere una piuma più a fondo. Riaccenderla protegge le passate future senza riempire il solco già fatto. Un primo aiuto più leggero è mostrare la sagoma di riferimento lasciando il giocatore libero di oltrepassarla.

### Aspetto del legno e costo del dettaglio

Sul blocco grezzo userei un materiale opaco con fibre longitudinali lungo l’asse. Una texture di legno di testa mostra gli anelli sulle estremità. Sulle superfici nuove si possono miscelare queste letture in base all’orientamento locale. È un’approssimazione per i primi test. Per uno scavo profondo, uno shader che calcola gli anelli in tre dimensioni permette di vedere la venatura cambiare con la profondità. La luce radente sul banco rivela la differenza tra fondo curvo e faccetta piatta. Per levigatura e olio basta inizialmente una maschera aggiornata sotto lo straccio che modifica rilievo fine, colore e rugosità.

Con un pezzo lungo 16 cm e una sgorbia larga 8 mm, provare 64 e 128 celle lungo l’asse maggiore. Il passo passa da 2,5 a 1,25 mm e il filo occupa circa tre o sei celle. Dimezzare il passo sui tre assi moltiplica per otto il numero di celle di una griglia densa. Sono configurazioni da confrontare sul PC di sviluppo. Misurare il tempo del taglio e della ricostruzione mesh durante una passata lunga. Se ricostruire tutto il pezzo causa scatti, suddividerlo in sezioni e aggiornare quelle toccate, includendo il margine necessario al mesher sui bordi.

### Trucioli e prestazioni

Un ricciolo cresce sulla lama, cade sul banco e si aggiunge al mucchio. Il dettaglio visivo conta in tutti e tre i momenti, mentre la fisica serve soprattutto durante la caduta.

#### Individuare il costo

Ripetere la stessa passata sullo stesso blocco, prima con la generazione dei trucioli attiva e poi disattivandola. Lasciare attivo l’intaglio in entrambe le prove. In **Debugger → Profiler** confrontare tempo per frame e tempo di fisica. In **Monitors** seguire numero di nodi, corpi fisici attivi e draw call. [Profiler di Godot 4.7](https://docs.godotengine.org/en/4.7/tutorials/scripting/debug/the_profiler.html) · [Monitor delle prestazioni](https://docs.godotengine.org/en/4.7/classes/class_performance.html)

| Sintomo | Intervento da verificare |
|---|---|
| Un picco coincide con il distacco di ogni ricciolo. | Contare quante scene e mesh vengono create per passata. Riutilizzare i corpi e aggiornare un solo ricciolo sulla lama. |
| Il frame resta lento anche a lama ferma. | Se aumentano tempo di fisica e corpi attivi, limitare corpi e collisioni. Se aumentano le draw call, raggruppare i trucioli depositati. |
| Gli scatti persistono con la generazione dei trucioli disattivata. | Misurare separatamente modifica del volume, ricostruzione della mesh e aggiornamento del collider del pezzo. |

#### Dalla lama al camino

1. **Sulla lama.** Allungare un solo nastro in base alla distanza percorsa mentre il filo asporta legno. A mouse fermo o nel vuoto la crescita si interrompe. Il rilascio o il raggiungimento della lunghezza scelta provoca il distacco. La quantità prodotta resta così indipendente dalla frequenza degli eventi del mouse.
2. **Durante la caduta.** Come prima configurazione da misurare, predisporre otto `RigidBody3D` riutilizzabili con una forma di collisione semplice. Tramite layer e mask farli collidere con il banco e il pavimento, escludendo le collisioni reciproche. Se gli otto corpi sono occupati, usare una breve caduta animata per i nuovi frammenti. Al riuso ripristinare posizione, velocità e stato del corpo.
3. **Sul banco o sul pavimento.** Quando il ricciolo si ferma, trasferire la sua posa in un `MultiMeshInstance3D` e disattivare fisica, collisioni e visualizzazione del corpo riciclato. Usare due o tre mesh condivise, una per variante di ricciolo, con un MultiMesh per variante. Imporre un limite anche alle istanze visibili. Superata la soglia, il nuovo materiale fa crescere un piccolo mucchio. [MultiMesh in Godot 4.7](https://docs.godotengine.org/en/4.7/tutorials/performance/using_multimesh.html)
4. **Raccolta.** Una sola area di interazione permette di prendere una manciata dal mucchio e portarla al camino. Ridurne la quantità al prelievo. Se serve raccogliere un ricciolo preciso, riservare l’interazione individuale agli ultimi due o tre prodotti.

#### Prova sul banco

Intagliare per un minuto e lasciare ferma la sgorbia per dieci secondi. Confrontare in millisecondi la prima e l’ultima passata. Il mucchio deve crescere, i corpi attivi devono tornare vicino al valore iniziale dopo la caduta e il tempo per frame deve restare stabile lungo la sessione. Ripetere nelle stesse condizioni dopo ciascuna modifica per capire quale intervento ha inciso.

### Prove giocabili in ordine di sviluppo

1. **Spigolo.** Scavare un blocco senza texture, ruotarlo di 90 gradi e riprendere il taglio dall’altra faccia. Il solco deve essere continuo.
2. **Cresta.** Incidere due solchi paralleli e attraversarli di lato. Nel vuoto il filo tace, sulla cresta stacca un truciolo, nel secondo solco il truciolo si interrompe.
3. **Sagoma.** Far emergere l’uovo con la guida, disattivarla e incidere una tacca. Riattivando la guida la tacca resta visibile.
4. **Dal banco al camino.** Raccogliere un truciolo e un ritaglio segnato dalla sgorbia. Sedendosi davanti al fuoco, il primo si consuma rapidamente mentre il ritaglio conserva il solco durante l’annerimento.
