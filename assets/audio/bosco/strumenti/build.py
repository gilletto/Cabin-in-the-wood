"""Costruisce i suoni del bosco (taglio degli alberi, ambiente) dalle registrazioni
CC0 scaricate da Freesound in ../originali/.
uso: python -I build.py <cartella originali> <cartella di uscita>
Serve numpy e ffmpeg (nel PATH oppure in C:\\ffmpeg\\bin). Scrive anche manifest.json
accanto a questo script, con sorgente, tratto e modifiche di ogni file."""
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


def src(fid, stereo=False):
    """Originale: originali/freesound_<id>_<autore>.ogg, decodificato in float32 a 44,1 kHz."""
    key = (fid, stereo)
    if key not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        ch = 2 if stereo else 1
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", str(ch), "-"], capture_output=True, check=True).stdout
        x = np.frombuffer(raw, dtype=np.float32).copy()
        _cache[key] = x.reshape(-1, 2) if stereo else x
    return _cache[key]


def sec(fid, a, b, stereo=False):
    x = src(fid, stereo)
    return x[max(0, int(a * SR)): int(b * SR)].copy()


def fft_filter(x, hp=None, lp=None):
    """Filtro a fase zero con bordi morbidi nel dominio della frequenza (mono o stereo)."""
    if x.ndim == 2:
        return np.stack([fft_filter(x[:, c], hp, lp) for c in range(x.shape[1])], axis=1)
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


def fades(x, fi=0.005, fo=0.05):
    x = x.copy()
    a, b = int(fi * SR), int(fo * SR)
    shp = (-1, 1) if x.ndim == 2 else (-1,)
    if a:
        x[:a] *= (0.5 - 0.5 * np.cos(np.linspace(0, np.pi, a))).reshape(shp)
    if b:
        x[-b:] *= (0.5 + 0.5 * np.cos(np.linspace(0, np.pi, b))).reshape(shp)
    return x


def decay_env(n, hold_s, tau_s):
    t = np.arange(n) / SR
    return np.where(t < hold_s, 1.0, np.exp(-(t - hold_s) / tau_s)).astype(np.float32)


def normalize_peak(x, peak_db=-3.0):
    return (x * (10 ** (peak_db / 20) / (np.max(np.abs(x)) + 1e-12))).astype(np.float32)


def make_loop(x, xfade_s=2.0):
    """Anello senza giunture: la coda (xfade_s) sfuma a potenza costante nella testa."""
    n = int(xfade_s * SR)
    body = x[: len(x) - n].copy()
    tail = x[len(x) - n:]
    t = np.linspace(0, 1, n, endpoint=False)
    gi, go = np.sin(0.5 * np.pi * t), np.cos(0.5 * np.pi * t)
    if x.ndim == 2:
        gi, go = gi[:, None], go[:, None]
    body[:n] = body[:n] * gi + tail * go
    return body


def export(x, path):
    x = np.clip(x, -1.0, 1.0).astype(np.float32)
    ch = x.shape[1] if x.ndim == 2 else 1
    subprocess.run([FF, "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", str(ch), "-i", "-",
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", path], input=x.tobytes(), check=True)


def lufs(path):
    """Volume integrato EBU R128 (LUFS) misurato da ffmpeg."""
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-i", path, "-af", "ebur128=framelog=quiet",
                        "-f", "null", "-"], capture_output=True, text=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr)
    return float(m[-1]) if m else float("nan")


def save(name, x, fid, rng, what, edits):
    path = os.path.join(OUT, name)
    export(x, path)
    lu = lufs(path)
    manifest.append({"file": name, "src": fid, "range_s": [round(rng[0], 3), round(rng[1], 3)], "use": what,
                     "edits": edits, "dur": round(len(x) / SR, 3), "channels": 2 if x.ndim == 2 else 1,
                     "peak_dbfs": round(db(np.max(np.abs(x))), 1), "lufs": round(lu, 1)})
    print(f"{name:30s} {len(x)/SR:6.2f}s  picco {db(np.max(np.abs(x))):6.1f} dBFS  {lu:6.1f} LUFS  "
          f"({fid} {rng[0]:.3f}-{rng[1]:.3f})")


def onset(fid, t_guess, search_s=0.06):
    """Inizio preciso del colpo vicino a t_guess: primo campione sopra metà del picco locale."""
    x = src(fid)
    a = max(0, int((t_guess - search_s) * SR))
    seg = np.abs(x[a: a + int(2 * search_s * SR)])
    i = int(np.argmax(seg > 0.5 * seg.max()))
    return (a + i) / SR


# ------------------------------------------------------------------ colpi d'ascia
def hit(name, fid, t, win, hp, hold, tau, peak, what, extra=""):
    t0 = onset(fid, t)
    a, b = t0 - 0.010, t0 - 0.010 + win
    pad = int(0.5 * SR)
    x = fft_filter(sec(fid, a - 0.5, b + 0.5), hp=hp)[pad: pad + int(win * SR)]
    x = x - np.mean(x)
    x = x * decay_env(len(x), hold, tau)
    x = fades(x, 0.005, 0.08)
    save(name, normalize_peak(x, peak), fid, (a, b), what,
         f"mono, colpo a {t0:.3f} s, finestra {win * 1000:.0f} ms, passa-alto {hp} Hz, decadimento dopo "
         f"{hold * 1000:.0f} ms (tau {tau * 1000:.0f} ms) per abbassare il fondo (uccelli, vento), "
         f"dissolvenze 5/80 ms, picco {peak:g} dBFS{extra}")


AX = "colpo d'ascia pieno nel tronco"
hit("ascia_colpo_01.wav", "706978", 4.467, 0.70, 50, 0.10, 0.16, -3, AX)
hit("ascia_colpo_02.wav", "706978", 9.186, 0.70, 50, 0.10, 0.16, -3, AX)
hit("ascia_colpo_03.wav", "706978", 14.064, 0.70, 50, 0.10, 0.16, -3, AX)
hit("ascia_colpo_04.wav", "708273", 1.615, 0.70, 50, 0.10, 0.16, -3, AX)
hit("ascia_colpo_05.wav", "708273", 10.062, 0.70, 50, 0.10, 0.16, -3, AX)
hit("ascia_colpo_06.wav", "753925", 5.874, 0.60, 50, 0.08, 0.14, -3, AX)
LT = "colpo d'ascia debole/di striscio"
hit("ascia_colpo_leggero_01.wav", "708203", 1.987, 0.60, 60, 0.06, 0.12, -9, LT,
    " (6 dB sotto i colpi pieni apposta)")
hit("ascia_colpo_leggero_02.wav", "708203", 3.582, 0.60, 60, 0.06, 0.12, -9, LT,
    " (6 dB sotto i colpi pieni apposta)")


# ------------------------------------------------------------------ tratti (scricchiolii, caduta, tonfi, fruscio)
def piece(name, fid, a, b, hp, fi, fo, peak, what, lp=None):
    x = fft_filter(sec(fid, a, b), hp=hp, lp=lp)
    x = fades(x - np.mean(x), fi, fo)
    save(name, normalize_peak(x, peak), fid, (a, b), what,
         f"mono, tratto {a:g}-{b:g} s, passa-alto {hp} Hz" + (f", passa-basso {lp / 1000:g} kHz" if lp else "") +
         f", dissolvenze {fi * 1000:.0f}/{fo * 1000:.0f} ms, picco {peak:g} dBFS")


piece("albero_scricchiolio_01.wav", "140047", 9.25, 12.25, 35, 0.03, 0.6, -3,
      "scricchiolio profondo del tronco (gemito del legno che cede)")
piece("albero_scricchiolio_02.wav", "869103", 2.45, 5.45, 60, 0.01, 0.4, -3,
      "fibre della cerniera che si strappano: schiocchi secchi in serie", lp=12000)
piece("albero_scricchiolio_03.wav", "670300", 0.0, 2.85, 50, 0.01, 0.4, -3,
      "crepitio del tronco che comincia a piegarsi")
piece("albero_caduta_01.wav", "670300", 2.6, 8.6, 30, 0.02, 1.2, -2,
      "albero che cade: fruscio dei rami e schianto sul terreno")
piece("albero_caduta_02.wav", "869103", 5.5, 10.7, 30, 0.05, 1.2, -2,
      "pino secco che cede scrocchiando e schianta a terra", lp=12000)
piece("albero_caduta_03.wav", "515313", 1.2, 7.2, 60, 0.02, 1.2, -2,
      "albero che cade: schiocco, fruscio e tonfo smorzato")
piece("albero_tonfo_01.wav", "550918", 0.744, 2.0, 30, 0.005, 0.3, -2, "tonfo di un tronco pesante a terra")
piece("albero_tonfo_02.wav", "584891", 3.911, 5.0, 30, 0.005, 0.3, -2, "tonfo di un grosso ciocco sul terreno")
piece("foglie_fruscio_01.wav", "445788", 5.6, 8.8, 80, 0.15, 0.6, -3, "fruscio di rami e foglie scossi")


# ------------------------------------------------------------------ ambiente in loop
def bed(name, fid, a, b, hp, stereo, what, xf=2.0, target_lufs=-14.0, peak_max=-6.0):
    x = fft_filter(sec(fid, a, b, stereo), hp=hp)
    x = x - np.mean(x, axis=0)
    x = make_loop(x, xf)
    # guadagno verso target_lufs, ma senza superare peak_max (vince il più basso)
    tmp = os.path.join(OUT, "_tmp_misura.wav")
    export(normalize_peak(x, -1.0), tmp)
    l0 = lufs(tmp)
    os.remove(tmp)
    g_lufs = target_lufs - l0
    g_peak = peak_max - (-1.0)
    g = min(g_lufs, g_peak)
    y = normalize_peak(x, -1.0 + g)
    lim = "volume" if g_lufs <= g_peak else "picco"
    save(name, y, fid, (a, b), what,
         f"{'stereo' if stereo else 'mono'}, tratto {a:g}-{b:g} s, passa-alto {hp} Hz, anello con dissolvenza "
         f"incrociata di {xf:g} s, guadagno verso -14 LUFS con picco al massimo -6 dBFS (decide il {lim})")


bed("bosco_ambiente_01.wav", "627064", 110.0, 162.0, 150, True,
    "letto in loop: bosco calmo con uccelli lontani e vento leggero")
bed("torrente_01.wav", "734931", 0.5, 31.5, 60, False, "letto in loop: ruscello che scorre sui sassi")

with open(os.path.join(HERE, "manifest.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
