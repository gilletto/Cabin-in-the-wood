"""Builds the footsteps on the wooden floor (cabin, porch) and the board creaks
from the CC0 recordings downloaded from Freesound into ../originals/.
usage: python -I build_steps_wood.py <originals folder> <output folder>
Needs numpy and ffmpeg (on the PATH or in C:\\ffmpeg\\bin). Also writes manifest_steps_wood.json
next to this script, with source, section and edits of each file.

Prefixes produced (the number is the variant):
  step_wood_NN         a single step on floorboards (shoes/boots, walking)
  board_creak_NN       a floor board creaking under weight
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


# ------------------------------------------------------------------ tools
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid):
    """Original: originals/freesound_<id>_<author>.ogg, decoded to mono float32 at 44.1 kHz."""
    if fid not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", "1", "-"], capture_output=True, check=True).stdout
        _cache[fid] = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    return _cache[fid]


def sec(fid, a, b):
    """Section a..b seconds (zeros outside the file edges)."""
    x = src(fid)
    ia, ib = int(round(a * SR)), int(round(b * SR))
    out = np.zeros(ib - ia)
    lo, hi = max(0, ia), min(len(x), ib)
    if hi > lo:
        out[lo - ia: hi - ia] = x[lo:hi]
    return out


def fft_filter(x, hp=None, lp=None, shelf=None):
    """Zero-phase filter with soft edges in the frequency domain.
    shelf=(f_lo, f_hi, dB): low shelf, full dB below f_lo, 0 dB above f_hi."""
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
    """Integrated EBU R128 loudness measured by ffmpeg. The clips are shorter than the 400 ms
    block of the standard: they are measured with 0.5 s of silence before and after (same method for
    all, so comparisons between variants are valid)."""
    pad = np.zeros(int(0.5 * SR))
    y = np.clip(np.concatenate([pad, x, pad]), -1, 1).astype(np.float32)
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"],
                       input=y.tobytes(), capture_output=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr.decode("utf8", "replace"))
    return float(m[-1]) if m else float("nan")


def find_onset(fid, t_guess, rel_db=30.0, max_back=0.20, max_gap=0.040):
    """Attack of the step near t_guess. Looks for the main peak in [t-0.05, t+0.15], then
    goes back (at most max_back) taking the first 5 ms block above
    peak - rel_db, bridging gaps shorter than max_gap: so the heel strike that
    precedes the sole stays inside the clip. The attack is then refined to the millisecond.
    Returns (attack, peak) in seconds."""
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
    # refinement: first millisecond above (1 ms peak - rel_db - 6) in the block found or the one before
    e1, w1 = env_db(seg, 1.0)
    pk1 = e1[p * w5 // w1: (p + 1) * w5 // w1].max()
    lo = max(0, (first - 1) * w5 // w1)
    hi = (first + 1) * w5 // w1
    k = lo + int(np.argmax(e1[lo:hi] > pk1 - rel_db - 6))
    t_pk = a0 + (p * w5 + int(np.argmax(np.abs(seg[p * w5:(p + 1) * w5])))) / SR
    return a0 + k * w1 / SR, t_pk


def second_event(x, after_s=0.20, rise_db=9.0, rel_db=22.0):
    """First new transient after after_s (a second step, a strong scrape): jump of
    rise_db in 15 ms that reaches above (clip peak - rel_db). None if there is none."""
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
    print(f"{name:28s} {len(x)/SR:5.2f}s  peak {item['peak_dbfs']:6.1f} dBFS  {item['lufs']:6.1f} LUFS  "
          f"({fid} {rng[0]:.3f}-{rng[1]:.3f})")


# ------------------------------------------------------------------ steps
PRE = 0.005     # the file starts 5 ms before the attack
STEP_PEAK = -3.0
STEP_SPREAD = 2.0   # LUFS: all the variants within 2 dB of the quietest


def make_step(fid, t, win, hp, hold, tau, what, shelf=None):
    """Cuts out a step: precise attack, win window, high-pass, decay after the main
    peak (hold, tau) to quiet the room and the background, no second event in the tail."""
    t_on, t_pk = find_onset(fid, t)
    a = t_on - PRE
    pad = 0.3
    x = fft_filter(sec(fid, a - pad, a + win + pad), hp=hp, shelf=shelf)[int(pad * SR): int(pad * SR) + int(win * SR)]
    x = x - np.mean(x)
    cut = second_event(x)
    note = ""
    if cut is not None:
        x = x[: int((cut - 0.010) * SR)]
        note = f", tail shortened to {len(x) / SR * 1000:.0f} ms (next event at {cut * 1000:.0f} ms)"
    x = x * decay_env(len(x), (t_pk - a) + hold, tau)
    x = fades(x, 0.003, 0.06)
    x = normalize_peak(x, STEP_PEAK)
    edits = (f"mono, attack at {t_on:.3f} s (peak at {t_pk:.3f} s), start 5 ms before, "
             f"{win * 1000:.0f} ms window, high-pass {hp} Hz"
             + (f", lows {shelf[2]:+g} dB below {shelf[0]} Hz (shelf up to {shelf[1]} Hz)" if shelf else "")
             + f", decay from {hold * 1000:.0f} ms after the peak "
             f"(tau {tau * 1000:.0f} ms), fades 3/60 ms{note}")
    return dict(x=x, fid=fid, rng=(a, a + len(x) / SR), what=what, edits=edits, t_on=t_on)


WALK = "step on a board floor (walking)"
JB_SHELF = (150, 320, -6.0)
steps = [
    # IENBA: shoes on a wooden floor, isolated steps (silence between one step and the next);
    # soft heel and then the sole ~100 ms later
    make_step("485421", 7.204, 0.42, 60, 0.10, 0.09, WALK + ", buckled shoes"),
    make_step("485421", 12.605, 0.42, 60, 0.10, 0.09, WALK + ", buckled shoes"),
    make_step("485421", 16.371, 0.42, 60, 0.10, 0.09, WALK + ", buckled shoes"),
    # jb_stems: boots in an old wooden shack, slow walking. Much darker boom
    # than the others (84% of the energy below 250 Hz): -6 dB shelf on the lows so that
    # randomly mixed with the others it doesn't sound like the floor changes at every step
    make_step("614291", 5.713, 0.40, 60, 0.12, 0.08, WALK + ", boots in an old shack", JB_SHELF),
    make_step("614291", 12.198, 0.40, 60, 0.12, 0.08, WALK + ", boots in an old shack", JB_SHELF),
    make_step("614291", 26.897, 0.40, 60, 0.12, 0.08, WALK + ", boots in an old shack", JB_SHELF),
    # Nox_Sound: studio foley on wood; higher high-pass (70 Hz) for a rumble below 60 Hz
    make_step("543685", 7.852, 0.40, 70, 0.10, 0.08, WALK + ", boots"),
    make_step("543685", 11.260, 0.40, 70, 0.10, 0.08, WALK + ", city shoes"),
    make_step("543685", 23.052, 0.40, 70, 0.10, 0.08, WALK + ", mountain boots"),
    # Fission9: trekking boots on a hollow board (also suitable for the porch)
    make_step("521589", 0.938, 0.30, 60, 0.08, 0.07, "step on a hollow board (porch, stair)"),
]

# loudness: peak -3 dBFS, then the loudest are lowered until they are within STEP_SPREAD of the quietest
lu = [lufs_of(s["x"]) for s in steps]
floor_lu = min(lu)
for s, l in zip(steps, lu):
    g = 0.0
    if l > floor_lu + STEP_SPREAD:
        g = (floor_lu + STEP_SPREAD) - l
        s["x"] = s["x"] * 10 ** (g / 20)
    s["edits"] += f", peak -3 dBFS" + (f" then {g:+.1f} dB to even out the loudness" if g < -0.05 else "")
for n, s in enumerate(steps, 1):
    record(f"step_wood_{n:02d}.wav", s["x"], s["fid"], s["rng"], s["what"], s["edits"])


# ------------------------------------------------------------------ creaks
CREAK_PEAK = -6.0


CREAK_SPREAD = 2.0   # LUFS: the loudest lowered until they are within 2 dB of the quietest
creaks = []


def creak(name, fid, a, b, hp, fi, fo, what, lp=None):
    pad = 0.3
    x = fft_filter(sec(fid, a - pad, b + pad), hp=hp, lp=lp)[int(pad * SR): int(pad * SR) + int((b - a) * SR)]
    # no silence at the start: begin 6 ms before the first millisecond above peak - 30 dB
    e, w = env_db(x, 1.0)
    k = max(0, int(np.argmax(e > e.max() - 30)) * w - int(0.006 * SR))
    x, a = x[k:], a + k / SR
    x = fades(x - np.mean(x), fi, fo)
    x = normalize_peak(x, CREAK_PEAK)
    creaks.append(dict(name=name, x=x, fid=fid, rng=(a, b), what=what, edits=
           f"mono, section {a:.3f}-{b:.3f} s (start 6 ms before the creak), high-pass {hp} Hz" + (f", low-pass {lp / 1000:g} kHz" if lp else "") +
           f", fades {fi * 1000:.0f}/{fo * 1000:.0f} ms, peak {CREAK_PEAK:g} dBFS"))


# ends before 2.65 s: there, after 100 ms of near silence, a second separate creak starts
creak("board_creak_01.wav", "822745", 2.160, 2.640, 80, 0.010, 0.060,
      "old board creaking under weight: dense clicks with a low groan")
creak("board_creak_02.wav", "822745", 9.645, 10.385, 80, 0.010, 0.080,
      "old board creaking: series of clicks from sliding wood")
creak("board_creak_03.wav", "802577", 0.0, 0.633, 80, 0.020, 0.100,
      "groaning board: long tonal squeak")
creak("board_creak_04.wav", "506665", 0.0, 0.90, 80, 0.005, 0.150,
      "single creak of a stepped-on board, with the tail dying out")
creak("board_creak_05.wav", "646696", 0.040, 0.850, 80, 0.005, 0.080,
      "creaking board: dry, regular clicks")

lu = [lufs_of(c["x"]) for c in creaks]
floor_lu = min(lu)
for c, l in zip(creaks, lu):
    g = 0.0
    if l > floor_lu + CREAK_SPREAD:
        g = (floor_lu + CREAK_SPREAD) - l
        c["x"] = c["x"] * 10 ** (g / 20)
        c["edits"] += f" then {g:+.1f} dB to even out the loudness"
    record(c["name"], c["x"], c["fid"], c["rng"], c["what"], c["edits"])

with open(os.path.join(HERE, "manifest_steps_wood.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
