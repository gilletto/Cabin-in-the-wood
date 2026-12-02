"""Builds the player's footsteps outdoors on "hard" or wet ground (gravel, mud,
rock, shallow water) from the CC0 recordings downloaded from Freesound into ../originals/.
usage: python -I build_steps_outdoor_hard.py <originals folder> <output folder>
     (from the tools/ folder: python -I build_steps_outdoor_hard.py ../originals ..)
Needs numpy and ffmpeg (on the PATH or in C:\\ffmpeg\\bin). Writes manifest_steps_outdoor_hard.json
next to this script, with source, section, edits, peak and LUFS of each file.

Each clip is ONE step: the start of the step is found automatically near the hand-picked point,
the clip starts 5 ms before the attack and ends when the step has died out (or before the next
step), with short fades. Then peak at -3 dBFS and loudness (LUFS) evened out within
each prefix by lowering the loudest clips."""
import sys, os, glob, json, re, shutil, subprocess
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
SR = 44100
FF = shutil.which("ffmpeg") or r"C:\ffmpeg\bin\ffmpeg.exe"
HERE = os.path.dirname(os.path.abspath(__file__))
os.makedirs(OUT, exist_ok=True)
_cache = {}
PRE = 0.005  # seconds before the attack


# ------------------------------------------------------------------ tools (as in forest/tools/build.py)
def db(v):
    return 20 * np.log10(max(float(v), 1e-12))


def src(fid):
    """Original: originals/freesound_<id>_<author>.ogg, decoded to mono float32 at 44.1 kHz
    (stereo sources are mixed down to mono: average of the two channels)."""
    if fid not in _cache:
        path = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))[0]
        raw = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le",
                              "-ar", str(SR), "-ac", "1", "-"], capture_output=True, check=True).stdout
        _cache[fid] = np.frombuffer(raw, dtype=np.float32).copy()
    return _cache[fid]


def sec(fid, a, b):
    """Section a..b seconds; outside the file it fills with silence (needed for the filter edges)."""
    x = src(fid)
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


def fades(x, fi=0.003, fo=0.05):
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
                    "-c:a", "pcm_s16le", "-map_metadata", "-1", "-fflags", "+bitexact",
                    "-flags:a", "+bitexact", path], input=x.tobytes(), check=True)


def lufs_of(x):
    """Integrated EBU R128 loudness (LUFS) measured by ffmpeg. Clips shorter than 0.4 s (one measurement
    block) are padded with silence to 0.4 s just for the measurement, otherwise ffmpeg gives -70."""
    n = max(len(x), int(0.4 * SR) + 1)
    y = np.zeros(n, dtype=np.float32)
    y[:len(x)] = x
    r = subprocess.run([FF, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"], input=y.tobytes(),
                       capture_output=True)
    m = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr.decode("utf8", "replace"))
    return float(m[-1]) if m else float("nan")


def rms_frames(x, ms=5.0):
    w = max(1, int(ms * SR / 1000))
    m = len(x) // w
    return 20 * np.log10(np.sqrt(np.mean(x[: m * w].reshape(m, w) ** 2, axis=1)) + 1e-9), w


def onset(fid, t_guess, before=0.06, after=0.15, rel_db=-20.0, lead=None):
    """Precise attack near t_guess: first ms where the envelope (150 Hz high-pass) exceeds
    rel_db relative to the step's peak (searched between t_guess-before and t_guess+after). With lead
    the attack is searched only in the lead seconds before the peak (for water: the splash of the foot
    entering, not the smaller splashes that precede it)."""
    a = t_guess - before
    y = np.abs(fft_filter(sec(fid, a - 0.2, t_guess + after + 0.2), hp=150))[int(0.2 * SR):]
    y = y[: int((before + after) * SR)]
    w = int(0.001 * SR)
    m = len(y) // w
    e = y[: m * w].reshape(m, w).max(axis=1)
    lo = 0
    if lead:
        lo = max(0, int(np.argmax(e)) - int(lead * 1000))
    i = lo + int(np.argmax(e[lo:] > 10 ** (rel_db / 20) * e.max()))
    return a + i * w / SR


def next_step(fid, t0, look=1.2, rel_db=-20.0, min_next=0.12):
    """Start of the next step after t0: after at least 60 ms of quiet (22 dB below the peak)
    a sharp rise (>12 dB) that comes within |rel_db| of the step's peak."""
    y = fft_filter(sec(fid, t0 - 0.2, t0 + look + 0.2), hp=150)[int(0.2 * SR):]
    ed, w = rms_frames(y, 5)
    pk = ed[: int(0.15 * SR / w)].max()
    start = int(min_next * SR / w)
    q = int(0.06 * SR / w)
    for i in range(start, len(ed)):
        quiet = ed[max(0, i - q):i].max()
        if ed[i] > pk + rel_db and quiet < pk - 22 and ed[i] - quiet > 12:
            j = i
            while j > start and ed[j - 1] < ed[j] - 1:
                j -= 1
            return t0 + j * w / SR
    return t0 + look


# ------------------------------------------------------------------ a single step
clips = []  # (prefix, data)


def step(name, fid, t, what, maxlen, minlen=0.2, hp=70, lp=None, tail_db=-36.0, tau=None, extra="",
          on_after=0.15, on_rel=-20.0, on_lead=None, min_next=0.12):
    x0 = src(fid)
    t0 = onset(fid, t, after=on_after, rel_db=on_rel, lead=on_lead)
    a = t0 - PRE
    nxt = next_step(fid, t0, min_next=min_next)
    limit = min(maxlen, nxt - 0.015 - a)  # no next step in the tail
    pad = 0.3
    y = fft_filter(sec(fid, a - pad, a + limit + pad), hp=hp, lp=lp)[int(pad * SR): int((pad + limit) * SR)]
    y = y - np.mean(y)
    # background before the step (to tell where the step died out)
    bg = fft_filter(sec(fid, a - 0.45, a + 0.05), hp=hp, lp=lp)[int(0.1 * SR): int(0.35 * SR)]
    bg_db = db(np.sqrt(np.mean(bg ** 2)) + 1e-9) if np.any(bg) else -120.0
    ed, w = rms_frames(y, 10)
    ip = int(np.argmax(ed))
    floor = max(ed[ip] + tail_db, bg_db + 4)
    end = len(ed)
    for i in range(ip, len(ed)):
        if ed[i:i + 5].max() < floor:
            end = i
            break
    L = min(len(y), max(int(minlen * SR), end * w + int(0.03 * SR)))
    y = y[:L]
    if tau:  # shortened tail: lowers the background after the step
        y = y * decay_env(len(y), max(0.0, (ip + 1) * w / SR), tau)
    fo = min(0.06, 0.3 * L / SR)
    y = fades(y, 0.003, fo)
    # clipping in the original: samples near 0 dBFS in the section used
    raw = x0[max(0, int(a * SR)): int((a + L / SR) * SR)]
    clip_n = int(np.sum(np.abs(raw) > 0.97))
    if clip_n:
        print(f"!! {name}: {clip_n} samples near 0 dBFS in the original")
    y = normalize_peak(y, -3.0)
    edits = (f"mono, attack at {t0:.3f} s (clip starts 5 ms before), high-pass {hp} Hz"
             + (f", low-pass {lp / 1000:g} kHz" if lp else "")
             + (f", tail damped after the peak (tau {tau * 1000:.0f} ms)" if tau else "")
             + f", ends when the step dies out, fades 3/{fo * 1000:.0f} ms" + extra)
    clips.append(dict(name=name, prefix=re.sub(r"\d+\.wav$", "", name), fid=fid, rng=(a, a + L / SR),
                      what=what, edits=edits, y=y, next=nxt, raw_peak=db(np.max(np.abs(raw)) + 1e-12)))


# ------------------------------------------------------------------ gravel
GH = "step on gravel"
step("step_gravel_01.wav", "556002", 3.702, GH + " (mountain boots)", 0.55, 0.30)
step("step_gravel_02.wav", "556002", 4.769, GH + " (mountain boots)", 0.55, 0.30)
step("step_gravel_03.wav", "556002", 7.019, GH + " (mountain boots)", 0.55, 0.30)
step("step_gravel_04.wav", "556002", 11.559, GH + " (mountain boots)", 0.55, 0.30)
step("step_gravel_05.wav", "521588", 0.100, GH + " crunchy (trekking boots)", 0.55, 0.30)
step("step_gravel_06.wav", "521588", 0.858, GH + " crunchy (trekking boots)", 0.55, 0.30)
step("step_gravel_07.wav", "521588", 1.561, GH + " crunchy (trekking boots)", 0.55, 0.30)
step("step_gravel_08.wav", "854495", 0.254, GH + " coarse (dirt road)", 0.55, 0.30)
step("step_gravel_09.wav", "854495", 5.837, GH + " coarse (dirt road)", 0.55, 0.30)
step("step_gravel_10.wav", "854495", 11.698, GH + " coarse (dirt road)", 0.55, 0.30)

# ------------------------------------------------------------------ mud
FA = "step in mud"
M = dict(min_next=0.35)  # the suction when the foot lifts off is part of the same step
step("step_mud_01.wav", "548384", 1.008, FA + " (mountain boots)", 0.60, 0.30, **M)
step("step_mud_02.wav", "548384", 2.110, FA + " (mountain boots)", 0.60, 0.30, **M)
step("step_mud_03.wav", "548384", 3.078, FA + " (mountain boots)", 0.60, 0.30, **M)
# check: it used to be the running step at 6.750 s; now the fourth walking step (4.24 s), as the game requires
step("step_mud_04.wav", "548384", 4.220, FA + " (mountain boots)", 0.60, 0.30, **M)
step("step_mud_05.wav", "488068", 0.195, FA + " soft (suction)", 0.60, 0.30, hp=90, tau=0.12, **M)
step("step_mud_06.wav", "488068", 1.901, FA + " soft (suction)", 0.60, 0.30, hp=90, tau=0.12, **M)
step("step_mud_07.wav", "611278", 0.389, FA + " mixed with slush and water", 0.60, 0.30, **M)
step("step_mud_08.wav", "611278", 13.634, FA + " mixed with slush and water", 0.60, 0.30, **M)

# ------------------------------------------------------------------ rock
RO = "step on rock"
R = dict(on_lead=0.03)  # attack = the heel strike, not the rustles that precede it
step("step_rock_01.wav", "521590", 0.095, RO + " (trekking boots)", 0.45, 0.20, **R)
step("step_rock_02.wav", "521590", 0.693, RO + " (trekking boots)", 0.45, 0.20, **R)
step("step_rock_03.wav", "521590", 1.257, RO + " (trekking boots)", 0.45, 0.20, **R)
step("step_rock_04.wav", "521590", 2.395, RO + " (trekking boots)", 0.45, 0.20, **R)
step("step_rock_05.wav", "770085", 0.479, RO + " (wet shoes on rocky ground)", 0.45, 0.20, **R)
step("step_rock_06.wav", "770085", 2.664, RO + " (wet shoes on rocky ground)", 0.45, 0.20, **R)
step("step_rock_07.wav", "770085", 3.672, RO + " (wet shoes on rocky ground)", 0.45, 0.20, **R)
step("step_rock_08.wav", "770085", 5.951, RO + " (wet shoes on rocky ground)", 0.45, 0.20, **R)

# ------------------------------------------------------------------ shallow water
AC = "step in shallow water"
W = dict(on_after=0.5, on_rel=-20.0, on_lead=0.06, min_next=0.3)  # the attack is the main splash
step("step_water_01.wav", "369580", 3.417, AC + " of a still stream", 0.70, 0.30, **W)
# check: it used to be the step at 7.0 s, but there the strong splashes are three (7.14, 7.20, 7.29 s) and the clip
# started from the third, with a fourth strong splash at 0.17 s; now the clean splash at 6.10 s (lower background)
step("step_water_02.wav", "369580", 6.000, AC + " of a still stream", 0.70, 0.30, **W)
step("step_water_03.wav", "369580", 7.900, AC + " of a still stream", 0.70, 0.30, **W)
step("step_water_04.wav", "369580", 10.042, AC + " of a still stream", 0.70, 0.30, **W)
step("step_water_05.wav", "369580", 12.100, AC + " of a still stream", 0.70, 0.30, **W)
step("step_water_06.wav", "531566", 3.682, AC + " (puddle)", 0.70, 0.30, **W)


# ------------------------------------------------------------------ even loudness per prefix, checks, output
def tail_events(y):
    """Second events in the tail: sharp rise (>9 dB in 40 ms) within 15 dB of the peak,
    more than 120 ms after the peak."""
    ed, w = rms_frames(y, 5)
    ip = int(np.argmax(ed))
    out = []
    for i in range(ip + int(0.12 * SR / w), len(ed)):
        if ed[i] > ed[ip] - 15 and ed[i] - ed[max(0, i - 8):i].min() > 9:
            out.append(round(i * w / SR, 3))
    return out


def attack_ms(y):
    """Where the envelope (1 ms) first exceeds -20 dB from the peak."""
    a = np.abs(y)
    w = int(0.001 * SR)
    m = len(a) // w
    e = a[: m * w].reshape(m, w).max(axis=1)
    return float(np.argmax(e > 0.1 * e.max())) * w / SR * 1000


manifest = []
for pre in dict.fromkeys(c["prefix"] for c in clips):
    group = [c for c in clips if c["prefix"] == pre]
    for c in group:
        c["l0"] = lufs_of(c["y"])
    ls = np.array([c["l0"] for c in group])
    med = float(np.median(ls))
    target = max(float(ls.min()), med - 2.0)  # never above -3 dBFS: only the loudest are lowered
    print(f"\n{pre}: LUFS at peak -3 dBFS from {ls.min():.1f} to {ls.max():.1f} (median {med:.1f}) -> {target:.1f}")
    for c in group:
        g = min(0.0, target - c["l0"])
        y = (c["y"] * 10 ** (g / 20)).astype(np.float32)
        path = os.path.join(OUT, c["name"])
        export(y, path)
        lu = lufs_of(y)
        pk = db(np.max(np.abs(y)))
        tails = tail_events(y)
        att = attack_ms(y)
        dur = len(y) / SR
        edits = c["edits"] + (f", then {g:.1f} dB to even out the group loudness" if g < -0.05 else "")
        manifest.append({"file": c["name"], "src": c["fid"], "range_s": [round(c["rng"][0], 3), round(c["rng"][1], 3)],
                         "use": c["what"], "edits": edits, "dur": round(dur, 3), "channels": 1,
                         "peak_dbfs": round(pk, 1), "lufs": round(lu, 1),
                         "attack_ms": round(att, 1), "next_step_s": round(c["next"], 3)})
        warn = (" TAIL:" + str(tails)) if tails else ""
        print(f"{c['name']:24s} {dur:5.2f}s peak {pk:5.1f} dBFS {lu:6.1f} LUFS attack {att:4.1f} ms "
              f"({c['fid']} {c['rng'][0]:.3f}-{c['rng'][1]:.3f}, next step {c['next']:.3f}, "
              f"orig peak {c['raw_peak']:.1f}){warn}")

with open(os.path.join(HERE, "manifest_steps_outdoor_hard.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
