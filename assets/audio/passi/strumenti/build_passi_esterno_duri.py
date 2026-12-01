"""Costruisce i passi del giocatore all'aperto su terreni "duri" o bagnati (ghiaia, fango,
roccia, acqua bassa) dalle registrazioni CC0 scaricate da Freesound in ../originali/.
uso: python -I build_passi_esterno_duri.py <cartella originali> <cartella di uscita>
     (dalla cartella strumenti/: python -I build_passi_esterno_duri.py ../originali ..)
Serve numpy e ffmpeg (nel PATH oppure in C:\\ffmpeg\\bin). Scrive manifest_passi_esterno_duri.json
accanto a questo script, con sorgente, tratto, modifiche, picco e LUFS di ogni file.

Ogni clip è UN passo: l'inizio del passo è trovato in automatico vicino al punto scelto a mano,
la clip parte 5 ms prima dell'attacco e finisce quando il passo si è spento (o prima del passo
successivo), con dissolvenze brevi. Poi picco a -3 dBFS e volume (LUFS) reso uniforme dentro
ogni prefisso abbassando le clip più forti."""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(OUT, exist_ok=True)
_cache = {}
PRE = 0.005  # secondi prima dell'attacco


# ------------------------------------------------------------------ strumenti (come bosco/strumenti/build.py)
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid):
    """Originale: originali/freesound_<id>_<autore>.ogg, decodificato mono float32 a 44,1 kHz
    (le sorgenti stereo sono mescolate a mono: media dei due canali)."""
    if fid not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", "1", "-"], capture_output=True, check=True).stdout
        _cache[fid] = np.frombuffer(raw, dtype=np.float32).copy()
    return _cache[fid]


def sec(fid, a, b):
    """Tratto a..b secondi; fuori dal file riempie di silenzio (serve ai bordi del filtro)."""
    x = src(fid)
    ia, ib = int(round(a * SR)), int(round(b * SR))
    out = np.zeros(ib - ia, dtype=np.float32)
    lo, hi = max(0, ia), min(len(x), ib)
    if hi > lo:
        out[lo - ia: hi - ia] = x[lo:hi]
    return out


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


def fades(x, fi=0.003, fo=0.05):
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


def export(x, path):
    x = np.clip(x, -1.0, 1.0).astype(np.float32)
    subprocess.run([FF, "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", "-fflags", "+bitexact",
                    "-flags:a", "+bitexact", path], input=x.tobytes(), check=True)


def lufs_of(x):
    """Volume integrato EBU R128 (LUFS) misurato da ffmpeg. Le clip più corte di 0,4 s (un blocco
    di misura) sono allungate con silenzio a 0,4 s solo per la misura, altrimenti ffmpeg dà -70."""
    n = max(len(x), int(0.4 * SR) + 1)
    y = np.zeros(n, dtype=np.float32)
    y[:len(x)] = x
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"], input=y.tobytes(),
                       capture_output=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr.decode("utf8", "replace"))
    return float(m[-1]) if m else float("nan")


def rms_frames(x, ms=5.0):
    w = max(1, int(ms * SR / 1000))
    m = len(x) // w
    return 20 * np.log10(np.sqrt(np.mean(x[: m * w].reshape(m, w) ** 2, axis=1)) + 1e-9), w


def onset(fid, t_guess, before=0.06, after=0.15, rel_db=-20.0, lead=None):
    """Attacco preciso vicino a t_guess: primo ms in cui l'inviluppo (passa-alto 150 Hz) supera
    rel_db rispetto al picco del passo (cercato tra t_guess-before e t_guess+after). Con lead
    l'attacco si cerca solo nei lead secondi prima del picco (per l'acqua: lo spruzzo del piede
    che entra, non gli schizzi più piccoli che lo precedono)."""
    a = t_guess - before
    y = np.abs(fft_filter(sec(fid, a - 0.2, t_guess + after + 0.2), hp=150))[int(0.2 * SR):]
    y = y[: int((before + after) * SR)]
    w = int(0.001 * SR)
    m = len(y) // w
    e = y[: m * w].reshape(m, w).max(axis=1)
    lo = 0
    if lead:
        lo = max(0, int(np.argmax(e)) - int(lead * 1000))
    i = lo + int(np.argmax(e[lo:] > 10 ** (rel_db / 20) * e.max()))
    return a + i * w / SR


def next_step(fid, t0, look=1.2, rel_db=-20.0, min_next=0.12):
    """Inizio del passo successivo dopo t0: dopo almeno 60 ms di quiete (sotto il picco di 22 dB)
    una salita netta (>12 dB) che arriva a meno di |rel_db| dal picco del passo."""
    y = fft_filter(sec(fid, t0 - 0.2, t0 + look + 0.2), hp=150)[int(0.2 * SR):]
    ed, w = rms_frames(y, 5)
    pk = ed[: int(0.15 * SR / w)].max()
    start = int(min_next * SR / w)
    q = int(0.06 * SR / w)
    for i in range(start, len(ed)):
        quiet = ed[max(0, i - q):i].max()
        if ed[i] > pk + rel_db and quiet < pk - 22 and ed[i] - quiet > 12:
            j = i
            while j > start and ed[j - 1] < ed[j] - 1:
                j -= 1
            return t0 + j * w / SR
    return t0 + look


# ------------------------------------------------------------------ un passo
clips = []  # (prefisso, dati)


def passo(name, fid, t, what, maxlen, minlen=0.2, hp=70, lp=None, tail_db=-36.0, tau=None, extra="",
          on_after=0.15, on_rel=-20.0, on_lead=None, min_next=0.12):
    x0 = src(fid)
    t0 = onset(fid, t, after=on_after, rel_db=on_rel, lead=on_lead)
    a = t0 - PRE
    nxt = next_step(fid, t0, min_next=min_next)
    limit = min(maxlen, nxt - 0.015 - a)  # niente passo successivo nella coda
    pad = 0.3
    y = fft_filter(sec(fid, a - pad, a + limit + pad), hp=hp, lp=lp)[int(pad * SR): int((pad + limit) * SR)]
    y = y - np.mean(y)
    # fondo prima del passo (per capire dove il passo si è spento)
    bg = fft_filter(sec(fid, a - 0.45, a + 0.05), hp=hp, lp=lp)[int(0.1 * SR): int(0.35 * SR)]
    bg_db = db(np.sqrt(np.mean(bg ** 2)) + 1e-9) if np.any(bg) else -120.0
    ed, w = rms_frames(y, 10)
    ip = int(np.argmax(ed))
    floor = max(ed[ip] + tail_db, bg_db + 4)
    end = len(ed)
    for i in range(ip, len(ed)):
        if ed[i:i + 5].max() < floor:
            end = i
            break
    L = min(len(y), max(int(minlen * SR), end * w + int(0.03 * SR)))
    y = y[:L]
    if tau:  # coda accorciata: abbassa il fondo dopo il passo
        y = y * decay_env(len(y), max(0.0, (ip + 1) * w / SR), tau)
    fo = min(0.06, 0.3 * L / SR)
    y = fades(y, 0.003, fo)
    # saturazione nell'originale: campioni vicini a 0 dBFS nel tratto usato
    raw = x0[max(0, int(a * SR)): int((a + L / SR) * SR)]
    clip_n = int(np.sum(np.abs(raw) > 0.97))
    if clip_n:
        print(f"!! {name}: {clip_n} campioni vicini a 0 dBFS nell'originale")
    y = normalize_peak(y, -3.0)
    edits = (f"mono, attacco a {t0:.3f} s (clip da 5 ms prima), passa-alto {hp} Hz"
             + (f", passa-basso {lp / 1000:g} kHz" if lp else "")
             + (f", coda smorzata dopo il picco (tau {tau * 1000:.0f} ms)" if tau else "")
             + f", fine quando il passo si spegne, dissolvenze 3/{fo * 1000:.0f} ms" + extra)
    clips.append(dict(name=name, prefix=re.sub(r"\d+\.wav$", "", name), fid=fid, rng=(a, a + L / SR),
                      what=what, edits=edits, y=y, next=nxt, raw_peak=db(np.max(np.abs(raw)) + 1e-12)))


# ------------------------------------------------------------------ ghiaia
GH = "passo su ghiaia"
passo("passo_ghiaia_01.wav", "556002", 3.702, GH + " (scarponi da montagna)", 0.55, 0.30)
passo("passo_ghiaia_02.wav", "556002", 4.769, GH + " (scarponi da montagna)", 0.55, 0.30)
passo("passo_ghiaia_03.wav", "556002", 7.019, GH + " (scarponi da montagna)", 0.55, 0.30)
passo("passo_ghiaia_04.wav", "556002", 11.559, GH + " (scarponi da montagna)", 0.55, 0.30)
passo("passo_ghiaia_05.wav", "521588", 0.100, GH + " croccante (scarponi da trekking)", 0.55, 0.30)
passo("passo_ghiaia_06.wav", "521588", 0.858, GH + " croccante (scarponi da trekking)", 0.55, 0.30)
passo("passo_ghiaia_07.wav", "521588", 1.561, GH + " croccante (scarponi da trekking)", 0.55, 0.30)
passo("passo_ghiaia_08.wav", "854495", 0.254, GH + " grossa (strada sterrata)", 0.55, 0.30)
passo("passo_ghiaia_09.wav", "854495", 5.837, GH + " grossa (strada sterrata)", 0.55, 0.30)
passo("passo_ghiaia_10.wav", "854495", 11.698, GH + " grossa (strada sterrata)", 0.55, 0.30)

# ------------------------------------------------------------------ fango
FA = "passo nel fango"
M = dict(min_next=0.35)  # il risucchio quando il piede si stacca fa parte dello stesso passo
passo("passo_fango_01.wav", "548384", 1.008, FA + " (scarponi da montagna)", 0.60, 0.30, **M)
passo("passo_fango_02.wav", "548384", 2.110, FA + " (scarponi da montagna)", 0.60, 0.30, **M)
passo("passo_fango_03.wav", "548384", 3.078, FA + " (scarponi da montagna)", 0.60, 0.30, **M)
# verifica: prima era il passo di corsa a 6.750 s; ora il quarto passo camminato (4.24 s), come chiede il gioco
passo("passo_fango_04.wav", "548384", 4.220, FA + " (scarponi da montagna)", 0.60, 0.30, **M)
passo("passo_fango_05.wav", "488068", 0.195, FA + " molle (risucchio)", 0.60, 0.30, hp=90, tau=0.12, **M)
passo("passo_fango_06.wav", "488068", 1.901, FA + " molle (risucchio)", 0.60, 0.30, hp=90, tau=0.12, **M)
passo("passo_fango_07.wav", "611278", 0.389, FA + " misto a neve sciolta e acqua", 0.60, 0.30, **M)
passo("passo_fango_08.wav", "611278", 13.634, FA + " misto a neve sciolta e acqua", 0.60, 0.30, **M)

# ------------------------------------------------------------------ roccia
RO = "passo su roccia"
R = dict(on_lead=0.03)  # attacco = il colpo del tacco, non i fruscii che lo precedono
passo("passo_roccia_01.wav", "521590", 0.095, RO + " (scarponi da trekking)", 0.45, 0.20, **R)
passo("passo_roccia_02.wav", "521590", 0.693, RO + " (scarponi da trekking)", 0.45, 0.20, **R)
passo("passo_roccia_03.wav", "521590", 1.257, RO + " (scarponi da trekking)", 0.45, 0.20, **R)
passo("passo_roccia_04.wav", "521590", 2.395, RO + " (scarponi da trekking)", 0.45, 0.20, **R)
passo("passo_roccia_05.wav", "770085", 0.479, RO + " (scarpe bagnate su terreno roccioso)", 0.45, 0.20, **R)
passo("passo_roccia_06.wav", "770085", 2.664, RO + " (scarpe bagnate su terreno roccioso)", 0.45, 0.20, **R)
passo("passo_roccia_07.wav", "770085", 3.672, RO + " (scarpe bagnate su terreno roccioso)", 0.45, 0.20, **R)
passo("passo_roccia_08.wav", "770085", 5.951, RO + " (scarpe bagnate su terreno roccioso)", 0.45, 0.20, **R)

# ------------------------------------------------------------------ acqua bassa
AC = "passo nell'acqua bassa"
W = dict(on_after=0.5, on_rel=-20.0, on_lead=0.06, min_next=0.3)  # l'attacco è lo spruzzo principale
passo("passo_acqua_01.wav", "369580", 3.417, AC + " di un ruscello fermo", 0.70, 0.30, **W)
# verifica: prima era il passo a 7.0 s, ma lì gli spruzzi forti sono tre (7.14, 7.20, 7.29 s) e la clip
# partiva dal terzo, con un quarto spruzzo forte a 0.17 s; ora lo spruzzo netto a 6.10 s (fondo più basso)
passo("passo_acqua_02.wav", "369580", 6.000, AC + " di un ruscello fermo", 0.70, 0.30, **W)
passo("passo_acqua_03.wav", "369580", 7.900, AC + " di un ruscello fermo", 0.70, 0.30, **W)
passo("passo_acqua_04.wav", "369580", 10.042, AC + " di un ruscello fermo", 0.70, 0.30, **W)
passo("passo_acqua_05.wav", "369580", 12.100, AC + " di un ruscello fermo", 0.70, 0.30, **W)
passo("passo_acqua_06.wav", "531566", 3.682, AC + " (pozzanghera)", 0.70, 0.30, **W)


# ------------------------------------------------------------------ volume uniforme per prefisso, controlli, uscita
def tail_events(y):
    """Secondi eventi nella coda: salita netta (>9 dB in 40 ms) a meno di 15 dB dal picco,
    più di 120 ms dopo il picco."""
    ed, w = rms_frames(y, 5)
    ip = int(np.argmax(ed))
    out = []
    for i in range(ip + int(0.12 * SR / w), len(ed)):
        if ed[i] > ed[ip] - 15 and ed[i] - ed[max(0, i - 8):i].min() > 9:
            out.append(round(i * w / SR, 3))
    return out


def attack_ms(y):
    """Dove l'inviluppo (1 ms) supera per la prima volta -20 dB dal picco."""
    a = np.abs(y)
    w = int(0.001 * SR)
    m = len(a) // w
    e = a[: m * w].reshape(m, w).max(axis=1)
    return float(np.argmax(e > 0.1 * e.max())) * w / SR * 1000


manifest = []
for pre in dict.fromkeys(c["prefix"] for c in clips):
    group = [c for c in clips if c["prefix"] == pre]
    for c in group:
        c["l0"] = lufs_of(c["y"])
    ls = np.array([c["l0"] for c in group])
    med = float(np.median(ls))
    target = max(float(ls.min()), med - 2.0)  # mai sopra -3 dBFS: si abbassano solo le più forti
    print(f"\n{pre}: LUFS a picco -3 dBFS da {ls.min():.1f} a {ls.max():.1f} (mediana {med:.1f}) -> {target:.1f}")
    for c in group:
        g = min(0.0, target - c["l0"])
        y = (c["y"] * 10 ** (g / 20)).astype(np.float32)
        path = os.path.join(OUT, c["name"])
        export(y, path)
        lu = lufs_of(y)
        pk = db(np.max(np.abs(y)))
        tails = tail_events(y)
        att = attack_ms(y)
        dur = len(y) / SR
        edits = c["edits"] + (f", poi {g:.1f} dB per uniformare il volume del gruppo" if g < -0.05 else "")
        manifest.append({"file": c["name"], "src": c["fid"], "range_s": [round(c["rng"][0], 3), round(c["rng"][1], 3)],
                         "use": c["what"], "edits": edits, "dur": round(dur, 3), "channels": 1,
                         "peak_dbfs": round(pk, 1), "lufs": round(lu, 1),
                         "attacco_ms": round(att, 1), "passo_successivo_s": round(c["next"], 3)})
        warn = (" CODA:" + str(tails)) if tails else ""
        print(f"{c['name']:24s} {dur:5.2f}s picco {pk:5.1f} dBFS {lu:6.1f} LUFS attacco {att:4.1f} ms "
              f"({c['fid']} {c['rng'][0]:.3f}-{c['rng'][1]:.3f}, prossimo passo {c['next']:.3f}, "
              f"orig picco {c['raw_peak']:.1f}){warn}")

with open(os.path.join(HERE, "manifest_passi_esterno_duri.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
