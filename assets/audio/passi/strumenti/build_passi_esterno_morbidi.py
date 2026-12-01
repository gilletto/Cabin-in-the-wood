"""Costruisce i passi del giocatore all'aperto sulle superfici morbide (foglie secche, erba,
terra/sentiero) dalle registrazioni CC0 di Freesound in ../originali/.
uso: python -I build_passi_esterno_morbidi.py <cartella originali> <cartella di uscita>
Serve numpy e ffmpeg (nel PATH oppure in C:\\ffmpeg\\bin). Scrive manifest_passi_esterno_morbidi.json
accanto a questo script, con sorgente, tratto, modifiche, picco e LUFS di ogni file.

Ogni clip è UN passo isolato da una registrazione di camminata: parte ~6 ms prima
dell'attacco (il gioco la suona nel momento esatto del passo), finisce prima del passo
successivo con una dissolvenza a coseno. Picco -3 dBFS, poi dentro ogni prefisso i
volumi (LUFS) vengono avvicinati abbassando solo le clip più forti (mai alzando:
il picco resterebbe sopra -3 dBFS)."""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(OUT, exist_ok=True)
PRE = 0.006          # anticipo rispetto all'attacco (s)
PEAK = -3.0          # picco di ogni clip (dBFS) prima dell'uniformazione
SPREAD = 1.5         # scarto massimo di LUFS dentro un prefisso (dB)
_cache = {}


# ------------------------------------------------------------------ strumenti (stile bosco/strumenti/build.py)
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid):
    """Originale freesound_<id>_*.ogg decodificato a 44,1 kHz; mono = media dei due canali
    (fatta qui, non col downmix di ffmpeg, così il livello resta quello dei canali)."""
    if fid not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", "2", "-"], capture_output=True, check=True).stdout
        st = np.frombuffer(raw, dtype=np.float32).reshape(-1, 2)
        _cache[fid] = (st.mean(axis=1).astype(np.float32), st)
    return _cache[fid][0]


def sec(fid, a, b):
    x = src(fid)
    ia, ib = int(round(a * SR)), int(round(b * SR))
    seg = x[max(0, ia): max(0, ib)].copy()
    if ia < 0:   # margine prima dell'inizio del file: zeri
        seg = np.concatenate([np.zeros(-ia, np.float32), seg])
    return seg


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


def fades(x, fi=0.003, fo=0.06):
    x = x.copy()
    a, b = int(fi * SR), int(fo * SR)
    if a:
        x[:a] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, a))
    if b:
        x[-b:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, b))
    return x


def normalize_peak(x, peak_db=PEAK):
    return (x * (10 ** (peak_db / 20) / (np.max(np.abs(x)) + 1e-12))).astype(np.float32)


def export(x, path):
    x = np.clip(x, -1.0, 1.0).astype(np.float32)
    subprocess.run([FF, "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", "-fflags", "+bitexact", path],
                   input=x.tobytes(), check=True)


def lufs(path, loops=10):
    """Volume integrato EBU R128 (LUFS) misurato da ffmpeg sulla clip ripetuta `loops` volte
    di fila: un passo dura meno del blocco di 400 ms della misura, che da sola darebbe -70
    (cioè "niente"). Ripetuta, la misura è il volume medio del passo suonato in continuo."""
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-stream_loop", str(loops - 1), "-i", path,
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"], capture_output=True, text=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr)
    return float(m[-1]) if m else float("nan")


def env_max(x, ms=1.0):
    w = max(1, int(ms * SR / 1000))
    m = len(x) // w
    return np.abs(x[: m * w]).reshape(m, w).max(axis=1), w


def attacco(fid, t_guess, before=0.04, after=0.12):
    """Inizio del passo vicino a t_guess: primo ms in cui l'inviluppo del passa-alto (150 Hz)
    supera il 12% del massimo del passo (o 4 volte il fondo dei 100 ms precedenti)."""
    a = t_guess - before
    h = fft_filter(sec(fid, a - 0.2, t_guess + after + 0.2), hp=150)[int(0.2 * SR):]
    e, w = env_max(h, 1.0)
    floor = np.median(e[: int(0.03 * SR / w)]) if t_guess > 0.1 else 0.0
    win = e[: int((before + after) * SR / w)]
    thr = max(0.12 * win.max(), 4 * floor)
    i = int(np.argmax(win > thr))
    return a + i * w / SR


def fine_adattiva(x, minlen, maxlen):
    """Dove il passo si spegne: dopo il massimo, primo punto in cui l'RMS (10 ms) resta per
    60 ms sotto il più alto tra (massimo - 34 dB) e (1,6 x il fondo misurato in coda)."""
    w = int(0.010 * SR)
    m = len(x) // w
    rms = np.sqrt(np.mean(x[: m * w].reshape(m, w) ** 2, axis=1) + 1e-12)
    imax = int(np.argmax(rms))
    floor = max(rms.max() * 10 ** (-34 / 20), np.percentile(rms, 10) * 1.6)
    end = m
    for i in range(imax, m - 6):
        if rms[i: i + 6].max() < floor:
            end = i + 6
            break
    return float(np.clip(end * w / SR, minlen, maxlen))


# ------------------------------------------------------------------ un passo
clips = []   # [prefisso, nome, segnale, voce di manifest]


def passo(prefisso, fid, t, fino, what, hp=70, lp=None, minlen=0.25, maxlen=0.5, fo=0.07, nota=""):
    """t: attacco approssimato (dalla segmentazione); fino: attacco del passo successivo
    nell'originale (la clip finisce almeno 25 ms prima)."""
    t0 = attacco(fid, t)
    a = t0 - PRE
    limit = min(maxlen, fino - 0.025 - a)
    pad = 0.3
    x = fft_filter(sec(fid, a - pad, a + limit + pad), hp=hp, lp=lp)[int(pad * SR): int(pad * SR) + int(limit * SR)]
    x = x - np.mean(x)
    L = fine_adattiva(x, min(minlen, limit), limit)
    x = x[: int(L * SR)]
    fo_eff = min(fo, 0.35 * L)
    x = normalize_peak(fades(x, 0.003, fo_eff))
    n = len([c for c in clips if c[0] == prefisso]) + 1
    name = f"{prefisso}{n:02d}.wav"
    edits = (f"mono (media dei canali), attacco a {t0:.3f} s, inizio {PRE * 1000:.0f} ms prima, "
             f"passa-alto {hp} Hz" + (f", passa-basso {lp / 1000:g} kHz" if lp else "") +
             f", tolta la componente continua, durata {L * 1000:.0f} ms (taglio dove il passo si spegne, al più "
             f"{limit * 1000:.0f} ms: tetto {maxlen * 1000:.0f} ms e prima del passo successivo a {fino:.2f} s), "
             f"dissolvenze 3/{fo_eff * 1000:.0f} ms, picco -3 dBFS" + nota)
    clips.append([prefisso, name, x, {"file": name, "src": fid, "range_s": [round(a, 3), round(a + L, 3)],
                                      "use": what, "edits": edits}])


# ------------------------------------------------------------------ foglie secche
F = "passo_foglie_"
FW = "passo su foglie secche: scricchiolio croccante"
# Scelti fra tutti i passi rilevati: attacco netto (il massimo arriva entro ~0,2 s), nessun
# secondo evento in coda, niente coda del passo precedente prima dell'inizio, e volumi
# simili a parità di picco (così l'uniformazione toglie pochi dB).
passo(F, "423377", 5.573, 6.467, FW, maxlen=0.6, minlen=0.3, fo=0.12)    # troycavas, all'aperto
passo(F, "423377", 19.366, 20.664, FW, maxlen=0.6, minlen=0.3, fo=0.12)
passo(F, "423377", 27.886, 28.677, FW, maxlen=0.6, minlen=0.3, fo=0.12)
passo(F, "833012", 2.534, 3.188, FW, maxlen=0.42, minlen=0.3, fo=0.12)    # JoelMcDaniel, passo lento e regolare
passo(F, "833012", 20.221, 20.630, FW, maxlen=0.6, minlen=0.3, fo=0.12)
passo(F, "833012", 13.140, 13.698, FW, maxlen=0.6, minlen=0.3, fo=0.12)
passo(F, "833012", 16.478, 17.086, FW, maxlen=0.6, minlen=0.3, fo=0.12)
passo(F, "861414", 11.234, 11.913, FW, maxlen=0.6, minlen=0.3, fo=0.12)  # bassimat, Puglia
FC = "passo con scarponi su uno strato spesso di foglie di castagno"
NC = " (passa-alto più alto: colpi bassi del registratore tenuto in mano)"
passo(F, "679104", 9.694, 10.768, FC, hp=120, maxlen=0.6, minlen=0.3, fo=0.12, nota=NC)   # IlMotografo, Brezzo di Bedero
passo(F, "679104", 8.434, 9.694, FC, hp=120, maxlen=0.6, minlen=0.3, fo=0.12, nota=NC)

# ------------------------------------------------------------------ erba
E = "passo_erba_"
EW = "passo sull'erba: fruscio morbido con un po' di tonfo"
# Verifica 1/12/2026: tolti quattro passi di emilgasi (16.4, 12.4, 55.1, 40.0 s): erano frammenti
# di un fruscio continuo (il tratto a 12.4 s partiva a metà di un evento, quello a 16.4 s non
# si spegneva mai) o due tic con il colpo vero 80-120 ms dopo l'inizio. Al loro posto altri
# passi puliti di HenKonen e Master_64, che sono anche i più "da prato".
passo(E, "685286", 34.141, 35.266, EW, maxlen=0.45)   # emilgasi
passo(E, "682128", 2.012, 2.661, EW, maxlen=0.45)     # HenKonen (fondo già tolto nell'originale)
passo(E, "682128", 3.933, 4.616, EW, maxlen=0.45)
passo(E, "682128", 0.550, 1.155, EW, maxlen=0.45)
passo(E, "682128", 4.590, 4.990, EW, maxlen=0.45)
passo(E, "485487", 8.144, 9.835, EW, maxlen=0.45)     # Master_64 (passi singoli già isolati)
passo(E, "485487", 3.238, 4.796, EW, maxlen=0.45)
passo(E, "485487", 9.800, 10.440, EW, maxlen=0.45)
passo(E, "485487", 4.750, 5.295, EW, maxlen=0.45)

# ------------------------------------------------------------------ terra battuta / sentiero
T = "passo_terra_"
# Verifica 1/12/2026: tolti i tre passi di lzmraul 389454 (centroide 300-900 Hz, quasi tutta
# l'energia sotto i 200 Hz: un tonfo da foley che, alternato a caso con gli altri, sembrava
# un'altra superficie) e il passo di AgnesLenz a 21.3 s (due colpi staccati, il vero appoggio
# 95 ms dopo l'inizio). Al loro posto altri passi di HenKonen e AgnesLenz.
TS = "passo su sentiero di terra: appoggio asciutto e un po' granuloso"
passo(T, "682127", 0.134, 0.674, TS, maxlen=0.45)     # HenKonen, strada sterrata
passo(T, "682127", 1.100, 1.612, TS, maxlen=0.45)
passo(T, "682127", 2.665, 3.135, TS, maxlen=0.45)
passo(T, "682127", 3.140, 3.500, TS, maxlen=0.45)
passo(T, "580700", 8.823, 9.296, TS, maxlen=0.45)     # AgnesLenz, "passos na terra"
passo(T, "580700", 11.815, 12.343, TS, maxlen=0.45)
passo(T, "580700", 9.360, 9.800, TS, maxlen=0.45)
passo(T, "580700", 9.785, 10.250, TS, maxlen=0.45)
passo(T, "353799", 4.188, 5.152, TS, maxlen=0.45)     # monte32, terra con un po' di ghiaino
passo(T, "353799", 3.213, 4.188, TS, maxlen=0.45)


# ------------------------------------------------------------------ uniformazione LUFS e scrittura
manifest = []
for pre in (F, E, T):
    grp = [c for c in clips if c[0] == pre]
    lv = []
    for c in grp:
        p = os.path.join(OUT, c[1])
        export(c[2], p)
        lv.append(lufs(p))
    target = min(lv) + SPREAD
    for c, l0 in zip(grp, lv):
        g = min(0.0, target - l0)
        y = (c[2] * 10 ** (g / 20)).astype(np.float32)
        p = os.path.join(OUT, c[1])
        export(y, p)
        l1 = lufs(p)
        m = c[3]
        if g < -0.05:
            m["edits"] += f", poi abbassata di {-g:.1f} dB per avvicinare il volume alle altre varianti"
        m.update({"dur": round(len(y) / SR, 3), "channels": 1, "peak_dbfs": round(db(np.max(np.abs(y))), 1),
                  "lufs": round(l1, 1)})
        manifest.append(m)
        print(f"{c[1]:22s} {len(y) / SR:5.2f}s  picco {db(np.max(np.abs(y))):6.1f} dBFS  {l1:6.1f} LUFS  "
              f"({m['src']} {m['range_s'][0]:.3f}-{m['range_s'][1]:.3f})")

with open(os.path.join(HERE, "manifest_passi_esterno_morbidi.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
