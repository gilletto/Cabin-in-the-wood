"""Builds the carving-bench hits (hatchet, chisel with mallet, wood taps)
from the CC0 recordings downloaded from Freesound into ../originals/.
usage: python -I build_bench_hits.py <originals folder> <output folder>
Needs numpy and ffmpeg (on the PATH or in C:\\ffmpeg\\bin). Also writes manifest_bench_hits.json
next to this script, with source, section, edits and measurements of each file.

Only creates the files with prefix bench_axe_, bench_chisel_, bench_tap_ (it does not touch the
other files in the folder)."""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(OUT, exist_ok=True)
manifest = []
_cache = {}


# ------------------------------------------------------------------ tools
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid, ch="mix"):
    """Original: originals/freesound_<id>_<author>.ogg, decoded to float32 at 44.1 kHz, mono.
    ch = "mix" (average of the two channels), "L" or "R" (a single channel, for weakly correlated stereo recordings)."""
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
    """EBU R128 loudness (LUFS) measured by ffmpeg. The clips are shorter than the measurement
    block (400 ms), so the clip is measured followed by silence up to 1 s: it is the loudness of an
    isolated hit, comparable across the clips of this group."""
    y = np.zeros(max(len(x), SR), dtype=np.float32)
    y[: len(x)] = x
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"],
                       input=y.tobytes(), capture_output=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr.decode("utf8", "replace"))
    return float(m[-1]) if m else float("nan")


def onset(fid, t_guess, ch="mix", search_s=0.06):
    """True start of the hit near t_guess: first sample (300 Hz high-pass) above half
    of the local peak, then back to where the envelope drops below 6 % of the peak."""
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
    print(f"{name:24s} {len(x)/SR:5.2f}s  peak {db(np.max(np.abs(x))):5.1f} dBFS  {lu:6.1f} LUFS  "
          f"({fid} {rng[0]:.3f}-{rng[1]:.3f})")


# ------------------------------------------------------------------ a single hit
def hit(name, fid, t, win, hp, hold, tau, peak, what, ch="mix", lp=None, fo=None):
    """Cuts a hit: starts 5 ms before the attack, 'win' window with the natural tail,
    high-pass (and low-pass), exponential fall after 'hold' to close the tail cleanly,
    fades 2 ms / fo, normalized peak. Returns the clip: group() saves it."""
    t0 = onset(fid, t, ch)
    a, b = t0 - 0.005, t0 - 0.005 + win
    pad = int(0.5 * SR)
    x = fft_filter(sec(fid, a - 0.5, b + 0.5, ch), hp=hp, lp=lp)[pad: pad + int(round(win * SR))]
    x = x - np.mean(x)
    x = x * decay_env(len(x), hold, tau)
    fo = fo if fo is not None else min(0.08, win * 0.3)
    x = fades(x, 0.002, fo)
    chs = {"mix": "mono (channel average)", "L": "left channel only", "R": "right channel only"}[ch]
    edits = (f"{chs}, attack at {t0:.3f} s, start 5 ms before, {win * 1000:.0f} ms window, high-pass {hp} Hz"
             + (f", low-pass {lp / 1000:g} kHz" if lp else "")
             + f", fall after {hold * 1000:.0f} ms (tau {tau * 1000:.0f} ms), fades 2/{fo * 1000:.0f} ms")
    return dict(name=name, x=normalize_peak(x, peak), fid=fid, rng=(a, b), what=what, edits=edits, peak=peak)


def group(clips, spread_lu=1.5):
    """Evens out the loudness of the variants of a prefix: all at the nominal peak, then those
    louder than the median by more than spread_lu are lowered down to median + spread_lu
    (raising is not possible without exceeding the peak). Then saves."""
    lu = [lufs(c["x"]) for c in clips]
    med = float(np.median(lu))
    for c, l in zip(clips, lu):
        g = min(0.0, med + spread_lu - l)
        x = c["x"] * 10 ** (g / 20)
        pk = c["peak"] + g
        extra = (f", peak {c['peak']:g} dBFS" if g > -0.05 else
                 f", peak {pk:.1f} dBFS (lowered by {-g:.1f} dB to even out the loudness with the other variants)")
        save(c["name"], x.astype(np.float32), c["fid"], c["rng"], c["what"], c["edits"] + extra)


# ------------------------------------------------------------------ hatchet on the block/bench
AX = "hatchet hit sinking into a piece of wood on the block/bench"
HV = "767325"   # Hano_van_Dalen: small hatchet on a little block resting on a sponge
group([
    hit("bench_axe_01.wav", HV, 9.403, 0.40, 100, 0.08, 0.10, -3, AX),
    hit("bench_axe_02.wav", HV, 13.625, 0.40, 100, 0.08, 0.10, -3, AX),
    # mael46: hatchet on an offcut on the workbench (the bench resonates: longer tail)
    hit("bench_axe_03.wav", "640450", 0.680, 0.55, 80, 0.20, 0.12, -3, AX + " (the bench resonates)"),
    # ElSchorscho: light axe hits on beech (dry, very short tail)
    hit("bench_axe_04.wav", "847817", 2.530, 0.30, 100, 0.06, 0.08, -3, AX + " (light hit, dry)"),
    hit("bench_axe_05.wav", "847817", 3.455, 0.30, 100, 0.06, 0.08, -3, AX + " (light hit, dry)"),
    # ElSchorscho: medium hit on beech
    hit("bench_axe_06.wav", "847818", 2.340, 0.40, 120, 0.08, 0.10, -3, AX + " (medium hit, beech)"),
    # DDT197: axe on firewood, light thud
    hit("bench_axe_07.wav", "445782", 0.927, 0.40, 120, 0.08, 0.10, -3, AX + " (firewood, thud)"),
    hit("bench_axe_08.wav", "445782", 16.957, 0.40, 120, 0.08, 0.10, -3, AX + " (firewood, thud)"),
])


# ------------------------------------------------------------------ chisel struck with the mallet
CH = "wooden mallet hit on the chisel handle, the chisel sinking into the wood"
CS = "675978"   # craigsmith: "Chiseling; Striking chisel with wooden hammer" (vintage library, ~10 kHz bandwidth)
# Check: the hits at 4.172 s (two transients 15 ms apart, a "flam") and 13.391 s (35 ms crackle and
# 50 ms rebound) were replaced by 9.383 s and 17.558 s, single hits with no bumps in the tail.
group([hit(f"bench_chisel_{n:02d}.wav", CS, t, 0.32, 80, 0.10, 0.07, -3, CH)
       for n, t in enumerate([3.109, 9.383, 10.377, 12.904, 17.558, 18.086, 20.622, 22.206], start=1)])


# ------------------------------------------------------------------ light wood-on-wood taps
TK = "light wood-on-wood tap (empty blow, tool set down)"
group([
    hit("bench_tap_01.wav", "319213", 4.111, 0.20, 100, 0.06, 0.05, -6, TK + ": stick on wood"),
    hit("bench_tap_02.wav", "319213", 14.916, 0.20, 100, 0.06, 0.05, -6, TK + ": stick on wood"),
    hit("bench_tap_03.wav", "535629", 2.320, 0.20, 100, 0.06, 0.05, -6, TK + ": mallet on a board", ch="L"),
    hit("bench_tap_04.wav", "535629", 8.931, 0.20, 100, 0.06, 0.05, -6, TK + ": mallet on a board", ch="L"),
    hit("bench_tap_05.wav", "704935", 0.843, 0.15, 100, 0.05, 0.04, -6, TK + ": knuckle/object on the table"),
    hit("bench_tap_06.wav", "676730", 26.151, 0.18, 100, 0.05, 0.05, -6, TK + ": mallet on a beam"),
])

with open(os.path.join(HERE, "manifest_bench_hits.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
