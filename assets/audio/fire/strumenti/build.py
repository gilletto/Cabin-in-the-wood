"""Costruisce i suoni del camino dalle registrazioni CC0 scaricate.
uso: python -I build.py <cartella originali> <cartella di uscita>
Servono numpy e ffmpeg (percorso in analyze.py, variabile FF)."""
import sys, os, json
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from audtools import (load, SR, db, fft_filter, find_hits, cut_hit, normalize_peak, normalize_rms,
                      make_loop, export, normalize_loud, decay_env)

SRC = sys.argv[1]
OUT = sys.argv[2]
os.makedirs(OUT, exist_ok=True)
manifest = []
_cache = {}


def src(fid):
    """Originale: assets/audio/fire/originali/freesound_<id>_*.ogg (o fs_<id>/fs_<id>.ogg)."""
    if fid not in _cache:
        import glob
        hit = glob.glob(os.path.join(SRC, f"freesound_{fid}_*.ogg"))
        path = hit[0] if hit else os.path.join(SRC, f"fs_{fid}", f"fs_{fid}.ogg")
        _cache[fid] = load(path)
    return _cache[fid]


def sec(fid, a, b):
    x = src(fid)
    return x[int(a * SR): int(b * SR)].copy()


def raw_peak(x, pos, after=0.08):
    """Picco a banda piena attorno al colpo: >0,94 = probabilmente saturato."""
    return float(np.max(np.abs(x[max(0, pos - int(0.005 * SR)): pos + int(after * SR)])))


def fades(x, fi=0.005, fo=0.05):
    x = x.copy()
    a, b = int(fi * SR), int(fo * SR)
    if a:
        x[:a] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, a))
    if b:
        x[-b:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, b))
    return x


def save(name, x, fid, what, edits, rng=None):
    path = os.path.join(OUT, name)
    export(x, path)
    manifest.append({"file": name, "src": fid, "range_s": rng, "use": what, "edits": edits,
                     "dur": round(len(x) / SR, 3)})
    print(f"{name:34s} {len(x)/SR:6.2f}s  picco {db(float(np.max(np.abs(x)))):6.1f}  rms {db(float(np.sqrt(np.mean(x**2)))):6.1f}")


# ------------------------------------------------------------------ letti in loop
def bed(name, fid, a, b, hp, a_db, what):
    x = sec(fid, a, b + 2.0)
    x = fft_filter(x, hp=hp)
    x = x - np.mean(x)
    x = make_loop(x, 2.0)
    x, red = normalize_loud(x, a_db, -1.0)
    print(f"   {name}: limitatore -{red} dB RMS")
    save(name, x, fid, what,
         f"mono, passa-alto {hp:g} Hz, tratto {a:g}-{b + 2:g} s, anello con dissolvenza incrociata di 2 s, "
         f"volume percepito {a_db:g} dB(A) FS, limitatore a -1 dBFS", [a, b + 2.0])


bed("camino_loop_calmo_01.wav", "484338", 8.0, 98.0, 35, -32, "letto in loop: fiamma piccola che crepita (fuoco calmo/che cala)")
bed("camino_loop_calmo_02.wav", "800660", 20.0, 110.0, 40, -32, "letto in loop: crepitio dentro il camino (fuoco calmo)")
bed("camino_loop_vivo_01.wav", "496130", 30.0, 120.0, 30, -31, "letto in loop: fuoco vivo con il rombo del tiraggio")

# ------------------------------------------------------------------ sfrigolio
x = sec("213802", 0.0, 12.5)
x = fft_filter(x, hp=900)
x = make_loop(x - np.mean(x), 1.5)
x, red = normalize_loud(x, -30, -1.0)
save("camino_sfrigolio_loop_01.wav", x, "213802", "loop del vapore (legna umida che sfrigola)",
     "mono, passa-alto 900 Hz (tolto il rombo), anello con dissolvenza di 1,5 s, volume percepito -30 dB(A) FS", [0.0, 12.5])

x = fades(fft_filter(sec("870180", 0.15, 4.9), hp=250), 0.01, 0.6)
save("camino_sfrigolio_01.wav", normalize_peak(x, -3), "870180", "sfrigolio forte (vapore)",
     "mono, tratto 0,15-4,9 s, passa-alto 250 Hz, dissolvenza finale 0,6 s, picco -3 dBFS", [0.15, 4.9])
# due sbuffi d'aria/vapore dal legno umido: le finestre di 2,2 s dove il
# fruscio acuto è più forte e continuo (20° percentile, così i clic non contano)
h = fft_filter(src("660297"), hp=1200, lp=12000)
w = int(0.05 * SR)
e = np.array([np.sqrt(np.mean(h[i * w:(i + 1) * w] ** 2)) for i in range(len(h) // w)])
win = 44
score = np.array([np.percentile(e[i:i + win], 20) for i in range(len(e) - win)])
picked = []
for i in np.argsort(score)[::-1]:
    if all(abs(i - j) > win for j in picked):
        picked.append(int(i))
    if len(picked) == 2:
        break
for k, i in enumerate(sorted(picked)):
    a = i * 0.05
    b = a + 2.2
    x = fades(fft_filter(sec("660297", a, b), hp=1000), 0.15, 0.5)
    save(f"camino_sfrigolio_{k + 2:02d}.wav", normalize_peak(x, -3), "660297",
         "sfrigolio breve (aria e vapore che escono dal legno umido)",
         f"mono, tratto {a:.2f}-{b:.2f} s, passa-alto 1 kHz, dissolvenze 150/500 ms, picco -3 dBFS", [round(a, 2), round(b, 2)])

# ------------------------------------------------------------------ scoppi e crepitii
# Colpi netti e non saturati nell'originale, da registrazioni con poco fondo.
# Per ogni sorgente i più netti diventano "scoppi" (finestra lunga: resta la
# coda di scintille), i successivi "crepitii" (finestra corta). Dopo il colpo
# un decadimento esponenziale abbassa il fondo del letto registrato.
pops, crackles = [], []
for fid, hp, npop, ncr in [("592380", 120, 2, 3), ("418274", 150, 2, 2), ("499032", 150, 2, 3),
                           ("138018", 150, 1, 2), ("220786", 150, 2, 1), ("563766", 150, 0, 1)]:
    x = src(fid)
    xf = fft_filter(x, hp=hp)
    hits = [hh for hh in find_hits(x, prom_db=24, min_gap_ms=500) if raw_peak(x, hh[0], 0.3) < 0.94]
    hits.sort(key=lambda t: -t[2])
    np_, nc = 0, 0
    for pos, amp, prom, bg in hits:
        big = np_ < npop
        L = 0.45 if big else 0.18
        a = max(0, pos - int(0.006 * SR))
        seg = xf[a:a + int(L * SR)].copy()
        if len(seg) < int(L * SR):
            continue
        # niente secondi colpi grossi dentro la coda
        tail = seg[int(0.06 * SR):]
        if len(tail) and np.max(np.abs(tail)) > 0.6 * np.max(np.abs(seg)):
            continue
        seg *= decay_env(len(seg), 0.03 if big else 0.012, 0.11 if big else 0.035)
        seg = fades(seg, 0.002, 0.04 if big else 0.02)
        (pops if big else crackles).append((prom, fid, pos / SR, seg, hp))
        if big:
            np_ += 1
        else:
            nc += 1
        if np_ >= npop and nc >= ncr:
            break


def take_spread(lst, k):
    """k elementi alternando le sorgenti (più varietà)."""
    by = {}
    for it in lst:
        by.setdefault(it[1], []).append(it)
    out = []
    while len(out) < k and any(by.values()):
        for f in list(by):
            if by[f] and len(out) < k:
                out.append(by[f].pop(0))
    return out


for i, (prom, fid, t, seg, hp) in enumerate(take_spread(pops, 9)):
    save(f"camino_scoppio_{i + 1:02d}.wav", normalize_peak(seg, -3), fid, "scoppio (evento 'pop' della combustione, crolli)",
         f"mono, colpo a {t:.3f} s, finestra 450 ms, passa-alto {hp} Hz, decadimento dopo 30 ms (tau 110 ms), picco -3 dBFS",
         [round(t - 0.006, 3), round(t - 0.006 + len(seg) / SR, 3)])
for i, (prom, fid, t, seg, hp) in enumerate(take_spread(crackles, 12)):
    save(f"camino_crepitio_{i + 1:02d}.wav", normalize_peak(seg, -3), fid, "crepitio breve (scoppiettio di fondo)",
         f"mono, colpo a {t:.3f} s, finestra 180 ms, passa-alto {hp} Hz, decadimento dopo 12 ms (tau 35 ms), picco -3 dBFS",
         [round(t - 0.006, 3), round(t - 0.006 + len(seg) / SR, 3)])

# ------------------------------------------------------------------ braci
# ticchettii: i crepitii più piccoli e secchi del fuoco quasi spento, solo acuti
x = src("484338")
xf = fft_filter(x, hp=2500)
hits = [hh for hh in find_hits(x, hf=3000, prom_db=22, min_gap_ms=500) if db(hh[1]) < -6.0]
hits.sort(key=lambda t: -t[2])
k = 0
for pos, amp, prom, bg in hits:
    seg = cut_hit(xf, pos, pre_ms=3, max_ms=140, min_ms=50, tail_db=-30, fade_out_ms=20)
    tail = seg[int(0.03 * SR):]
    if len(tail) and np.max(np.abs(tail)) > 0.5 * np.max(np.abs(seg)):
        continue
    k += 1
    save(f"camino_brace_{k:02d}.wav", normalize_peak(seg, -3), "484338", "ticchettio delle braci che si raffreddano",
         f"mono, colpo a {pos / SR:.3f} s, passa-alto 2,5 kHz, dissolvenze 2/20 ms, picco -3 dBFS",
         [round(pos / SR - 0.003, 3), round(pos / SR - 0.003 + len(seg) / SR, 3)])
    if k >= 6:
        break

# ------------------------------------------------------------------ crolli
x = src("681416")
hits = find_hits(x, hf=300, prom_db=20, min_gap_ms=900)
hits.sort(key=lambda t: -t[1])
k = 0
for pos, amp, prom, bg in hits[:2]:
    seg = cut_hit(fft_filter(x, hp=45), pos, pre_ms=8, max_ms=1400, min_ms=1000, tail_db=-45, fade_out_ms=250)
    k += 1
    save(f"camino_crollo_{k:02d}.wav", normalize_peak(seg, -2), "681416", "tonfo di un ciocco che crolla (evento 'collapse')",
         f"mono, colpo a {pos / SR:.3f} s, passa-alto 45 Hz, dissolvenza finale 250 ms, picco -2 dBFS",
         [round(pos / SR - 0.008, 3), round(pos / SR - 0.008 + len(seg) / SR, 3)])
x = src("734628")
hits = [hh for hh in find_hits(x, hf=300, prom_db=20, min_gap_ms=900) if db(hh[1]) < -0.5]
hits.sort(key=lambda t: -t[1])
for pos, amp, prom, bg in hits[:2]:
    seg = cut_hit(fft_filter(x, hp=45), pos, pre_ms=8, max_ms=1400, min_ms=1000, tail_db=-45, fade_out_ms=250)
    k += 1
    save(f"camino_crollo_{k:02d}.wav", normalize_peak(seg, -2), "734628", "tonfo di legna che si assesta (evento 'collapse')",
         f"mono, colpo a {pos / SR:.3f} s, passa-alto 45 Hz, dissolvenza finale 250 ms, picco -2 dBFS",
         [round(pos / SR - 0.008, 3), round(pos / SR - 0.008 + len(seg) / SR, 3)])

# ------------------------------------------------------------------ attizzatoio
for k, (a, b) in enumerate([(10.15, 11.45), (21.1, 22.3), (32.85, 34.2)]):
    x = fades(fft_filter(sec("423288", a, b), hp=80), 0.01, 0.15)
    save(f"camino_attizzatoio_{k + 1:02d}.wav", normalize_peak(x, -3), "423288",
         "attizzatoio che smuove i ciocchi carbonizzati (evento 'stir')",
         f"mono, tratto {a:g}-{b:g} s, passa-alto 80 Hz, dissolvenze 10/150 ms, picco -3 dBFS", [a, b])

with open(os.path.join(OUT, "_manifest.json"), "w", encoding="utf8") as f:
    json.dump(manifest, f, indent=1, ensure_ascii=False)
