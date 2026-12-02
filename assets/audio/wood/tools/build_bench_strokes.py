"""Builds the carving bench's SCRAPING sounds (knife, gouge, drawknife / plane, scraper,
hand saw, sandpaper) from the CC0 recordings downloaded from Freesound into ../originals/.
usage: python -I build_bench_strokes.py <originals folder> <output folder>
Needs numpy and ffmpeg (on the PATH or in C:\\ffmpeg\\bin). Writes manifest_bench_strokes.json
next to this script, with source, section, edits and measurements of each file.

The game retriggers them many times per second while the tool slides (the voices
overlap), so they are short FRAGMENTS: a single gesture, short attack, faded tail,
no silence at the start and no second event in the tail. Mono, 16 bit, 44.1 kHz.
Each prefix: peak -3 dBFS, then the loudest ones are lowered until the perceived loudness
(LUFS) sits within a 2 dB band above the quietest."""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(OUT, exist_ok=True)
_cache = {}
SPREAD_DB = 2.0     # loudness band allowed within a prefix
PEAK_DB = -3.0


# ------------------------------------------------------------------ tools
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid):
    """Original: originals/freesound_<id>_<author>.ogg, decoded to mono (channel average) at 44.1 kHz."""
    if fid not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", "1", "-"], capture_output=True, check=True).stdout
        _cache[fid] = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    return _cache[fid]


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
    """EBU R128 loudness measured by ffmpeg (ebur128). The fragment is shorter than the
    measurement block (400 ms), so it is repeated back to back up to 3 s: the result is the average
    loudness of the fragment while it plays."""
    reps = int(np.ceil(3.0 * SR / len(x)))
    y = np.tile(x, reps).astype(np.float32)
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"],
                       input=y.tobytes(), capture_output=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr.decode("utf8", "replace"))
    return float(m[-1]) if m else float("nan")


def onset(x, a_s, search_before=0.012, search_after=0.10, rel_db=-20.0):
    """Start of the gesture near a_s: first point (4 ms envelope) above the maximum of the
    section minus |rel_db| dB."""
    a = max(0, int((a_s - search_before) * SR))
    b = int((a_s + search_after) * SR)
    e, w = env_db(x[a: b + int(0.3 * SR)], 4.0)
    thr = e.max() + rel_db
    i = int(np.argmax(e[: (b - a) // w] > thr))
    return (a + i * w) / SR


def measures(y):
    """Check measurements of the finished fragment."""
    e, w = env_db(y, 10)
    top = e.max()
    ipk = int(np.argmax(e))
    first = int(np.argmax(e > top - 20)) * w / SR          # where the gesture exceeds -20 dB from the maximum
    tail = e[-5:].mean() - top                               # last 50 ms relative to the maximum
    # second event: after the maximum, a rise of more than 8 dB from a minimum that comes back
    # to within 6 dB of the maximum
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
    return {"attack_ms": round(first * 1000, 1), "tail_db": round(float(tail), 1),
            "second_event_db": round(float(second), 1), "centroid_hz": round(cen), "clipped_samples": sat}


# ------------------------------------------------------------------ building a fragment
def frag(fid, a, b, hp=150, lp=None, fi=0.008, fo=0.06, snap=True, pre=0.008, tame=None, rel_db=-20.0):
    """Section a..b of the original fid. snap: the start slides to 'pre' s before the true attack
    (first point at rel_db from the maximum). tame=(hold, tau): after hold s the tail falls with
    time constant tau (lowers the background)."""
    pad = int(0.4 * SR)
    # silence around the original: the FFT filter is circular and the sections near the start
    # of the file must not receive the tail of the file
    x = np.concatenate([np.zeros(pad), src(fid), np.zeros(pad)])
    a0 = int(a * SR)                       # = (a*SR + pad) - pad in the padded array
    y = fft_filter(x[a0: int(b * SR) + 2 * pad], hp=hp, lp=lp)
    # in y the original's time t sits at (t - a)*SR + pad
    t_on = onset(y, a - a0 / SR + pad / SR, rel_db=rel_db) + a0 / SR - pad / SR if snap else a
    start = max(0.0, t_on - pre) if snap else a
    seg = y[int(round((start - a) * SR)) + pad: int(round((b - a) * SR)) + pad]
    seg = seg - seg.mean()
    if tame:
        seg = seg * decay_env(len(seg), *tame)
    seg = fades(seg, fi, fo)
    note = (f"high-pass {hp} Hz" + (f", low-pass {lp / 1000:g} kHz" if lp else "") +
            (f", start {pre * 1000:.0f} ms before the attack ({t_on:.3f} s)" if snap else "") +
            (f", tail lowered after {tame[0] * 1000:.0f} ms (tau {tame[1] * 1000:.0f} ms) against the background"
             if tame else "") +
            f", fades {fi * 1000:.0f}/{fo * 1000:.0f} ms")
    return seg, (start, b), note


# (file, id, start, end, what, options)
GROUPS = {
    "bench_knife_": [
        ("594298", 2.672, 2.905, "knife stroke taking off a shaving (short stroke)", dict(hp=250, fo=0.06, tame=(0.20, 0.04))),
        ("594298", 3.692, 3.905, "knife stroke taking off a shaving", dict(hp=250, fo=0.06, tame=(0.17, 0.04))),
        ("594298", 7.172, 7.370, "decisive knife stroke, short shaving", dict(hp=250, fo=0.06, tame=(0.13, 0.04))),
        ("767324", 27.548, 27.725, "blade shaving the wood (thin shaving)", dict(hp=200, fo=0.05)),
        ("481889", 4.315, 4.600, "knife stroke (whittling), tape noise lowered in the tail",
         dict(hp=300, lp=11000, fo=0.07, tame=(0.12, 0.06))),
        ("481889", 9.995, 10.230, "dry knife stroke (whittling)",
         dict(hp=300, lp=11000, fo=0.07, tame=(0.09, 0.06))),
        ("481889", 11.505, 11.760, "knife stroke with a shaving coming off",
         dict(hp=300, lp=11000, fo=0.07, tame=(0.11, 0.06))),
    ],
    "bench_gouge_": [
        ("443536", 0.0, 0.228, "gouge digging (carving, whole stroke already cut by the author)",
         dict(hp=120, fi=0.006, fo=0.05, rel_db=-25)),
        ("443538", 0.0, 0.370, "gouge digging, longer stroke", dict(hp=120, fi=0.006, fo=0.07, rel_db=-30)),
        ("443543", 0.100, 0.400, "gouge digging, full stroke", dict(hp=120, fi=0.006, fo=0.07)),
        ("256953", 5.240, 5.495, "chisel/gouge pushing into the wood", dict(hp=120, fo=0.06)),
        ("256953", 5.515, 5.860, "gouge pushing into the wood, long stroke", dict(hp=120, fo=0.07)),
        ("256953", 6.860, 7.225, "gouge pushing into the wood and stopping", dict(hp=120, fo=0.07)),
    ],
    "bench_drawknife_": [
        # check: 379482 (jandobes97) removed: very low recording level, shaving only
        # ~12 dB above the background and a low "tac" (half of the energy below 250 Hz) 15 dB above the
        # shaving; 204403 0.66-1.20 removed: it ended with the snap of leaving the piece, 12 dB above.
        # In their place three plane passes (walnut, clean recording, background at -85 dB) from 564163.
        ("564163", 17.050, 17.560, "complete plane pass: the blade enters, long slice, exits",
         dict(hp=150, fo=0.09)),
        ("564163", 14.675, 15.000, "short plane pass", dict(hp=150, fo=0.08)),
        ("564163", 16.150, 16.580, "growing plane pass (slice that widens)",
         dict(hp=150, fi=0.012, fo=0.09, rel_db=-12)),
        ("204403", 4.360, 4.960, "second half of a long pass, up to leaving the piece",
         dict(hp=150, fi=0.015, fo=0.06, snap=False)),
        ("847375", 7.360, 7.920, "short, complete plane pass", dict(hp=150, fo=0.07)),
        ("847375", 10.095, 10.620, "start of a long plane pass (the blade enters)",
         dict(hp=150, fo=0.08)),
    ],
    "bench_scraper_": [
        ("649080", 5.712, 5.960, "short scrape on the wood", dict(hp=300, fo=0.06)),
        ("649080", 6.912, 7.110, "short scrape on the wood", dict(hp=300, fo=0.05)),
        ("649080", 13.712, 13.925, "short scrape on the wood", dict(hp=300, fo=0.05)),
        ("767324", 29.862, 30.035, "blade held crosswise scraping the wood", dict(hp=250, fo=0.05, rel_db=-10)),
        ("847375", 6.250, 6.470, "very thin veil (plane set fine): high scraper-like hiss",
         dict(hp=400, fi=0.012, fo=0.07, snap=False)),
    ],
    "bench_saw_": [
        ("566040", 2.245, 2.605, "cutting stroke (strong)", dict(hp=120, fo=0.06)),
        ("566040", 2.605, 2.995, "return stroke (light)", dict(hp=120, fo=0.06)),
        ("566040", 6.635, 6.995, "cutting stroke (strong)", dict(hp=120, fo=0.06)),
        ("566040", 8.425, 8.805, "return stroke (light)", dict(hp=120, fo=0.06)),
        ("566037", 3.835, 4.195, "cutting stroke (strong)", dict(hp=120, fo=0.06)),
        ("566037", 4.195, 4.530, "return stroke (light)", dict(hp=120, fo=0.06)),
        ("9887", 2.985, 3.255, "saw stroke", dict(hp=150, fo=0.05)),
        ("9887", 5.915, 6.235, "decisive saw stroke", dict(hp=150, fo=0.06)),
    ],
    "bench_sandpaper_": [
        ("594403", 1.230, 1.450, "one sandpaper pass", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("594403", 2.315, 2.530, "one sandpaper pass", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("383444", 1.440, 1.705, "one sandpaper pass", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("542509", 0.845, 1.050, "one sandpaper pass", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("204948", 1.000, 1.300, "middle section of a long pass", dict(hp=200, fi=0.025, fo=0.06, snap=False)),
        ("726831", 1.280, 1.560, "two short, fast passes (60 grit, rougher)",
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
    # loudness band: whatever exceeds the quietest by more than SPREAD_DB is lowered
    lo = min(c[5] for c in built)
    for n, (fid, rng, what, note, seg, lu) in enumerate(built, 1):
        g = min(0.0, lo + SPREAD_DB - lu)
        y = seg * 10 ** (g / 20)
        name = f"{prefix}{n:02d}.wav"
        export(y, os.path.join(OUT, name))
        lu2 = lufs(y)
        pk = db(np.max(np.abs(y)))
        ms = measures(y)
        edits = (f"mono, section {rng[0]:.3f}-{rng[1]:.3f} s, {note}, peak {PEAK_DB:g} dBFS" +
                 (f", then {g:.1f} dB to even out the loudness" if g < -0.05 else ""))
        manifest.append({"file": name, "src": fid, "range_s": [round(rng[0], 3), round(rng[1], 3)], "use": what,
                         "edits": edits, "dur": round(len(y) / SR, 3), "channels": 1,
                         "peak_dbfs": round(pk, 1), "lufs": round(lu2, 1), **ms})
        print(f"{name:26s} {len(y) / SR:5.3f}s  peak {pk:5.1f}  {lu2:6.1f} LUFS  attack {ms['attack_ms']:5.1f} ms  "
              f"tail {ms['tail_db']:6.1f} dB  2nd ev {ms['second_event_db']:4.1f}  centr {ms['centroid_hz']:5d} Hz  "
              f"({fid} {rng[0]:.3f}-{rng[1]:.3f})")

with open(os.path.join(HERE, "manifest_bench_strokes.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
