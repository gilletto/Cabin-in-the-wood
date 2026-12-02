"""Objective analysis of audio files: decodes with ffmpeg to float32 mono 44.1k."""
import subprocess, sys, json
import numpy as np

FF = r"C:\ffmpeg\bin\ffmpeg.exe"
SR = 44100


def load(path, mono=True, sr=SR):
    cmd = [FF, "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le", "-ar", str(sr)]
    if mono:
        cmd += ["-ac", "1"]
    else:
        cmd += ["-ac", "2"]
    cmd += ["-"]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    x = np.frombuffer(raw, dtype=np.float32).copy()
    if not mono:
        x = x.reshape(-1, 2)
    return x


def probe(path):
    r = subprocess.run([FF.replace("ffmpeg.exe", "ffprobe.exe"), "-v", "error", "-show_entries",
                        "stream=codec_name,sample_rate,channels,bit_rate:format=duration", "-of", "json", path],
                       capture_output=True, text=True)
    try:
        return json.loads(r.stdout)
    except Exception:
        return {}


def db(v):
    return 20 * np.log10(max(v, 1e-12))


def stats(x, sr=SR):
    n = len(x)
    peak = float(np.max(np.abs(x))) if n else 0
    rms = float(np.sqrt(np.mean(x ** 2))) if n else 0
    dc = float(np.mean(x)) if n else 0
    clip = int(np.sum(np.abs(x) >= 0.999))
    # RMS over 50 ms windows: dynamics
    w = int(0.05 * sr)
    m = n // w
    fr = np.sqrt(np.mean(x[: m * w].reshape(m, w) ** 2, axis=1)) if m else np.array([0.0])
    # transients: high-pass energy (>2 kHz) over 5 ms windows, peaks above median*6
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / sr)
    spec = np.abs(X) ** 2
    tot = spec.sum() + 1e-20
    bands = {}
    for lo, hi in [(0, 150), (150, 600), (600, 2000), (2000, 6000), (6000, 22050)]:
        bands[f"{lo}-{hi}"] = round(float(spec[(f >= lo) & (f < hi)].sum() / tot * 100), 1)
    cent = float((f * spec).sum() / tot)
    hp = np.fft.irfft(X * (f > 2000), n)
    w2 = int(0.005 * sr)
    m2 = n // w2
    e = np.sqrt(np.mean(hp[: m2 * w2].reshape(m2, w2) ** 2, axis=1)) if m2 else np.array([0.0])
    med = np.median(e) + 1e-9
    onsets = int(np.sum((e[1:] > med * 6) & (e[:-1] <= med * 6)))
    return {
        "dur": round(n / sr, 2), "peak_db": round(db(peak), 1), "rms_db": round(db(rms), 1),
        "crest_db": round(db(peak) - db(rms), 1), "dc": round(dc, 5), "clip": clip,
        "rms50_p10_db": round(db(float(np.percentile(fr, 10))), 1),
        "rms50_p90_db": round(db(float(np.percentile(fr, 90))), 1),
        "centroid_hz": round(cent), "bands_pct": bands, "hf_onsets_per_s": round(onsets / max(n / sr, 1e-3), 2),
    }


def seam(x, sr=SR):
    """Jump at the loop point: end->start difference compared to the typical step."""
    jump = abs(float(x[0]) - float(x[-1]))
    typ = float(np.median(np.abs(np.diff(x)))) + 1e-9
    # RMS of the last/first 50 ms
    w = int(0.05 * sr)
    r_end = db(float(np.sqrt(np.mean(x[-w:] ** 2))))
    r_beg = db(float(np.sqrt(np.mean(x[:w] ** 2))))
    return {"jump": round(jump, 5), "jump_over_typ_step": round(jump / typ, 1), "rms_end_db": round(r_end, 1), "rms_begin_db": round(r_beg, 1)}


if __name__ == "__main__":
    for p in sys.argv[1:]:
        x = load(p)
        pr = probe(p)
        st = stats(x)
        out = {"file": p.replace("\\", "/").split("/")[-1], "probe": pr.get("streams", [{}])[0] if pr else {}, **st}
        if "loop" in p:
            out["seam"] = seam(x)
        print(json.dumps(out))
