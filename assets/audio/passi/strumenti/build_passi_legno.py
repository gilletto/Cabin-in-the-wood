"""Costruisce i passi sul pavimento di legno (casetta, portico) e gli scricchiolii delle
assi dalle registrazioni CC0 scaricate da Freesound in ../originali/.
uso: python -I build_passi_legno.py <cartella originali> <cartella di uscita>
Serve numpy e ffmpeg (nel PATH oppure in C:\\ffmpeg\\bin). Scrive anche manifest_passi_legno.json
accanto a questo script, con sorgente, tratto e modifiche di ogni file.

Prefissi prodotti (il numero è la variante):
  passo_legno_NN        un singolo passo su tavolato (scarpe/scarponi, camminata)
  asse_scricchiolio_NN  un'asse del pavimento che scricchiola sotto il peso
"""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(OUT, exist_ok=True)
manifest = []
_cache = {}


# ------------------------------------------------------------------ strumenti
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid):
    """Originale: originali/freesound_<id>_<autore>.ogg, decodificato mono float32 a 44,1 kHz."""
    if fid not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", "1", "-"], capture_output=True, check=True).stdout
        _cache[fid] = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    return _cache[fid]


def sec(fid, a, b):
    """Tratto a..b secondi (zeri fuori dai bordi del file)."""
    x = src(fid)
    ia, ib = int(round(a * SR)), int(round(b * SR))
    out = np.zeros(ib - ia)
    lo, hi = max(0, ia), min(len(x), ib)
    if hi > lo:
        out[lo - ia: hi - ia] = x[lo:hi]
    return out


def fft_filter(x, hp=None, lp=None, shelf=None):
    """Filtro a fase zero con bordi morbidi nel dominio della frequenza.
    shelf=(f_lo, f_hi, dB): mensola sui bassi, dB pieni sotto f_lo, 0 dB sopra f_hi."""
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
    if shelf:
        f_lo, f_hi, sdb = shelf
        h = np.clip((f - f_lo) / (f_hi - f_lo), 0, 1)
        g *= 10 ** (sdb * (1 - h * h * (3 - 2 * h)) / 20)
    return np.fft.irfft(X * g, n)


def fades(x, fi=0.003, fo=0.06):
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


def normalize_peak(x, peak_db):
    return x * (10 ** (peak_db / 20) / (np.max(np.abs(x)) + 1e-12))


def env_db(x, ms=1.0):
    w = max(1, int(ms * SR / 1000))
    m = len(x) // w
    return 20 * np.log10(np.sqrt(np.mean(x[: m * w].reshape(m, w) ** 2, axis=1)) + 1e-9), w


def export(x, path):
    x = np.clip(x, -1.0, 1.0).astype(np.float32)
    subprocess.run([FF, "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", "-fflags", "+bitexact",
                    "-flags:a", "+bitexact", path], input=x.tobytes(), check=True)


def lufs_of(x):
    """Volume integrato EBU R128 misurato da ffmpeg. Le clip sono più corte del blocco di
    400 ms della norma: si misurano con 0,5 s di silenzio prima e dopo (stesso metodo per
    tutte, quindi i confronti tra varianti valgono)."""
    pad = np.zeros(int(0.5 * SR))
    y = np.clip(np.concatenate([pad, x, pad]), -1, 1).astype(np.float32)
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"],
                       input=y.tobytes(), capture_output=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr.decode("utf8", "replace"))
    return float(m[-1]) if m else float("nan")


def find_onset(fid, t_guess, rel_db=30.0, max_back=0.20, max_gap=0.040):
    """Attacco del passo vicino a t_guess. Cerca il picco principale in [t-0.05, t+0.15], poi
    risale all'indietro (al massimo max_back) prendendo il primo blocco di 5 ms sopra
    picco - rel_db, scavalcando buchi più corti di max_gap: così il colpo di tallone che
    precede la pianta resta dentro la clip. L'attacco è poi raffinato al millisecondo.
    Restituisce (attacco, picco) in secondi."""
    a0 = t_guess - 0.30
    seg = fft_filter(sec(fid, a0 - 0.2, t_guess + 0.5), hp=60)[int(0.2 * SR):]
    e5, w5 = env_db(seg, 5.0)
    i0, i1 = int(0.25 * SR / w5), int(0.45 * SR / w5)
    p = i0 + int(np.argmax(e5[i0:i1]))
    thr = e5[p] - rel_db
    first, gap, j = p, 0, p
    while j > 0 and (p - j) * w5 / SR < max_back:
        j -= 1
        if e5[j] > thr:
            first, gap = j, 0
        else:
            gap += 1
            if gap * w5 / SR > max_gap:
                break
    # raffinamento: primo millisecondo sopra (picco a 1 ms - rel_db - 6) nel blocco trovato o in quello prima
    e1, w1 = env_db(seg, 1.0)
    pk1 = e1[p * w5 // w1: (p + 1) * w5 // w1].max()
    lo = max(0, (first - 1) * w5 // w1)
    hi = (first + 1) * w5 // w1
    k = lo + int(np.argmax(e1[lo:hi] > pk1 - rel_db - 6))
    t_pk = a0 + (p * w5 + int(np.argmax(np.abs(seg[p * w5:(p + 1) * w5])))) / SR
    return a0 + k * w1 / SR, t_pk


def second_event(x, after_s=0.20, rise_db=9.0, rel_db=22.0):
    """Primo nuovo transitorio dopo after_s (un secondo passo, una strisciata forte): salto di
    rise_db in 15 ms che arriva sopra (picco della clip - rel_db). None se non c'è."""
    e, w = env_db(x, 5.0)
    k = 3
    pk = e.max()
    for i in range(int(after_s * SR / w), len(e)):
        if e[i] > pk - rel_db and e[i] - e[i - k] > rise_db:
            return (i - k) * w / SR
    return None


def max_run_over(x, lim=0.97):
    run = best = 0
    for v in np.abs(x) > lim:
        run = run + 1 if v else 0
        best = max(best, run)
    return best


def record(name, x, fid, rng, what, edits, extra=None):
    path = os.path.join(OUT, name)
    export(x, path)
    item = {"file": name, "src": fid, "range_s": [round(rng[0], 3), round(rng[1], 3)], "use": what,
            "edits": edits, "dur": round(len(x) / SR, 3), "channels": 1,
            "peak_dbfs": round(db(np.max(np.abs(x))), 1), "lufs": round(lufs_of(x), 1)}
    if extra:
        item.update(extra)
    manifest.append(item)
    print(f"{name:28s} {len(x)/SR:5.2f}s  picco {item['peak_dbfs']:6.1f} dBFS  {item['lufs']:6.1f} LUFS  "
          f"({fid} {rng[0]:.3f}-{rng[1]:.3f})")


# ------------------------------------------------------------------ passi
PRE = 0.005     # il file comincia 5 ms prima dell'attacco
STEP_PEAK = -3.0
STEP_SPREAD = 2.0   # LUFS: tutte le varianti entro 2 dB dalla più piana


def make_step(fid, t, win, hp, hold, tau, what, shelf=None):
    """Ritaglia un passo: attacco preciso, finestra win, passa-alto, decadimento dopo il picco
    principale (hold, tau) per spegnere la stanza e il fondo, nessun secondo evento in coda."""
    t_on, t_pk = find_onset(fid, t)
    a = t_on - PRE
    pad = 0.3
    x = fft_filter(sec(fid, a - pad, a + win + pad), hp=hp, shelf=shelf)[int(pad * SR): int(pad * SR) + int(win * SR)]
    x = x - np.mean(x)
    cut = second_event(x)
    note = ""
    if cut is not None:
        x = x[: int((cut - 0.010) * SR)]
        note = f", coda accorciata a {len(x) / SR * 1000:.0f} ms (evento successivo a {cut * 1000:.0f} ms)"
    x = x * decay_env(len(x), (t_pk - a) + hold, tau)
    x = fades(x, 0.003, 0.06)
    x = normalize_peak(x, STEP_PEAK)
    edits = (f"mono, attacco a {t_on:.3f} s (picco a {t_pk:.3f} s), inizio 5 ms prima, finestra "
             f"{win * 1000:.0f} ms, passa-alto {hp} Hz"
             + (f", bassi {shelf[2]:+g} dB sotto {shelf[0]} Hz (mensola fino a {shelf[1]} Hz)" if shelf else "")
             + f", decadimento da {hold * 1000:.0f} ms dopo il picco "
             f"(tau {tau * 1000:.0f} ms), dissolvenze 3/60 ms{note}")
    return dict(x=x, fid=fid, rng=(a, a + len(x) / SR), what=what, edits=edits, t_on=t_on)


WALK = "passo su pavimento di assi (camminata)"
JB_SHELF = (150, 320, -6.0)
steps = [
    # IENBA: scarpe su pavimento di legno, passi isolati (silenzio tra un passo e l'altro);
    # tallone morbido e poi la pianta ~100 ms dopo
    make_step("485421", 7.204, 0.42, 60, 0.10, 0.09, WALK + ", scarpe con fibbia"),
    make_step("485421", 12.605, 0.42, 60, 0.10, 0.09, WALK + ", scarpe con fibbia"),
    make_step("485421", 16.371, 0.42, 60, 0.10, 0.09, WALK + ", scarpe con fibbia"),
    # jb_stems: scarponi in una vecchia baracca di legno, camminata lenta. Rimbombo molto più
    # scuro degli altri (84% dell'energia sotto i 250 Hz): mensola -6 dB sui bassi perché
    # mescolati a caso con gli altri non sembri di cambiare pavimento a ogni passo
    make_step("614291", 5.713, 0.40, 60, 0.12, 0.08, WALK + ", scarponi in una vecchia baracca", JB_SHELF),
    make_step("614291", 12.198, 0.40, 60, 0.12, 0.08, WALK + ", scarponi in una vecchia baracca", JB_SHELF),
    make_step("614291", 26.897, 0.40, 60, 0.12, 0.08, WALK + ", scarponi in una vecchia baracca", JB_SHELF),
    # Nox_Sound: foley in studio su legno; passa-alto più alto (70 Hz) per un rombo sotto i 60 Hz
    make_step("543685", 7.852, 0.40, 70, 0.10, 0.08, WALK + ", stivali"),
    make_step("543685", 11.260, 0.40, 70, 0.10, 0.08, WALK + ", scarpe da città"),
    make_step("543685", 23.052, 0.40, 70, 0.10, 0.08, WALK + ", scarponi da montagna"),
    # Fission9: scarponi da trekking su un'asse cava (adatto anche al portico)
    make_step("521589", 0.938, 0.30, 60, 0.08, 0.07, "passo su asse cava (portico, gradino)"),
]

# volume: picco -3 dBFS, poi le più forti si abbassano fino a stare entro STEP_SPREAD dalla più piana
lu = [lufs_of(s["x"]) for s in steps]
floor_lu = min(lu)
for s, l in zip(steps, lu):
    g = 0.0
    if l > floor_lu + STEP_SPREAD:
        g = (floor_lu + STEP_SPREAD) - l
        s["x"] = s["x"] * 10 ** (g / 20)
    s["edits"] += f", picco -3 dBFS" + (f" poi {g:+.1f} dB per uniformare il volume" if g < -0.05 else "")
for n, s in enumerate(steps, 1):
    record(f"passo_legno_{n:02d}.wav", s["x"], s["fid"], s["rng"], s["what"], s["edits"])


# ------------------------------------------------------------------ scricchiolii
CREAK_PEAK = -6.0


CREAK_SPREAD = 2.0   # LUFS: le più forti abbassate fino a stare entro 2 dB dalla più piana
creaks = []


def creak(name, fid, a, b, hp, fi, fo, what, lp=None):
    pad = 0.3
    x = fft_filter(sec(fid, a - pad, b + pad), hp=hp, lp=lp)[int(pad * SR): int(pad * SR) + int((b - a) * SR)]
    # niente silenzio in testa: si parte 6 ms prima del primo millisecondo sopra picco - 30 dB
    e, w = env_db(x, 1.0)
    k = max(0, int(np.argmax(e > e.max() - 30)) * w - int(0.006 * SR))
    x, a = x[k:], a + k / SR
    x = fades(x - np.mean(x), fi, fo)
    x = normalize_peak(x, CREAK_PEAK)
    creaks.append(dict(name=name, x=x, fid=fid, rng=(a, b), what=what, edits=
           f"mono, tratto {a:.3f}-{b:.3f} s (inizio 6 ms prima dello scricchiolio), passa-alto {hp} Hz" + (f", passa-basso {lp / 1000:g} kHz" if lp else "") +
           f", dissolvenze {fi * 1000:.0f}/{fo * 1000:.0f} ms, picco {CREAK_PEAK:g} dBFS"))


# finisce prima di 2,65 s: lì, dopo 100 ms quasi muti, parte un secondo scricchiolio separato
creak("asse_scricchiolio_01.wav", "822745", 2.160, 2.640, 80, 0.010, 0.060,
      "asse vecchia che scricchiola sotto il peso: scatti fitti con un gemito basso")
creak("asse_scricchiolio_02.wav", "822745", 9.645, 10.385, 80, 0.010, 0.080,
      "asse vecchia che scricchiola: serie di scatti del legno che slitta")
creak("asse_scricchiolio_03.wav", "802577", 0.0, 0.633, 80, 0.020, 0.100,
      "asse che geme: cigolio tonale e lungo")
creak("asse_scricchiolio_04.wav", "506665", 0.0, 0.90, 80, 0.005, 0.150,
      "singolo scricchiolio di un'asse calpestata, con la coda che si spegne")
creak("asse_scricchiolio_05.wav", "646696", 0.040, 0.850, 80, 0.005, 0.080,
      "asse che scricchiola: scatti secchi e regolari")

lu = [lufs_of(c["x"]) for c in creaks]
floor_lu = min(lu)
for c, l in zip(creaks, lu):
    g = 0.0
    if l > floor_lu + CREAK_SPREAD:
        g = (floor_lu + CREAK_SPREAD) - l
        c["x"] = c["x"] * 10 ** (g / 20)
        c["edits"] += f" poi {g:+.1f} dB per uniformare il volume"
    record(c["name"], c["x"], c["fid"], c["rng"], c["what"], c["edits"])

with open(os.path.join(HERE, "manifest_passi_legno.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
