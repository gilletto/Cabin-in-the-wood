"""Mix offline di 60 s con la logica di fire_audio.gd (livelli, Poisson, eventi)
per stimare picchi/RMS al Master. dist_db = guadagno 3D (max_db +4 da vicino)."""
import sys, os, glob
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from audtools import load, SR, db

D = sys.argv[1]
OUT = sys.argv[2] if len(sys.argv) > 2 else None
rng = np.random.default_rng(7)
grp = lambda g: [load(p) for p in sorted(glob.glob(os.path.join(D, f"camino_{g}_[0-9]*.wav")))]
calm = load(os.path.join(D, "camino_loop_calmo_01.wav"))
live = load(os.path.join(D, "camino_loop_vivo_01.wav"))
hiss = load(os.path.join(D, "camino_sfrigolio_loop_01.wav"))
cr, po, br, co = grp("crepitio"), grp("scoppio"), grp("brace"), grp("crollo")
dur = 60.0
n = int(dur * SR)
mix = np.zeros(n, np.float32)
g = lambda d: 10 ** (d / 20)
sm = lambda e: e * e * (3 - 2 * e)
def ss(a, b, x):
    return sm(np.clip((x - a) / (b - a), 0, 1))
step = 441
gc = gl = 0.0
hiss_env = 0.0
DIST = float(os.environ.get("DIST_DB", "4"))
o_c, o_l, o_h = rng.integers(len(calm)), rng.integers(len(live)), rng.integers(len(hiss))
def add(arr, at, gain):
    s = arr[rng.integers(len(arr))]
    # pitch ±6% con ricampionamento lineare
    r = 1 + rng.uniform(-0.06, 0.06)
    idx = np.arange(0, len(s) - 1, r)
    s2 = np.interp(idx, np.arange(len(s)), s)
    m = min(len(s2), n - at)
    if m > 0:
        mix[at:at + m] += s2[:m] * gain
for blk in range(0, n, step):
    t = blk / SR
    hrr = min(t / 15.0, 1.0) * 18.0 if t < 40 else 18.0 * np.exp(-(t - 40) / 5)
    k = min(np.sqrt(hrr / 18.0), 1.4)
    on = 1.0 if hrr > 0.05 else 0.0
    tc = on * (0.12 + 0.88 * ss(0, 0.45, k)) * (1 - 0.5 * ss(0.6, 1.1, k))
    tl = on * ss(0.3, 1.0, k)
    gc += (tc - gc) * (1 - np.exp(-0.01 / 0.5))
    gl += (tl - gl) * (1 - np.exp(-0.01 / 0.7))
    hiss_env *= np.exp(-0.01 / 1.1)
    if 15 < t < 25 and rng.random() < 0.012:
        hiss_env = min(hiss_env + 0.35 + 0.5 * 0.6, 1.0)
    i = np.arange(blk, min(blk + step, n))
    mix[i] += (calm[(i + o_c) % len(calm)] * g(-7) * gc + live[(i + o_l) % len(live)] * g(-6) * gl
               + hiss[(i + o_h) % len(hiss)] * g(-10) * hiss_env) * g(DIST)
    rate = (0.08 + 1.3 * min(k, 1.3)) if hrr > 0.1 else 0
    if rng.random() < rate * 0.01:
        add(cr, blk, g(-16 + 7 * min(k, 1) + rng.uniform(-5, 2) + rng.uniform(-1.5, 1) + DIST))
    if hrr > 2 and rng.random() < 0.6 * k * 0.01:  # ~0,6 pop/s a fuoco pieno
        s = rng.random()
        add(po, blk, g(-14 + 9 * s + rng.uniform(-1.5, 1) + DIST))
    if abs(t - 40.0) < 0.005:
        add(co, blk, g(-12 + 7 * 0.9 + DIST))
        add(po, blk, g(-16 + 6 * 0.9 + DIST))
    glow = min(max((t - 25) / 15, 0), 1)
    if rng.random() < 0.9 * glow * max(1 - k, 0) * 0.01:
        add(br, blk, g(-20 + rng.uniform(-4, 2) + DIST))
pk = float(np.max(np.abs(mix)))
w = SR // 2
rms = [db(float(np.sqrt(np.mean(mix[j:j + w] ** 2)))) for j in range(0, n - w, w)]
print(f"dist {DIST:+.0f} dB: picco mix {db(pk):.1f} dBFS, campioni oltre 0 dBFS {int(np.sum(np.abs(mix) >= 1.0))}, "
      f"RMS per 0,5 s: min {min(rms):.1f} / mediana {np.median(rms):.1f} / max {max(rms):.1f} dBFS")
for a, b, lab in [(0, 5, "accensione"), (20, 38, "fuoco pieno"), (55, 60, "braci")]:
    seg = mix[int(a * SR):int(b * SR)]
    print(f"   {lab:12s} RMS {db(float(np.sqrt(np.mean(seg ** 2)))):6.1f}  picco {db(float(np.max(np.abs(seg)))):6.1f}")
if OUT:
    from audtools import export
    export(mix, OUT)
