"""Costruisce i suoni degli oggetti attorno al camino e il fruscio dell'ascia dalle
registrazioni CC0 scaricate da Freesound.

uso: python -I build_oggetti_camino.py <cartella assets/audio> [<cartella assets/audio di uscita>]

Gli originali si cercano in <audio>/legno/originali, <audio>/fire/originali e
<audio>/bosco/originali (file freesound_<id>_<autore>....ogg); le clip vanno in
<uscita>/legno, <uscita>/fire e <uscita>/bosco (senza secondo argomento: la stessa
cartella audio). Serve numpy e ffmpeg (nel PATH oppure in C:\\ffmpeg\\bin).
Scrive manifest_oggetti_camino.json accanto a questo script, con sorgente, tratto,
modifiche, picco, LUFS e i controlli (saturazione, coda) di ogni file.

Prefissi prodotti:
  legno/ciocco_urto_NN     ciocco che urta un ciocco, la pietra o il pavimento
  legno/griglia_tocco_NN   ciocco o attizzatoio che tocca la griglia di ferro
  legno/sacco_fruscio_NN   la borsa porta-legna che si muove (prendere/mettere un ciocco)
  legno/accendifuoco_NN    si appoggiano accendifuoco, carta e legnetti
  fire/camino_soffio_NN    la fiamma che prende: "vuff" morbido di accensione
  bosco/ascia_fruscio_NN   l'ascia che fende l'aria
"""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
AUDIO = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "..")
OUT = sys.argv[2] if len(sys.argv) > 2 else AUDIO
SRC_DIRS = [os.path.join(AUDIO, d, "originali") for d in ("legno", "fire", "bosco")]
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
manifest = []
_cache = {}


# ------------------------------------------------------------------ strumenti
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src_path(fid):
    for d in SRC_DIRS:
        p = glob.glob(os.path.join(d, f"freesound_{fid}_*.ogg"))
        if p:
            return p[0]
    raise FileNotFoundError(f"originale {fid} non trovato in {SRC_DIRS}")


def src(fid, ch=1):
    """Originale decodificato in float32 a 44,1 kHz (mono = media dei canali)."""
    key = (fid, ch)
    if key not in _cache:
        raw = subprocess.run([FF, "-v", "error", "-i", src_path(fid), "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", str(ch), "-"], capture_output=True, check=True).stdout
        x = np.frombuffer(raw, dtype=np.float32).copy()
        _cache[key] = x.reshape(-1, ch) if ch > 1 else x
    return _cache[key]


def fft_filter(x, hp=None, lp=None):
    """Filtro a fase zero con bordi morbidi nel dominio della frequenza."""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    g = np.ones_like(f)
    if hp:
        w = hp * 0.5
        h = np.clip((f - (hp - w)) / w, 0, 1)
        g *= h * h * (3 - 2 * h)
    if lp:
        w = lp * 0.25
        h = np.clip(((lp + w) - f) / w, 0, 1)
        g *= h * h * (3 - 2 * h)
    return np.fft.irfft(X * g, n).astype(np.float32)


def cut(fid, a, b, hp=None, lp=None):
    """Tratto a-b dell'originale, filtrato con 0,5 s di margine (niente bordi del filtro)."""
    x = src(fid)
    pad = int(0.5 * SR)
    i0, i1 = int(a * SR), int(b * SR)
    lo, hi = max(0, i0 - pad), min(len(x), i1 + pad)
    y = fft_filter(x[lo:hi], hp=hp, lp=lp)[i0 - lo: i1 - lo]
    return (y - np.mean(y)).astype(np.float32)


def fades(x, fi=0.005, fo=0.05):
    x = x.copy()
    a, b = int(fi * SR), int(fo * SR)
    if a:
        x[:a] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, a))
    if b:
        x[-b:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, b))
    return x


def decay_env(n, hold_s, tau_s):
    t = np.arange(n) / SR
    return np.where(t < hold_s, 1.0, np.exp(-(t - hold_s) / tau_s)).astype(np.float32)


def normalize_peak(x, peak_db=-3.0):
    return (x * (10 ** (peak_db / 20) / (np.max(np.abs(x)) + 1e-12))).astype(np.float32)


def resample(x, rate):
    """Rallenta (rate < 1: più grave e più lungo) per interpolazione lineare."""
    n = int(len(x) / rate)
    return np.interp(np.arange(n) * rate, np.arange(len(x)), x).astype(np.float32)


def onset(fid, t_guess, search_s=0.06, frac=0.5):
    """Inizio preciso del colpo vicino a t_guess: primo campione sopra frac del picco locale."""
    x = src(fid)
    a = max(0, int((t_guess - search_s) * SR))
    seg = np.abs(x[a: a + int(2 * search_s * SR)])
    i = int(np.argmax(seg > frac * seg.max()))
    return (a + i) / SR


def rise(fid, a, b, rel_db=-30.0, hp=60):
    """Primo istante in [a, b] in cui l'RMS su 5 ms supera (picco del tratto + rel_db):
    l'inizio di un gesto morbido (fruscio, soffio) senza silenzio davanti."""
    x = cut(fid, a, b, hp=hp)
    w = int(0.005 * SR)
    m = len(x) // w
    r = np.sqrt(np.mean(x[: m * w].reshape(m, w) ** 2, axis=1) + 1e-12)
    i = int(np.argmax(r > r.max() * 10 ** (rel_db / 20)))
    return a + i * w / SR


def saturated(fid, a, b):
    """Saturazione nell'originale: 3+ campioni in fila a meno di 0,1 dB dal massimo, sopra -0,5 dBFS."""
    st = src(fid, 2)[int(a * SR): int(b * SR)]
    for c in range(2):
        v = np.abs(st[:, c])
        m = v.max()
        if m < 10 ** (-0.5 / 20):
            continue
        near = (v > m * 10 ** (-0.1 / 20)).astype(int)
        if len(near) > 3 and np.convolve(near, np.ones(3, int), "valid").max() >= 3:
            return True
    return False


def checks(x):
    """Misure sulla clip finita: inizio (ms prima del picco), livello del primo
    frammento, coda (rialzi dopo il picco: un secondo evento?)."""
    w = int(0.010 * SR)
    m = len(x) // w
    r = np.array([np.sqrt(np.mean(x[i * w:(i + 1) * w] ** 2)) + 1e-9 for i in range(m)])
    ip = int(np.argmax(r))
    rdb = 20 * np.log10(r / r.max())
    # secondo evento: dopo il picco, un rialzo di oltre 8 dB sopra il minimo precedente
    # che arriva entro 12 dB dal picco
    rebound = 0.0
    lo = 0.0
    for i in range(ip + 1, m):
        lo = min(lo, rdb[i])
        if rdb[i] > -12:
            rebound = max(rebound, rdb[i] - lo)
    return {"picco_a_ms": round(ip * 10), "inizio_db": round(float(rdb[0]), 1),
            "fine_db": round(float(rdb[-1]), 1), "rialzo_coda_db": round(float(rebound), 1)}


def export(x, path):
    x = np.clip(x, -1.0, 1.0).astype(np.float32)
    subprocess.run([FF, "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", "-fflags", "+bitexact", path],
                   input=x.tobytes(), check=True)


def lufs(path):
    """Volume integrato EBU R128 (LUFS) misurato da ffmpeg. La misura usa blocchi di
    400 ms: le clip più corte si misurano seguite da silenzio fino a 400 ms."""
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-i", path, "-af", "apad=whole_dur=0.4,ebur128=framelog=quiet",
                        "-f", "null", "-"], capture_output=True, text=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr)
    return float(m[-1]) if m else float("nan")


# Tetto di volume (LUFS) per prefisso: le varianti di uno stesso prefisso non devono
# differire troppo (il gioco ne sceglie una a caso). Le clip che a picco pieno superano
# il tetto vengono abbassate fino al tetto; quelle più piane restano al picco indicato.
LUFS_CEIL = {"griglia_tocco_": -25.0, "accendifuoco_": -26.0, "camino_soffio_": -24.0,
             "ascia_fruscio_": -27.0}


def save(folder, name, x, fid, rng, what, edits):
    if saturated(fid, *rng):
        raise SystemExit(f"{name}: l'originale {fid} è saturato in {rng[0]:.3f}-{rng[1]:.3f} s")
    os.makedirs(os.path.join(OUT, folder), exist_ok=True)
    path = os.path.join(OUT, folder, name)
    export(x, path)
    lu = lufs(path)
    ceil = LUFS_CEIL.get(re.sub(r"\d+\.wav$", "", name))
    if ceil is not None and lu > ceil + 0.05:
        g = ceil - lu
        x = (x * 10 ** (g / 20)).astype(np.float32)
        export(x, path)
        lu = lufs(path)
        edits += f", poi abbassato di {-g:.1f} dB (picco {db(np.max(np.abs(x))):.1f} dBFS) per stare a {ceil:g} LUFS come le altre varianti"
    ck = checks(x)
    manifest.append({"file": f"{folder}/{name}", "src": fid, "range_s": [round(rng[0], 3), round(rng[1], 3)],
                     "use": what, "edits": edits, "dur": round(len(x) / SR, 3),
                     "peak_dbfs": round(db(np.max(np.abs(x))), 1), "lufs": round(lu, 1),
                     "saturato": False, **ck})
    print(f"{folder}/{name:26s} {len(x)/SR:5.2f}s picco {db(np.max(np.abs(x))):5.1f} dBFS {lu:6.1f} LUFS "
          f"| picco a {ck['picco_a_ms']:4d} ms, inizio {ck['inizio_db']:6.1f} dB, fine {ck['fine_db']:6.1f} dB, "
          f"rialzo coda {ck['rialzo_coda_db']:4.1f} dB  ({fid} {rng[0]:.3f}-{rng[1]:.3f})")


# ------------------------------------------------------------------ colpi (ciocchi, griglia)
def hit(folder, name, fid, t, win, hp, hold, tau, peak, what, pre=0.008, lp=None, frac=0.5):
    """Colpo: parte pre secondi prima dell'attacco, finestra win, poi una discesa
    esponenziale che abbassa il fondo della registrazione dopo i primi hold secondi."""
    t0 = onset(fid, t, frac=frac)
    a, b = t0 - pre, t0 - pre + win
    x = cut(fid, a, b, hp=hp, lp=lp)
    x = x * decay_env(len(x), hold, tau)
    x = fades(x, 0.003, 0.06)
    save(folder, name, normalize_peak(x, peak), fid, (a, b), what,
         f"mono, attacco a {t0:.3f} s (clip da {pre * 1000:.0f} ms prima), finestra {win * 1000:.0f} ms, "
         f"passa-alto {hp} Hz" + (f", passa-basso {lp / 1000:g} kHz" if lp else "") +
         f", decadimento dopo {hold * 1000:.0f} ms (tau {tau * 1000:.0f} ms) per abbassare il fondo, "
         f"dissolvenze 3/60 ms, picco {peak:g} dBFS")


# ------------------------------------------------------------------ gesti morbidi (fruscii, soffi)
def gesture(folder, name, fid, a_guess, b, hp, fo, peak, what, rel_db=-30.0, pre=0.010,
            hold=None, tau=None, lp=None, rate=None):
    """Gesto senza attacco netto: parte pre secondi prima che il livello salga sopra
    (picco + rel_db) e finisce a b, con dissolvenza finale fo (e discesa facoltativa)."""
    t0 = rise(fid, a_guess, b, rel_db, hp=hp)
    a = max(0.0, t0 - pre)
    x = cut(fid, a, b, hp=hp, lp=lp)
    extra = ""
    if hold is not None:
        x = x * decay_env(len(x), hold, tau)
        extra = f", decadimento dopo {hold * 1000:.0f} ms (tau {tau * 1000:.0f} ms)"
    if rate:
        x = resample(x, rate)
        extra += f", rallentato a {rate:g}× (più grave di {12 * np.log2(1 / rate):.1f} semitoni, più pesante)"
    x = fades(x, 0.004, fo)
    save(folder, name, normalize_peak(x, peak), fid, (a, b), what,
         f"mono, tratto {a:.3f}-{b:.3f} s (il gesto sale a {t0:.3f} s), passa-alto {hp} Hz"
         + (f", passa-basso {lp / 1000:g} kHz" if lp else "") + extra +
         f", dissolvenze 4/{fo * 1000:.0f} ms, picco {peak:g} dBFS")


# ================================================================== legno/ciocco_urto_
C = "ciocco di legna che urta un altro ciocco, la pietra o il pavimento"
L = "legno"
# rombart 316728: ciocchi impilati in una stanza, registrazione pulita (fondo -80 dB)
hit(L, "ciocco_urto_01.wav", "316728", 36.773, 0.40, 50, 0.08, 0.12, -3, C)
hit(L, "ciocco_urto_02.wav", "316728", 6.639, 0.40, 50, 0.08, 0.10, -3, C)
hit(L, "ciocco_urto_03.wav", "316728", 22.534, 0.45, 50, 0.14, 0.12, -3,
    "ciocco appoggiato che rotola e si assesta sulla pila")
# Vrymaa 734628 (già nel camino per camino_crollo_03/04, qui altri colpi)
hit(L, "ciocco_urto_04.wav", "734628", 3.250, 0.40, 50, 0.08, 0.10, -3, C)
hit(L, "ciocco_urto_05.wav", "734628", 0.416, 0.40, 50, 0.08, 0.10, -3, C)
# Sadiquecat 801818: un ciocco lanciato su una pila di ciocchi (fienile)
hit(L, "ciocco_urto_06.wav", "801818", 0.071, 0.35, 50, 0.07, 0.08, -3,
    "ciocco lasciato cadere su una pila di ciocchi")
# HenKonen 757204: legna spaccata presa e maneggiata
hit(L, "ciocco_urto_07.wav", "757204", 11.074, 0.35, 50, 0.07, 0.09, -3, C)
hit(L, "ciocco_urto_08.wav", "757204", 8.106, 0.35, 50, 0.07, 0.09, -3, C)

# ================================================================== legno/griglia_tocco_
G = "attizzatoio o ciocco che tocca la griglia di ferro"
# ninjaotter 423288 (attizzatoio nel camino; i tratti di camino_attizzatoio_ sono altri)
hit(L, "griglia_tocco_01.wav", "423288", 19.687, 0.35, 120, 0.06, 0.08, -3,
    "attizzatoio di ferro che batte sulla griglia")
# (verifica: scartati 40.812 s, con tintinnii a -14 dB nella coda e un colpo 40 ms prima,
#  e 61.952 s, con un secondo colpo a -5 dB dopo 50 ms; al loro posto due colpi singoli
#  con la coda pulita, lontani dai tratti di camino_attizzatoio_ 10.15-11.45, 21.1-22.3, 32.85-34.2 s)
hit(L, "griglia_tocco_02.wav", "423288", 29.543, 0.35, 120, 0.06, 0.08, -3,
    "attizzatoio di ferro che batte sulla griglia")
hit(L, "griglia_tocco_03.wav", "423288", 36.537, 0.35, 120, 0.06, 0.08, -3,
    "attizzatoio di ferro che batte sulla griglia")
# (heyimalush 686478, padella di ghisa sulla griglia del fornello, resta come riserva:
#  i suoi colpi sono strisciate lunghe 200 ms, 15 dB più forti degli altri a parità di picco)
# itinerantmonk108 734558: cucchiaio di legno su una padella di ghisa
hit(L, "griglia_tocco_04.wav", "734558", 2.514, 0.35, 100, 0.05, 0.07, -3,
    "legno che batte sulla ghisa")
hit(L, "griglia_tocco_05.wav", "734558", 9.921, 0.35, 100, 0.05, 0.07, -3,
    "legno che batte sulla ghisa")
# shelbyshark 513887: pentola di ghisa appoggiata sul fornello
hit(L, "griglia_tocco_06.wav", "513887", 1.214, 0.40, 80, 0.08, 0.09, -3,
    "ghisa appoggiata sulla griglia del fornello")

# ================================================================== legno/sacco_fruscio_
S = "la borsa porta-legna che si muove quando si prende o si mette un ciocco"
# vintage2005 435533 / 435534: borsa di cuoio maneggiata, presa e posata (fondo -85 dB).
# rel_db -20: la clip parte dove il fruscio è già udibile (con -30 il corpo arrivava dopo ~180 ms)
gesture(L, "sacco_fruscio_01.wav", "435533", 0.55, 1.20, 100, 0.15, -6, S + " (cuoio maneggiato)", rel_db=-20)
gesture(L, "sacco_fruscio_02.wav", "435533", 2.40, 3.05, 100, 0.15, -6, S + " (cuoio maneggiato)", rel_db=-20)
gesture(L, "sacco_fruscio_03.wav", "435534", 3.60, 4.20, 100, 0.15, -6, S + " (borsa di cuoio sollevata)", rel_db=-20)
gesture(L, "sacco_fruscio_04.wav", "435534", 9.10, 9.70, 100, 0.12, -6, S + " (borsa di cuoio sollevata)", rel_db=-20)
# filmfan87 108392: borsa piccola presa e posata
gesture(L, "sacco_fruscio_05.wav", "108392", 5.10, 5.75, 100, 0.15, -6, S + " (borsa posata)")
# vckhaze 380701: borsa di tela pesante con fibbie
gesture(L, "sacco_fruscio_06.wav", "380701", 0.70, 1.28, 100, 0.10, -6, S + " (tela pesante con fibbie)")

# ================================================================== legno/accendifuoco_
A = "si appoggiano accendifuoco, carta e legnetti tra i ciocchi"
# ErikH2000 213066: legnetti (kindling) maneggiati, stanza trattata
gesture(L, "accendifuoco_01.wav", "213066", 8.40, 9.05, 80, 0.15, -6, "legnetti appoggiati che si toccano")
gesture(L, "accendifuoco_02.wav", "213066", 21.78, 22.25, 80, 0.12, -6, "legnetti appoggiati che si toccano")
# carta appallottolata
gesture(L, "accendifuoco_03.wav", "334201", 0.03, 0.45, 100, 0.12, -6, "carta appallottolata (corta)")
gesture(L, "accendifuoco_04.wav", "151231", 0.05, 0.62, 100, 0.15, -6, "carta appallottolata")

# ================================================================== fire/camino_soffio_
F = "fire"
V = "la fiamma che prende all'improvviso: vuff morbido di accensione"
# SGAK 87564: piccolo fuoco di benzina che si accende
gesture(F, "camino_soffio_01.wav", "87564", 0.10, 1.40, 40, 0.45, -3, V, rel_db=-24)
# kyles 637533: fiammata di accensione del barbecue
gesture(F, "camino_soffio_02.wav", "637533", 0.00, 1.00, 40, 0.30, -3, V, rel_db=-30)
# unfa 212458: gas acceso con un fiammifero (solo il "puf" del gas, dopo il fiammifero)
gesture(F, "camino_soffio_03.wav", "212458", 5.90, 6.80, 40, 0.30, -3, V, rel_db=-24, hold=0.30, tau=0.15)
# ldezem 386166: bruciatore a gas che si accende e prende a ruggire piano
gesture(F, "camino_soffio_04.wav", "386166", 0.00, 1.50, 40, 0.50, -3, V, rel_db=-30, pre=0.0)

# ================================================================== bosco/ascia_fruscio_
B = "bosco"
W = "l'ascia che fende l'aria"
# HECKFRICKER 728718/728719: bastone medio agitato (anche un filo di corteccia che scricchiola)
gesture(B, "ascia_fruscio_01.wav", "728719", 3.20, 3.62, 60, 0.12, -6, W, rel_db=-28, hold=0.26, tau=0.08,
        rate=0.85)
gesture(B, "ascia_fruscio_02.wav", "728718", 0.72, 1.16, 60, 0.12, -6, W, rel_db=-28, hold=0.26, tau=0.08,
        rate=0.85)
# Dalesome 352719: bastone sottile e lungo, studio
gesture(B, "ascia_fruscio_03.wav", "352719", 0.00, 0.56, 60, 0.12, -6, W, rel_db=-30, rate=0.85)
# ZHRØ 514162: bastone agitato per fare il suono di un'ascia
gesture(B, "ascia_fruscio_04.wav", "514162", 0.05, 0.42, 60, 0.10, -6, W, rel_db=-30, rate=0.85)

with open(os.path.join(HERE, "manifest_oggetti_camino.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
