"""Strumenti di taglio/loop/esportazione per i suoni del camino."""
import subprocess, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from analyze import load, SR, FF, db


def fft_filter(x, hp=None, lp=None, slope_hz=None):
    """Filtro a fase zero con bordi morbidi (coseno) nel dominio della frequenza."""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    g = np.ones_like(f)
    if hp:
        w = slope_hz or hp * 0.5
        g *= np.clip((f - (hp - w)) / w, 0, 1)
        g = g * g * (3 - 2 * g)
    if lp:
        w = slope_hz or lp * 0.25
        h = np.clip(((lp + w) - f) / w, 0, 1)
        g *= h * h * (3 - 2 * h)
    return np.fft.irfft(X * g, n).astype(np.float32)


def envelope(x, win_ms=1.0):
    w = max(1, int(win_ms * SR / 1000))
    m = len(x) // w
    return np.abs(x[: m * w]).reshape(m, w).max(axis=1), w


def moving_median(e, half):
    # mediana mobile grezza a passi (abbastanza per lo sfondo)
    out = np.empty_like(e)
    step = max(1, half // 4)
    idx = np.arange(0, len(e), step)
    vals = [np.median(e[max(0, i - half): i + half + 1]) for i in idx]
    out[:] = np.interp(np.arange(len(e)), idx, vals)
    return out


def find_hits(x, hf=1500.0, prom_db=18.0, min_gap_ms=250.0):
    """Transienti netti: inviluppo del passa-alto sopra lo sfondo locale."""
    h = fft_filter(x, hp=hf)
    e, w = envelope(h, 1.0)
    bg = moving_median(e, 200) + 1e-7
    r = e / bg
    thr = 10 ** (prom_db / 20)
    gap = int(min_gap_ms)
    hits = []
    i = 0
    cand = np.where(r > thr)[0]
    for c in cand:
        lo, hi = max(0, c - gap // 2), min(len(r), c + gap // 2)
        if r[c] == r[lo:hi].max():
            hits.append((c * w, float(e[c]), float(r[c]), float(bg[c])))
    # tieni i massimi locali distanziati
    hits.sort(key=lambda t: -t[2])
    kept = []
    for hpos in hits:
        if all(abs(hpos[0] - k[0]) > min_gap_ms * SR / 1000 for k in kept):
            kept.append(hpos)
    return sorted(kept, key=lambda t: t[0])


def cut_hit(x, pos, pre_ms=6.0, max_ms=500.0, min_ms=120.0, tail_db=-30.0, fade_out_ms=40.0):
    """Taglia un colpo: parte poco prima, finisce quando l'energia cala di tail_db
    sotto il picco (o torna allo sfondo), con dissolvenze."""
    a = max(0, pos - int(pre_ms * SR / 1000))
    b = min(len(x), pos + int(max_ms * SR / 1000))
    seg = x[a:b].copy()
    w = int(0.005 * SR)
    m = len(seg) // w
    rms = np.sqrt(np.mean(seg[: m * w].reshape(m, w) ** 2, axis=1) + 1e-12)
    pk = rms.max()
    pre_bg = np.sqrt(np.mean(x[max(0, a - int(0.2 * SR)):a] ** 2) + 1e-12) if a > 0 else rms[0]
    floor = max(pk * 10 ** (tail_db / 20), pre_bg * 1.4)
    end = m
    imax = int(np.argmax(rms))
    for i in range(imax, m - 3):
        if rms[i:i + 4].max() < floor:
            end = i + 4
            break
    L = max(int(min_ms * SR / 1000), end * w)
    L = min(L, len(seg))
    seg = seg[:L]
    fi = int(0.002 * SR)
    fo = min(int(fade_out_ms * SR / 1000), L // 2)
    seg[:fi] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, fi))
    seg[-fo:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, fo))
    return seg


def normalize_peak(x, peak_db=-3.0):
    p = np.max(np.abs(x)) + 1e-12
    return (x * (10 ** (peak_db / 20) / p)).astype(np.float32)


def normalize_rms(x, rms_db=-23.0, peak_max_db=-1.0):
    r = np.sqrt(np.mean(x ** 2)) + 1e-12
    g = 10 ** (rms_db / 20) / r
    p = np.max(np.abs(x)) * g
    lim = 10 ** (peak_max_db / 20)
    if p > lim:
        # schiaccia solo i picchi rari (limitatore morbido)
        y = x * g
        y = soft_limit(y, lim)
        return y.astype(np.float32)
    return (x * g).astype(np.float32)


def soft_limit(y, lim):
    """Limitatore con attacco istantaneo a sguardo avanti e rilascio 50 ms."""
    a = np.abs(y)
    need = np.minimum(1.0, lim / np.maximum(a, 1e-9))
    la = int(0.002 * SR)
    # minimo in avanti su 2 ms (sguardo avanti) poi rilascio esponenziale
    g = need.copy()
    for k in range(1, la):
        g[:-k] = np.minimum(g[:-k], need[k:])
    rel = np.exp(-1.0 / (0.05 * SR))
    out = np.empty_like(g)
    cur = 1.0
    for i in range(len(g)):
        cur = g[i] if g[i] < cur else g[i] + (cur - g[i]) * rel
        out[i] = cur
    return y * out


def make_loop(x, xfade_s=2.0):
    """Anello senza giunture: la coda (xfade_s) si dissolve a potenza costante
    nella testa. Il risultato è lungo len(x) - xfade."""
    n = int(xfade_s * SR)
    body = x[: len(x) - n].copy()
    tail = x[len(x) - n:]
    t = np.linspace(0, 1, n, endpoint=False)
    gi = np.sin(0.5 * np.pi * t)
    go = np.cos(0.5 * np.pi * t)
    body[:n] = body[:n] * gi + tail * go
    return body


def export(x, path, q=6):
    x = np.clip(x, -1.0, 1.0).astype(np.float32)
    ext = os.path.splitext(path)[1].lower()
    cmd = [FF, "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-"]
    if ext == ".ogg":
        cmd += ["-c:a", "libvorbis", "-q:a", str(q)]
    else:
        cmd += ["-c:a", "pcm_s16le"]
    cmd += ["-map_metadata", "-1", path]
    subprocess.run(cmd, input=x.tobytes(), check=True)


def a_weight_rms(x):
    """RMS pesato A (approssima quanto forte si sente, il rombo conta poco)."""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    f2 = f * f
    ra = (12194.0 ** 2 * f2 * f2) / ((f2 + 20.6 ** 2) * np.sqrt((f2 + 107.7 ** 2) * (f2 + 737.9 ** 2)) * (f2 + 12194.0 ** 2))
    ra = ra / (ra[np.argmin(np.abs(f - 1000))] + 1e-20)
    y = np.fft.irfft(X * ra, n)
    return float(np.sqrt(np.mean(y ** 2)))


def normalize_loud(x, a_db=-30.0, peak_max_db=-1.0):
    """Porta il volume percepito (RMS pesato A) a a_db; i picchi rari sopra
    peak_max_db passano dal limitatore. Ritorna (segnale, dB tolti dal limitatore)."""
    g = 10 ** (a_db / 20) / (a_weight_rms(x) + 1e-12)
    y = x * g
    lim = 10 ** (peak_max_db / 20)
    before = float(np.sqrt(np.mean(y ** 2)))
    if np.max(np.abs(y)) > lim:
        y = soft_limit(y, lim)
    after = float(np.sqrt(np.mean(y ** 2)))
    return y.astype(np.float32), round(20 * np.log10(before / max(after, 1e-12)), 2)


def decay_env(n, hold_s, tau_s):
    t = np.arange(n) / SR
    return np.where(t < hold_s, 1.0, np.exp(-(t - hold_s) / tau_s)).astype(np.float32)
