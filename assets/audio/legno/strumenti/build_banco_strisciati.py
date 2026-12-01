"""Costruisce i suoni di SFREGAMENTO del banco da intaglio (coltello, sgorbia, coltello a due
manici / pialla, raschietto, sega a mano, carta vetrata) dalle registrazioni CC0 scaricate
da Freesound in ../originali/.
uso: python -I build_banco_strisciati.py <cartella originali> <cartella di uscita>
Serve numpy e ffmpeg (nel PATH oppure in C:\\ffmpeg\\bin). Scrive manifest_banco_strisciati.json
accanto a questo script, con sorgente, tratto, modifiche e misure di ogni file.

Il gioco li rilancia molte volte al secondo mentre l'attrezzo scorre (le voci si
sovrappongono), quindi sono FRAMMENTI brevi: un solo gesto, attacco breve, coda sfumata,
niente silenzio in testa e nessun secondo evento in coda. Mono, 16 bit, 44,1 kHz.
Ogni prefisso: picco -3 dBFS, poi i più forti vengono abbassati finché il volume percepito
(LUFS) sta in una fascia di 2 dB sopra il più piano."""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(OUT, exist_ok=True)
_cache = {}
SPREAD_DB = 2.0     # fascia di volume ammessa dentro un prefisso
PEAK_DB = -3.0


# ------------------------------------------------------------------ strumenti
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid):
    """Originale: originali/freesound_<id>_<autore>.ogg, decodificato mono (media dei canali) a 44,1 kHz."""
    if fid not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", "1", "-"], capture_output=True, check=True).stdout
        _cache[fid] = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    return _cache[fid]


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
    return np.fft.irfft(X * g, n)


def fades(x, fi, fo):
    x = x.copy()
    a, b = int(fi * SR), int(fo * SR)
    if a:
        x[:a] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, a))
    if b:
        x[-b:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, b))
    return x


def decay_env(n, hold_s, tau_s):
    t = np.arange(n) / SR
    return np.where(t < hold_s, 1.0, np.exp(-(t - hold_s) / tau_s))


def normalize_peak(x, peak_db=PEAK_DB):
    return x * (10 ** (peak_db / 20) / (np.max(np.abs(x)) + 1e-12))


def env_db(x, ms=2.0):
    w = max(1, int(ms / 1000 * SR))
    m = len(x) // w
    return 10 * np.log10((x[: m * w].reshape(m, w) ** 2).mean(1) + 1e-14), w


def export(x, path):
    x = np.clip(x, -1.0, 1.0).astype(np.float32)
    subprocess.run([FF, "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", "-fflags", "+bitexact", path],
                   input=x.tobytes(), check=True)


def lufs(x):
    """Volume EBU R128 misurato da ffmpeg (ebur128). Il frammento è più corto del blocco di
    misura (400 ms), quindi viene ripetuto di seguito fino a 3 s: il risultato è il volume
    medio del frammento mentre suona."""
    reps = int(np.ceil(3.0 * SR / len(x)))
    y = np.tile(x, reps).astype(np.float32)
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"],
                       input=y.tobytes(), capture_output=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr.decode("utf8", "replace"))
    return float(m[-1]) if m else float("nan")


def onset(x, a_s, search_before=0.012, search_after=0.10, rel_db=-20.0):
    """Inizio del gesto vicino ad a_s: primo punto (inviluppo 4 ms) sopra il massimo del
    tratto meno |rel_db| dB."""
    a = max(0, int((a_s - search_before) * SR))
    b = int((a_s + search_after) * SR)
    e, w = env_db(x[a: b + int(0.3 * SR)], 4.0)
    thr = e.max() + rel_db
    i = int(np.argmax(e[: (b - a) // w] > thr))
    return (a + i * w) / SR


def measures(y):
    """Misure di controllo del frammento finito."""
    e, w = env_db(y, 10)
    top = e.max()
    ipk = int(np.argmax(e))
    first = int(np.argmax(e > top - 20)) * w / SR          # dove il gesto supera -20 dB dal massimo
    tail = e[-5:].mean() - top                               # ultimi 50 ms rispetto al massimo
    # secondo evento: dopo il massimo, una risalita di oltre 8 dB da un minimo che torna
    # a meno di 6 dB dal massimo
    second = 0.0
    lo = e[ipk]
    for v in e[ipk + 1:]:
        lo = min(lo, v)
        if v - lo > 8 and v > top - 6:
            second = max(second, v - lo)
    S = np.abs(np.fft.rfft(y)) ** 2
    f = np.fft.rfftfreq(len(y), 1 / SR)
    cen = float((S * f).sum() / (S.sum() + 1e-20))
    sat = int(np.sum(np.abs(y) > 0.98))
    return {"attacco_ms": round(first * 1000, 1), "coda_db": round(float(tail), 1),
            "secondo_evento_db": round(float(second), 1), "centroide_hz": round(cen), "campioni_saturi": sat}


# ------------------------------------------------------------------ costruzione di un frammento
def frag(fid, a, b, hp=150, lp=None, fi=0.008, fo=0.06, snap=True, pre=0.008, tame=None, rel_db=-20.0):
    """Tratto a..b dell'originale fid. snap: l'inizio scivola a 'pre' s prima dell'attacco vero
    (primo punto a rel_db dal massimo). tame=(hold, tau): dopo hold s la coda scende con
    costante tau (abbassa il fondo)."""
    pad = int(0.4 * SR)
    # silenzio attorno all'originale: il filtro FFT è circolare e i tratti vicino all'inizio
    # del file non devono ricevere la coda del file
    x = np.concatenate([np.zeros(pad), src(fid), np.zeros(pad)])
    a0 = int(a * SR)                       # = (a*SR + pad) - pad nell'array allungato
    y = fft_filter(x[a0: int(b * SR) + 2 * pad], hp=hp, lp=lp)
    # in y il tempo t dell'originale sta a (t - a)*SR + pad
    t_on = onset(y, a - a0 / SR + pad / SR, rel_db=rel_db) + a0 / SR - pad / SR if snap else a
    start = max(0.0, t_on - pre) if snap else a
    seg = y[int(round((start - a) * SR)) + pad: int(round((b - a) * SR)) + pad]
    seg = seg - seg.mean()
    if tame:
        seg = seg * decay_env(len(seg), *tame)
    seg = fades(seg, fi, fo)
    note = (f"passa-alto {hp} Hz" + (f", passa-basso {lp / 1000:g} kHz" if lp else "") +
            (f", inizio a {pre * 1000:.0f} ms prima dell'attacco ({t_on:.3f} s)" if snap else "") +
            (f", coda abbassata dopo {tame[0] * 1000:.0f} ms (tau {tame[1] * 1000:.0f} ms) contro il fondo"
             if tame else "") +
            f", dissolvenze {fi * 1000:.0f}/{fo * 1000:.0f} ms")
    return seg, (start, b), note


# (file, id, inizio, fine, cosa, opzioni)
GROUPS = {
    "banco_coltello_": [
        ("594298", 2.672, 2.905, "colpo di coltello che toglie un truciolo (corsa breve)", dict(hp=250, fo=0.06, tame=(0.20, 0.04))),
        ("594298", 3.692, 3.905, "colpo di coltello che toglie un truciolo", dict(hp=250, fo=0.06, tame=(0.17, 0.04))),
        ("594298", 7.172, 7.370, "colpo di coltello deciso, truciolo corto", dict(hp=250, fo=0.06, tame=(0.13, 0.04))),
        ("767324", 27.548, 27.725, "lama che rade il legno (truciolo sottile)", dict(hp=200, fo=0.05)),
        ("481889", 4.315, 4.600, "colpo di coltello (whittling), rumore del nastro abbassato in coda",
         dict(hp=300, lp=11000, fo=0.07, tame=(0.12, 0.06))),
        ("481889", 9.995, 10.230, "colpo di coltello secco (whittling)",
         dict(hp=300, lp=11000, fo=0.07, tame=(0.09, 0.06))),
        ("481889", 11.505, 11.760, "colpo di coltello con truciolo che si stacca",
         dict(hp=300, lp=11000, fo=0.07, tame=(0.11, 0.06))),
    ],
    "banco_sgorbia_": [
        ("443536", 0.0, 0.228, "sgorbia che scava (intaglio, colpo intero già tagliato dall'autore)",
         dict(hp=120, fi=0.006, fo=0.05, rel_db=-25)),
        ("443538", 0.0, 0.370, "sgorbia che scava, corsa più lunga", dict(hp=120, fi=0.006, fo=0.07, rel_db=-30)),
        ("443543", 0.100, 0.400, "sgorbia che scava, corsa piena", dict(hp=120, fi=0.006, fo=0.07)),
        ("256953", 5.240, 5.495, "scalpello/sgorbia che spinge nel legno", dict(hp=120, fo=0.06)),
        ("256953", 5.515, 5.860, "sgorbia che spinge nel legno, corsa lunga", dict(hp=120, fo=0.07)),
        ("256953", 6.860, 7.225, "sgorbia che spinge nel legno e si ferma", dict(hp=120, fo=0.07)),
    ],
    "banco_due_manici_": [
        # verifica: 379482 (jandobes97) tolto: registrazione a livello molto basso, truciolo solo
        # ~12 dB sopra il fondo e un "tac" grave (metà dell'energia sotto 250 Hz) 15 dB sopra il
        # truciolo; 204403 0.66-1.20 tolto: finiva con lo schiocco dell'uscita dal pezzo, 12 dB sopra.
        # Al loro posto tre passate di pialletto (walnut, ripresa pulita, fondo a -85 dB) di 564163.
        ("564163", 17.050, 17.560, "passata di pialletto completa: la lama entra, fetta lunga, esce",
         dict(hp=150, fo=0.09)),
        ("564163", 14.675, 15.000, "passata breve di pialletto", dict(hp=150, fo=0.08)),
        ("564163", 16.150, 16.580, "passata di pialletto che cresce (fetta che si allarga)",
         dict(hp=150, fi=0.012, fo=0.09, rel_db=-12)),
        ("204403", 4.360, 4.960, "seconda metà di una passata lunga, fino all'uscita dal pezzo",
         dict(hp=150, fi=0.015, fo=0.06, snap=False)),
        ("847375", 7.360, 7.920, "passata breve e completa di pialletto", dict(hp=150, fo=0.07)),
        ("847375", 10.095, 10.620, "inizio di una passata lunga di pialletto (la lama entra)",
         dict(hp=150, fo=0.08)),
    ],
    "banco_raschietto_": [
        ("649080", 5.712, 5.960, "raschiata breve sul legno", dict(hp=300, fo=0.06)),
        ("649080", 6.912, 7.110, "raschiata breve sul legno", dict(hp=300, fo=0.05)),
        ("649080", 13.712, 13.925, "raschiata breve sul legno", dict(hp=300, fo=0.05)),
        ("767324", 29.862, 30.035, "lama tenuta di traverso che raschia il legno", dict(hp=250, fo=0.05, rel_db=-10)),
        ("847375", 6.250, 6.470, "velo sottilissimo (pialletto regolato fine): fruscio acuto da raschietto",
         dict(hp=400, fi=0.012, fo=0.07, snap=False)),
    ],
    "banco_sega_": [
        ("566040", 2.245, 2.605, "corsa di taglio (forte)", dict(hp=120, fo=0.06)),
        ("566040", 2.605, 2.995, "corsa di ritorno (leggera)", dict(hp=120, fo=0.06)),
        ("566040", 6.635, 6.995, "corsa di taglio (forte)", dict(hp=120, fo=0.06)),
        ("566040", 8.425, 8.805, "corsa di ritorno (leggera)", dict(hp=120, fo=0.06)),
        ("566037", 3.835, 4.195, "corsa di taglio (forte)", dict(hp=120, fo=0.06)),
        ("566037", 4.195, 4.530, "corsa di ritorno (leggera)", dict(hp=120, fo=0.06)),
        ("9887", 2.985, 3.255, "corsa di sega", dict(hp=150, fo=0.05)),
        ("9887", 5.915, 6.235, "corsa di sega decisa", dict(hp=150, fo=0.06)),
    ],
    "banco_carta_": [
        ("594403", 1.230, 1.450, "una passata di carta vetrata", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("594403", 2.315, 2.530, "una passata di carta vetrata", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("383444", 1.440, 1.705, "una passata di carta vetrata", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("542509", 0.845, 1.050, "una passata di carta vetrata", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("204948", 1.000, 1.300, "tratto centrale di una passata lunga", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("726831", 1.280, 1.560, "due passate corte e veloci (grana 60, più ruvida)",
         dict(hp=200, fi=0.025, fo=0.06, snap=False)),
    ],
}


manifest = []
for prefix, items in GROUPS.items():
    built = []
    for fid, a, b, what, opt in items:
        seg, rng, note = frag(fid, a, b, **opt)
        seg = normalize_peak(seg)
        built.append([fid, rng, what, note, seg, lufs(seg)])
    # fascia di volume: chi supera il più piano di oltre SPREAD_DB viene abbassato
    lo = min(c[5] for c in built)
    for n, (fid, rng, what, note, seg, lu) in enumerate(built, 1):
        g = min(0.0, lo + SPREAD_DB - lu)
        y = seg * 10 ** (g / 20)
        name = f"{prefix}{n:02d}.wav"
        export(y, os.path.join(OUT, name))
        lu2 = lufs(y)
        pk = db(np.max(np.abs(y)))
        ms = measures(y)
        edits = (f"mono, tratto {rng[0]:.3f}-{rng[1]:.3f} s, {note}, picco {PEAK_DB:g} dBFS" +
                 (f", poi {g:.1f} dB per pareggiare il volume" if g < -0.05 else ""))
        manifest.append({"file": name, "src": fid, "range_s": [round(rng[0], 3), round(rng[1], 3)], "use": what,
                         "edits": edits, "dur": round(len(y) / SR, 3), "channels": 1,
                         "peak_dbfs": round(pk, 1), "lufs": round(lu2, 1), **ms})
        print(f"{name:26s} {len(y) / SR:5.3f}s  picco {pk:5.1f}  {lu2:6.1f} LUFS  attacco {ms['attacco_ms']:5.1f} ms  "
              f"coda {ms['coda_db']:6.1f} dB  2°ev {ms['secondo_evento_db']:4.1f}  centr {ms['centroide_hz']:5d} Hz  "
              f"({fid} {rng[0]:.3f}-{rng[1]:.3f})")

with open(os.path.join(HERE, "manifest_banco_strisciati.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
