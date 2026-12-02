"""Builds the sounds of the objects around the fireplace and the axe swish from the
CC0 recordings downloaded from Freesound.

usage: python -I build_fireplace_objects.py <assets/audio folder> [<output assets/audio folder>]

The originals are looked for in <audio>/wood/originals, <audio>/fire/originals and
<audio>/forest/originals (files freesound_<id>_<author>....ogg); the clips go into
<output>/wood, <output>/fire and <output>/forest (without the second argument: the same
audio folder). Needs numpy and ffmpeg (on the PATH or in C:\\ffmpeg\\bin).
Writes manifest_fireplace_objects.json next to this script, with source, section,
edits, peak, LUFS and the checks (clipping, tail) of each file.

Prefixes produced:
  wood/log_knock_NN        log knocking against a log, the stone or the floor
  wood/grate_tap_NN        log or poker touching the iron grate
  wood/bag_rustle_NN       the log bag moving (picking up/putting down a log)
  wood/firelighter_NN      firelighters, paper and kindling being set down
  fire/fire_puff_NN        the flame catching: soft ignition "whoosh"
  forest/axe_swish_NN      the axe cutting through the air
"""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
AUDIO = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "..")
OUT = sys.argv[2] if len(sys.argv) > 2 else AUDIO
SRC_DIRS = [os.path.join(AUDIO, d, "originals") for d in ("wood", "fire", "forest")]
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
manifest = []
_cache = {}


# ------------------------------------------------------------------ tools
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src_path(fid):
    for d in SRC_DIRS:
        p = glob.glob(os.path.join(d, f"freesound_{fid}_*.ogg"))
        if p:
            return p[0]
    raise FileNotFoundError(f"original {fid} not found in {SRC_DIRS}")


def src(fid, ch=1):
    """Original decoded to float32 at 44.1 kHz (mono = channel average)."""
    key = (fid, ch)
    if key not in _cache:
        raw = subprocess.run([FF, "-v", "error", "-i", src_path(fid), "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", str(ch), "-"], capture_output=True, check=True).stdout
        x = np.frombuffer(raw, dtype=np.float32).copy()
        _cache[key] = x.reshape(-1, ch) if ch > 1 else x
    return _cache[key]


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


def cut(fid, a, b, hp=None, lp=None):
    """Section a-b of the original, filtered with 0.5 s of margin (no filter edges)."""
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
    """Slows down (rate < 1: lower and longer) by linear interpolation."""
    n = int(len(x) / rate)
    return np.interp(np.arange(n) * rate, np.arange(len(x)), x).astype(np.float32)


def onset(fid, t_guess, search_s=0.06, frac=0.5):
    """Precise start of the hit near t_guess: first sample above frac of the local peak."""
    x = src(fid)
    a = max(0, int((t_guess - search_s) * SR))
    seg = np.abs(x[a: a + int(2 * search_s * SR)])
    i = int(np.argmax(seg > frac * seg.max()))
    return (a + i) / SR


def rise(fid, a, b, rel_db=-30.0, hp=60):
    """First instant in [a, b] where the 5 ms RMS exceeds (section peak + rel_db):
    the start of a soft gesture (rustle, puff) without silence in front."""
    x = cut(fid, a, b, hp=hp)
    w = int(0.005 * SR)
    m = len(x) // w
    r = np.sqrt(np.mean(x[: m * w].reshape(m, w) ** 2, axis=1) + 1e-12)
    i = int(np.argmax(r > r.max() * 10 ** (rel_db / 20)))
    return a + i * w / SR


def saturated(fid, a, b):
    """Clipping in the original: 3+ samples in a row within 0.1 dB of the maximum, above -0.5 dBFS."""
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
    """Measurements on the finished clip: start (ms before the peak), level of the first
    fragment, tail (rebounds after the peak: a second event?)."""
    w = int(0.010 * SR)
    m = len(x) // w
    r = np.array([np.sqrt(np.mean(x[i * w:(i + 1) * w] ** 2)) + 1e-9 for i in range(m)])
    ip = int(np.argmax(r))
    rdb = 20 * np.log10(r / r.max())
    # second event: after the peak, a rise of more than 8 dB above the previous minimum
    # that comes within 12 dB of the peak
    rebound = 0.0
    lo = 0.0
    for i in range(ip + 1, m):
        lo = min(lo, rdb[i])
        if rdb[i] > -12:
            rebound = max(rebound, rdb[i] - lo)
    return {"peak_at_ms": round(ip * 10), "start_db": round(float(rdb[0]), 1),
            "end_db": round(float(rdb[-1]), 1), "tail_rebound_db": round(float(rebound), 1)}


def export(x, path):
    x = np.clip(x, -1.0, 1.0).astype(np.float32)
    subprocess.run([FF, "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", "-fflags", "+bitexact", path],
                   input=x.tobytes(), check=True)


def lufs(path):
    """Integrated EBU R128 loudness (LUFS) measured by ffmpeg. The measurement uses blocks of
    400 ms: shorter clips are measured followed by silence up to 400 ms."""
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-i", path, "-af", "apad=whole_dur=0.4,ebur128=framelog=quiet",
                        "-f", "null", "-"], capture_output=True, text=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr)
    return float(m[-1]) if m else float("nan")


# Loudness ceiling (LUFS) per prefix: the variants of the same prefix must not
# differ too much (the game picks one at random). Clips that exceed the ceiling at full
# peak are lowered down to the ceiling; the quieter ones stay at the indicated peak.
LUFS_CEIL = {"grate_tap_": -25.0, "firelighter_": -26.0, "fire_puff_": -24.0,
             "axe_swish_": -27.0}


def save(folder, name, x, fid, rng, what, edits):
    if saturated(fid, *rng):
        raise SystemExit(f"{name}: the original {fid} is clipped in {rng[0]:.3f}-{rng[1]:.3f} s")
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
        edits += f", then lowered by {-g:.1f} dB (peak {db(np.max(np.abs(x))):.1f} dBFS) to sit at {ceil:g} LUFS like the other variants"
    ck = checks(x)
    manifest.append({"file": f"{folder}/{name}", "src": fid, "range_s": [round(rng[0], 3), round(rng[1], 3)],
                     "use": what, "edits": edits, "dur": round(len(x) / SR, 3),
                     "peak_dbfs": round(db(np.max(np.abs(x))), 1), "lufs": round(lu, 1),
                     "saturated": False, **ck})
    print(f"{folder}/{name:26s} {len(x)/SR:5.2f}s peak {db(np.max(np.abs(x))):5.1f} dBFS {lu:6.1f} LUFS "
          f"| peak at {ck['peak_at_ms']:4d} ms, start {ck['start_db']:6.1f} dB, end {ck['end_db']:6.1f} dB, "
          f"tail rebound {ck['tail_rebound_db']:4.1f} dB  ({fid} {rng[0]:.3f}-{rng[1]:.3f})")


# ------------------------------------------------------------------ hits (logs, grate)
def hit(folder, name, fid, t, win, hp, hold, tau, peak, what, pre=0.008, lp=None, frac=0.5):
    """Hit: starts pre seconds before the attack, win window, then an exponential
    fall that lowers the background of the recording after the first hold seconds."""
    t0 = onset(fid, t, frac=frac)
    a, b = t0 - pre, t0 - pre + win
    x = cut(fid, a, b, hp=hp, lp=lp)
    x = x * decay_env(len(x), hold, tau)
    x = fades(x, 0.003, 0.06)
    save(folder, name, normalize_peak(x, peak), fid, (a, b), what,
         f"mono, attack at {t0:.3f} s (clip starts {pre * 1000:.0f} ms before), {win * 1000:.0f} ms window, "
         f"high-pass {hp} Hz" + (f", low-pass {lp / 1000:g} kHz" if lp else "") +
         f", decay after {hold * 1000:.0f} ms (tau {tau * 1000:.0f} ms) to lower the background, "
         f"fades 3/60 ms, peak {peak:g} dBFS")


# ------------------------------------------------------------------ soft gestures (rustles, puffs)
def gesture(folder, name, fid, a_guess, b, hp, fo, peak, what, rel_db=-30.0, pre=0.010,
            hold=None, tau=None, lp=None, rate=None):
    """Gesture without a sharp attack: starts pre seconds before the level rises above
    (peak + rel_db) and ends at b, with final fade fo (and optional fall)."""
    t0 = rise(fid, a_guess, b, rel_db, hp=hp)
    a = max(0.0, t0 - pre)
    x = cut(fid, a, b, hp=hp, lp=lp)
    extra = ""
    if hold is not None:
        x = x * decay_env(len(x), hold, tau)
        extra = f", decay after {hold * 1000:.0f} ms (tau {tau * 1000:.0f} ms)"
    if rate:
        x = resample(x, rate)
        extra += f", slowed to {rate:g}× ({12 * np.log2(1 / rate):.1f} semitones lower, heavier)"
    x = fades(x, 0.004, fo)
    save(folder, name, normalize_peak(x, peak), fid, (a, b), what,
         f"mono, section {a:.3f}-{b:.3f} s (the gesture rises at {t0:.3f} s), high-pass {hp} Hz"
         + (f", low-pass {lp / 1000:g} kHz" if lp else "") + extra +
         f", fades 4/{fo * 1000:.0f} ms, peak {peak:g} dBFS")


# ================================================================== wood/log_knock_
C = "log knocking against another log, the stone or the floor"
L = "wood"
# rombart 316728: logs stacked in a room, clean recording (background -80 dB)
hit(L, "log_knock_01.wav", "316728", 36.773, 0.40, 50, 0.08, 0.12, -3, C)
hit(L, "log_knock_02.wav", "316728", 6.639, 0.40, 50, 0.08, 0.10, -3, C)
hit(L, "log_knock_03.wav", "316728", 22.534, 0.45, 50, 0.14, 0.12, -3,
    "set-down log rolling and settling on the pile")
# Vrymaa 734628 (already used in the fireplace for fire_collapse_03/04, other hits here)
hit(L, "log_knock_04.wav", "734628", 3.250, 0.40, 50, 0.08, 0.10, -3, C)
hit(L, "log_knock_05.wav", "734628", 0.416, 0.40, 50, 0.08, 0.10, -3, C)
# Sadiquecat 801818: a log thrown onto a pile of logs (barn)
hit(L, "log_knock_06.wav", "801818", 0.071, 0.35, 50, 0.07, 0.08, -3,
    "log dropped onto a pile of logs")
# HenKonen 757204: split wood picked up and handled
hit(L, "log_knock_07.wav", "757204", 11.074, 0.35, 50, 0.07, 0.09, -3, C)
hit(L, "log_knock_08.wav", "757204", 8.106, 0.35, 50, 0.07, 0.09, -3, C)

# ================================================================== wood/grate_tap_
G = "poker or log touching the iron grate"
# ninjaotter 423288 (poker in the fireplace; the fire_poker_ sections are different)
hit(L, "grate_tap_01.wav", "423288", 19.687, 0.35, 120, 0.06, 0.08, -3,
    "iron poker hitting the grate")
# (check: discarded 40.812 s, with jingles at -14 dB in the tail and a hit 40 ms before,
#  and 61.952 s, with a second hit at -5 dB after 50 ms; in their place two single hits
#  with a clean tail, far from the fire_poker_ sections 10.15-11.45, 21.1-22.3, 32.85-34.2 s)
hit(L, "grate_tap_02.wav", "423288", 29.543, 0.35, 120, 0.06, 0.08, -3,
    "iron poker hitting the grate")
hit(L, "grate_tap_03.wav", "423288", 36.537, 0.35, 120, 0.06, 0.08, -3,
    "iron poker hitting the grate")
# (heyimalush 686478, cast-iron pan on the stove grate, kept as a reserve:
#  its hits are 200 ms long scrapes, 15 dB louder than the others at the same peak)
# itinerantmonk108 734558: wooden spoon on a cast-iron pan
hit(L, "grate_tap_04.wav", "734558", 2.514, 0.35, 100, 0.05, 0.07, -3,
    "wood hitting cast iron")
hit(L, "grate_tap_05.wav", "734558", 9.921, 0.35, 100, 0.05, 0.07, -3,
    "wood hitting cast iron")
# shelbyshark 513887: cast-iron pot set down on the stove
hit(L, "grate_tap_06.wav", "513887", 1.214, 0.40, 80, 0.08, 0.09, -3,
    "cast iron set down on the stove grate")

# ================================================================== wood/bag_rustle_
S = "the log bag moving when a log is picked up or put down"
# vintage2005 435533 / 435534: leather bag handled, picked up and set down (background -85 dB).
# rel_db -20: the clip starts where the rustle is already audible (with -30 the body arrived after ~180 ms)
gesture(L, "bag_rustle_01.wav", "435533", 0.55, 1.20, 100, 0.15, -6, S + " (leather handled)", rel_db=-20)
gesture(L, "bag_rustle_02.wav", "435533", 2.40, 3.05, 100, 0.15, -6, S + " (leather handled)", rel_db=-20)
gesture(L, "bag_rustle_03.wav", "435534", 3.60, 4.20, 100, 0.15, -6, S + " (leather bag lifted)", rel_db=-20)
gesture(L, "bag_rustle_04.wav", "435534", 9.10, 9.70, 100, 0.12, -6, S + " (leather bag lifted)", rel_db=-20)
# filmfan87 108392: small bag picked up and set down
gesture(L, "bag_rustle_05.wav", "108392", 5.10, 5.75, 100, 0.15, -6, S + " (bag set down)")
# vckhaze 380701: heavy canvas bag with buckles
gesture(L, "bag_rustle_06.wav", "380701", 0.70, 1.28, 100, 0.10, -6, S + " (heavy canvas with buckles)")

# ================================================================== wood/firelighter_
A = "firelighters, paper and kindling being set down between the logs"
# ErikH2000 213066: kindling handled, treated room
gesture(L, "firelighter_01.wav", "213066", 8.40, 9.05, 80, 0.15, -6, "kindling set down and touching")
gesture(L, "firelighter_02.wav", "213066", 21.78, 22.25, 80, 0.12, -6, "kindling set down and touching")
# crumpled paper
gesture(L, "firelighter_03.wav", "334201", 0.03, 0.45, 100, 0.12, -6, "crumpled paper (short)")
gesture(L, "firelighter_04.wav", "151231", 0.05, 0.62, 100, 0.15, -6, "crumpled paper")

# ================================================================== fire/fire_puff_
F = "fire"
V = "the flame catching suddenly: soft ignition whoosh"
# SGAK 87564: small petrol fire igniting
gesture(F, "fire_puff_01.wav", "87564", 0.10, 1.40, 40, 0.45, -3, V, rel_db=-24)
# kyles 637533: barbecue ignition flare
gesture(F, "fire_puff_02.wav", "637533", 0.00, 1.00, 40, 0.30, -3, V, rel_db=-30)
# unfa 212458: gas lit with a match (only the gas "puff", after the match)
gesture(F, "fire_puff_03.wav", "212458", 5.90, 6.80, 40, 0.30, -3, V, rel_db=-24, hold=0.30, tau=0.15)
# ldezem 386166: gas burner igniting and starting to roar softly
gesture(F, "fire_puff_04.wav", "386166", 0.00, 1.50, 40, 0.50, -3, V, rel_db=-30, pre=0.0)

# ================================================================== forest/axe_swish_
B = "forest"
W = "the axe cutting through the air"
# HECKFRICKER 728718/728719: medium stick swung (also a hint of creaking bark)
gesture(B, "axe_swish_01.wav", "728719", 3.20, 3.62, 60, 0.12, -6, W, rel_db=-28, hold=0.26, tau=0.08,
        rate=0.85)
gesture(B, "axe_swish_02.wav", "728718", 0.72, 1.16, 60, 0.12, -6, W, rel_db=-28, hold=0.26, tau=0.08,
        rate=0.85)
# Dalesome 352719: long thin stick, studio
gesture(B, "axe_swish_03.wav", "352719", 0.00, 0.56, 60, 0.12, -6, W, rel_db=-30, rate=0.85)
# ZHRØ 514162: stick swung to make the sound of an axe
gesture(B, "axe_swish_04.wav", "514162", 0.05, 0.42, 60, 0.10, -6, W, rel_db=-30, rate=0.85)

with open(os.path.join(HERE, "manifest_fireplace_objects.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
