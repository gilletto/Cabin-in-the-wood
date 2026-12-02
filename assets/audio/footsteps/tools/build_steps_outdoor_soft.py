"""Builds the player's footsteps outdoors on the soft surfaces (dry leaves, grass,
dirt/path) from the CC0 recordings from Freesound in ../originals/.
usage: python -I build_steps_outdoor_soft.py <originals folder> <output folder>
Needs numpy and ffmpeg (on the PATH or in C:\\ffmpeg\\bin). Writes manifest_steps_outdoor_soft.json
next to this script, with source, section, edits, peak and LUFS of each file.

Each clip is ONE step isolated from a walking recording: it starts ~6 ms before
the attack (the game plays it at the exact moment of the step), ends before the next
step with a cosine fade. Peak -3 dBFS, then within each prefix the
loudness (LUFS) values are brought closer by lowering only the loudest clips (never raising:
the peak would end up above -3 dBFS)."""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(OUT, exist_ok=True)
PRE = 0.006          # lead before the attack (s)
PEAK = -3.0          # peak of each clip (dBFS) before the evening-out
SPREAD = 1.5         # maximum LUFS spread within a prefix (dB)
_cache = {}


# ------------------------------------------------------------------ tools (as in forest/tools/build.py)
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid):
    """Original freesound_<id>_*.ogg decoded at 44.1 kHz; mono = average of the two channels
    (done here, not with ffmpeg's downmix, so the level stays that of the channels)."""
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
    if ia < 0:   # margin before the start of the file: zeros
        seg = np.concatenate([np.zeros(-ia, np.float32), seg])
    return seg


def fft_filter(x, hp=None, lp=None):
    """Zero-phase filter with soft edges in the frequency domain."""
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
    """Integrated EBU R128 loudness (LUFS) measured by ffmpeg on the clip repeated `loops` times
    in a row: a step lasts less than the 400 ms measurement block, which alone would give -70
    (i.e. "nothing"). Repeated, the measurement is the average loudness of the step played continuously."""
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-stream_loop", str(loops - 1), "-i", path,
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"], capture_output=True, text=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr)
    return float(m[-1]) if m else float("nan")


def env_max(x, ms=1.0):
    w = max(1, int(ms * SR / 1000))
    m = len(x) // w
    return np.abs(x[: m * w]).reshape(m, w).max(axis=1), w


def find_attack(fid, t_guess, before=0.04, after=0.12):
    """Start of the step near t_guess: first ms where the envelope of the high-pass (150 Hz)
    exceeds 12% of the step's maximum (or 4 times the background of the previous 100 ms)."""
    a = t_guess - before
    h = fft_filter(sec(fid, a - 0.2, t_guess + after + 0.2), hp=150)[int(0.2 * SR):]
    e, w = env_max(h, 1.0)
    floor = np.median(e[: int(0.03 * SR / w)]) if t_guess > 0.1 else 0.0
    win = e[: int((before + after) * SR / w)]
    thr = max(0.12 * win.max(), 4 * floor)
    i = int(np.argmax(win > thr))
    return a + i * w / SR


def adaptive_end(x, minlen, maxlen):
    """Where the step dies out: after the maximum, first point where the RMS (10 ms) stays for
    60 ms below the higher of (maximum - 34 dB) and (1.6 x the background measured in the tail)."""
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


# ------------------------------------------------------------------ a single step
clips = []   # [prefix, name, signal, manifest entry]


def step(prefix, fid, t, until, what, hp=70, lp=None, minlen=0.25, maxlen=0.5, fo=0.07, note=""):
    """t: approximate attack (from the segmentation); until: attack of the next step
    in the original (the clip ends at least 25 ms before)."""
    t0 = find_attack(fid, t)
    a = t0 - PRE
    limit = min(maxlen, until - 0.025 - a)
    pad = 0.3
    x = fft_filter(sec(fid, a - pad, a + limit + pad), hp=hp, lp=lp)[int(pad * SR): int(pad * SR) + int(limit * SR)]
    x = x - np.mean(x)
    L = adaptive_end(x, min(minlen, limit), limit)
    x = x[: int(L * SR)]
    fo_eff = min(fo, 0.35 * L)
    x = normalize_peak(fades(x, 0.003, fo_eff))
    n = len([c for c in clips if c[0] == prefix]) + 1
    name = f"{prefix}{n:02d}.wav"
    edits = (f"mono (channel average), attack at {t0:.3f} s, start {PRE * 1000:.0f} ms before, "
             f"high-pass {hp} Hz" + (f", low-pass {lp / 1000:g} kHz" if lp else "") +
             f", DC component removed, duration {L * 1000:.0f} ms (cut where the step dies out, at most "
             f"{limit * 1000:.0f} ms: ceiling {maxlen * 1000:.0f} ms and before the next step at {until:.2f} s), "
             f"fades 3/{fo_eff * 1000:.0f} ms, peak -3 dBFS" + note)
    clips.append([prefix, name, x, {"file": name, "src": fid, "range_s": [round(a, 3), round(a + L, 3)],
                                      "use": what, "edits": edits}])


# ------------------------------------------------------------------ dry leaves
F = "step_leaves_"
FW = "step on dry leaves: crunchy crackle"
# Picked among all the detected steps: sharp attack (the maximum arrives within ~0.2 s), no
# second event in the tail, no tail of the previous step before the start, and similar
# loudness at the same peak (so the evening-out removes only a few dB).
step(F, "423377", 5.573, 6.467, FW, maxlen=0.6, minlen=0.3, fo=0.12)    # troycavas, outdoors
step(F, "423377", 19.366, 20.664, FW, maxlen=0.6, minlen=0.3, fo=0.12)
step(F, "423377", 27.886, 28.677, FW, maxlen=0.6, minlen=0.3, fo=0.12)
step(F, "833012", 2.534, 3.188, FW, maxlen=0.42, minlen=0.3, fo=0.12)    # JoelMcDaniel, slow and regular pace
step(F, "833012", 20.221, 20.630, FW, maxlen=0.6, minlen=0.3, fo=0.12)
step(F, "833012", 13.140, 13.698, FW, maxlen=0.6, minlen=0.3, fo=0.12)
step(F, "833012", 16.478, 17.086, FW, maxlen=0.6, minlen=0.3, fo=0.12)
step(F, "861414", 11.234, 11.913, FW, maxlen=0.6, minlen=0.3, fo=0.12)  # bassimat, Apulia
FC = "step in boots on a thick layer of chestnut leaves"
NC = " (higher high-pass: low bumps from the hand-held recorder)"
step(F, "679104", 9.694, 10.768, FC, hp=120, maxlen=0.6, minlen=0.3, fo=0.12, note=NC)   # IlMotografo, Brezzo di Bedero
step(F, "679104", 8.434, 9.694, FC, hp=120, maxlen=0.6, minlen=0.3, fo=0.12, note=NC)

# ------------------------------------------------------------------ grass
E = "step_grass_"
EW = "step on grass: soft rustle with a bit of a thud"
# Check 1/12/2026: removed four steps by emilgasi (16.4, 12.4, 55.1, 40.0 s): they were fragments
# of a continuous rustle (the section at 12.4 s started in the middle of an event, the one at 16.4 s
# never died out) or two ticks with the real hit 80-120 ms after the start. In their place other
# clean steps by HenKonen and Master_64, which are also the most "meadow-like".
step(E, "685286", 34.141, 35.266, EW, maxlen=0.45)   # emilgasi
step(E, "682128", 2.012, 2.661, EW, maxlen=0.45)     # HenKonen (background already removed in the original)
step(E, "682128", 3.933, 4.616, EW, maxlen=0.45)
step(E, "682128", 0.550, 1.155, EW, maxlen=0.45)
step(E, "682128", 4.590, 4.990, EW, maxlen=0.45)
step(E, "485487", 8.144, 9.835, EW, maxlen=0.45)     # Master_64 (single steps already isolated)
step(E, "485487", 3.238, 4.796, EW, maxlen=0.45)
step(E, "485487", 9.800, 10.440, EW, maxlen=0.45)
step(E, "485487", 4.750, 5.295, EW, maxlen=0.45)

# ------------------------------------------------------------------ packed earth / path
T = "step_dirt_"
# Check 1/12/2026: removed the three steps by lzmraul 389454 (centroid 300-900 Hz, almost all
# the energy below 200 Hz: a foley thud that, randomly alternated with the others, sounded like
# another surface) and the AgnesLenz step at 21.3 s (two separate hits, the real footfall
# 95 ms after the start). In their place other steps by HenKonen and AgnesLenz.
TS = "step on a dirt path: dry, slightly grainy footfall"
step(T, "682127", 0.134, 0.674, TS, maxlen=0.45)     # HenKonen, dirt road
step(T, "682127", 1.100, 1.612, TS, maxlen=0.45)
step(T, "682127", 2.665, 3.135, TS, maxlen=0.45)
step(T, "682127", 3.140, 3.500, TS, maxlen=0.45)
step(T, "580700", 8.823, 9.296, TS, maxlen=0.45)     # AgnesLenz, "passos na terra"
step(T, "580700", 11.815, 12.343, TS, maxlen=0.45)
step(T, "580700", 9.360, 9.800, TS, maxlen=0.45)
step(T, "580700", 9.785, 10.250, TS, maxlen=0.45)
step(T, "353799", 4.188, 5.152, TS, maxlen=0.45)     # monte32, earth with a bit of fine gravel
step(T, "353799", 3.213, 4.188, TS, maxlen=0.45)


# ------------------------------------------------------------------ LUFS evening-out and writing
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
            m["edits"] += f", then lowered by {-g:.1f} dB to bring the loudness closer to the other variants"
        m.update({"dur": round(len(y) / SR, 3), "channels": 1, "peak_dbfs": round(db(np.max(np.abs(y))), 1),
                  "lufs": round(l1, 1)})
        manifest.append(m)
        print(f"{c[1]:22s} {len(y) / SR:5.2f}s  peak {db(np.max(np.abs(y))):6.1f} dBFS  {l1:6.1f} LUFS  "
              f"({m['src']} {m['range_s'][0]:.3f}-{m['range_s'][1]:.3f})")

with open(os.path.join(HERE, "manifest_steps_outdoor_soft.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
