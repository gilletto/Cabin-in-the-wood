"""Costruisce i colpi del banco da intaglio (accetta, scalpello col mazzuolo, tocchi di legno)
dalle registrazioni CC0 scaricate da Freesound in ../originali/.
uso: python -I build_banco_colpi.py <cartella originali> <cartella di uscita>
Serve numpy e ffmpeg (nel PATH oppure in C:\\ffmpeg\\bin). Scrive anche manifest_banco_colpi.json
accanto a questo script, con sorgente, tratto, modifiche e misure di ogni file.

Crea solo i file con prefisso banco_ascia_, banco_scalpello_, banco_tocco_ (gli altri file della
cartella non li tocca)."""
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


def src(fid, ch="mix"):
    """Originale: originali/freesound_<id>_<autore>.ogg, decodificato in float32 a 44,1 kHz, mono.
    ch = "mix" (media dei due canali), "L" o "R" (un canale solo, per le prese stereo poco correlate)."""
    key = (fid, ch)
    if key not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", "2", "-"], capture_output=True, check=True).stdout
        st = np.frombuffer(raw, dtype=np.float32).reshape(-1, 2)
        x = st.mean(axis=1) if ch == "mix" else st[:, 0 if ch == "L" else 1]
        _cache[key] = x.astype(np.float32).copy()
    return _cache[key]


def sec(fid, a, b, ch="mix"):
    x = src(fid, ch)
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


def fades(x, fi=0.002, fo=0.05):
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
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", "-fflags", "+bitexact", path],
                   input=x.tobytes(), check=True)


def lufs(x):
    """Volume EBU R128 (LUFS) misurato da ffmpeg. Le clip sono più corte del blocco di misura
    (400 ms), quindi si misura la clip seguita da silenzio fino a 1 s: è il volume di un
    colpo isolato, confrontabile tra le clip di questo gruppo."""
    y = np.zeros(max(len(x), SR), dtype=np.float32)
    y[: len(x)] = x
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"],
                       input=y.tobytes(), capture_output=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr.decode("utf8", "replace"))
    return float(m[-1]) if m else float("nan")


def onset(fid, t_guess, ch="mix", search_s=0.06):
    """Inizio vero del colpo vicino a t_guess: primo campione (passa-alto 300 Hz) sopra metà
    del picco locale, poi indietro fino a dove l'inviluppo scende sotto il 6 % del picco."""
    x = fft_filter(sec(fid, t_guess - search_s - 0.2, t_guess + search_s + 0.2, ch), hp=300)
    x = x[int(0.2 * SR): -int(0.2 * SR)]
    a0 = t_guess - search_s
    ax = np.abs(x)
    pk = ax.max()
    i50 = int(np.argmax(ax > 0.5 * pk))
    w = int(0.001 * SR)
    j = i50
    lim = max(0, i50 - int(0.015 * SR))
    while j > lim and ax[max(0, j - w): j].max() > 0.06 * pk:
        j -= w
    return a0 + j / SR


def save(name, x, fid, rng, what, edits):
    path = os.path.join(OUT, name)
    export(x, path)
    lu = lufs(x)
    manifest.append({"file": name, "src": fid, "range_s": [round(rng[0], 3), round(rng[1], 3)], "use": what,
                     "edits": edits, "dur": round(len(x) / SR, 3), "channels": 1,
                     "peak_dbfs": round(db(np.max(np.abs(x))), 1), "lufs": round(lu, 1)})
    print(f"{name:24s} {len(x)/SR:5.2f}s  picco {db(np.max(np.abs(x))):5.1f} dBFS  {lu:6.1f} LUFS  "
          f"({fid} {rng[0]:.3f}-{rng[1]:.3f})")


# ------------------------------------------------------------------ un colpo
def hit(name, fid, t, win, hp, hold, tau, peak, what, ch="mix", lp=None, fo=None):
    """Taglia un colpo: parte 5 ms prima dell'attacco, finestra 'win' con la coda naturale,
    passa-alto (e passa-basso), discesa esponenziale dopo 'hold' per chiudere la coda pulita,
    dissolvenze 2 ms / fo, picco normalizzato. Ritorna la clip: la salva group()."""
    t0 = onset(fid, t, ch)
    a, b = t0 - 0.005, t0 - 0.005 + win
    pad = int(0.5 * SR)
    x = fft_filter(sec(fid, a - 0.5, b + 0.5, ch), hp=hp, lp=lp)[pad: pad + int(round(win * SR))]
    x = x - np.mean(x)
    x = x * decay_env(len(x), hold, tau)
    fo = fo if fo is not None else min(0.08, win * 0.3)
    x = fades(x, 0.002, fo)
    chs = {"mix": "mono (media dei canali)", "L": "solo canale sinistro", "R": "solo canale destro"}[ch]
    edits = (f"{chs}, attacco a {t0:.3f} s, inizio 5 ms prima, finestra {win * 1000:.0f} ms, passa-alto {hp} Hz"
             + (f", passa-basso {lp / 1000:g} kHz" if lp else "")
             + f", discesa dopo {hold * 1000:.0f} ms (tau {tau * 1000:.0f} ms), dissolvenze 2/{fo * 1000:.0f} ms")
    return dict(name=name, x=normalize_peak(x, peak), fid=fid, rng=(a, b), what=what, edits=edits, peak=peak)


def group(clips, spread_lu=1.5):
    """Pareggia il volume delle varianti di un prefisso: tutte al picco nominale, poi quelle
    più forti della mediana di oltre spread_lu vengono abbassate fino a mediana + spread_lu
    (alzare non si può senza superare il picco). Poi salva."""
    lu = [lufs(c["x"]) for c in clips]
    med = float(np.median(lu))
    for c, l in zip(clips, lu):
        g = min(0.0, med + spread_lu - l)
        x = c["x"] * 10 ** (g / 20)
        pk = c["peak"] + g
        extra = (f", picco {c['peak']:g} dBFS" if g > -0.05 else
                 f", picco {pk:.1f} dBFS (abbassato di {-g:.1f} dB per pareggiare il volume con le altre varianti)")
        save(c["name"], x.astype(np.float32), c["fid"], c["rng"], c["what"], c["edits"] + extra)


# ------------------------------------------------------------------ accetta sul ceppo/banco
AX = "colpo d'accetta che entra in un pezzo di legno sul ceppo/banco"
HV = "767325"   # Hano_van_Dalen: accetta piccola su un ceppetto appoggiato su una spugna
group([
    hit("banco_ascia_01.wav", HV, 9.403, 0.40, 100, 0.08, 0.10, -3, AX),
    hit("banco_ascia_02.wav", HV, 13.625, 0.40, 100, 0.08, 0.10, -3, AX),
    # mael46: accetta su un ritaglio sul banco di lavoro (il banco risuona: coda più lunga)
    hit("banco_ascia_03.wav", "640450", 0.680, 0.55, 80, 0.20, 0.12, -3, AX + " (il banco risuona)"),
    # ElSchorscho: colpi leggeri d'ascia su faggio (secchi, coda cortissima)
    hit("banco_ascia_04.wav", "847817", 2.530, 0.30, 100, 0.06, 0.08, -3, AX + " (colpo leggero, secco)"),
    hit("banco_ascia_05.wav", "847817", 3.455, 0.30, 100, 0.06, 0.08, -3, AX + " (colpo leggero, secco)"),
    # ElSchorscho: colpo medio su faggio
    hit("banco_ascia_06.wav", "847818", 2.340, 0.40, 120, 0.08, 0.10, -3, AX + " (colpo medio, faggio)"),
    # DDT197: ascia su legna da ardere, tonfo leggero
    hit("banco_ascia_07.wav", "445782", 0.927, 0.40, 120, 0.08, 0.10, -3, AX + " (legna da ardere, tonfo)"),
    hit("banco_ascia_08.wav", "445782", 16.957, 0.40, 120, 0.08, 0.10, -3, AX + " (legna da ardere, tonfo)"),
])


# ------------------------------------------------------------------ scalpello battuto col mazzuolo
CH = "colpo di mazzuolo di legno sul manico dello scalpello che entra nel legno"
CS = "675978"   # craigsmith: "Chiseling; Striking chisel with wooden hammer" (libreria d'epoca, banda ~10 kHz)
# Verifica: i colpi a 4.172 s (due transitori a 15 ms, un "flam") e 13.391 s (crepitio di 35 ms e
# rimbalzo a 50 ms) sono stati sostituiti da 9.383 s e 17.558 s, colpi singoli senza risalite nella coda.
group([hit(f"banco_scalpello_{n:02d}.wav", CS, t, 0.32, 80, 0.10, 0.07, -3, CH)
       for n, t in enumerate([3.109, 9.383, 10.377, 12.904, 17.558, 18.086, 20.622, 22.206], start=1)])


# ------------------------------------------------------------------ tocchi leggeri legno su legno
TK = "tocco leggero legno su legno (colpo a vuoto, attrezzo appoggiato)"
group([
    hit("banco_tocco_01.wav", "319213", 4.111, 0.20, 100, 0.06, 0.05, -6, TK + ": bastone su legno"),
    hit("banco_tocco_02.wav", "319213", 14.916, 0.20, 100, 0.06, 0.05, -6, TK + ": bastone su legno"),
    hit("banco_tocco_03.wav", "535629", 2.320, 0.20, 100, 0.06, 0.05, -6, TK + ": mazzuolo su un'asse", ch="L"),
    hit("banco_tocco_04.wav", "535629", 8.931, 0.20, 100, 0.06, 0.05, -6, TK + ": mazzuolo su un'asse", ch="L"),
    hit("banco_tocco_05.wav", "704935", 0.843, 0.15, 100, 0.05, 0.04, -6, TK + ": nocca/oggetto sul tavolo"),
    hit("banco_tocco_06.wav", "676730", 26.151, 0.18, 100, 0.05, 0.05, -6, TK + ": mazzuolo su una trave"),
])

with open(os.path.join(HERE, "manifest_banco_colpi.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
