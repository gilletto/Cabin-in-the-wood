"""Impacchetta le texture del terreno per Terrain3D (una volta sola, poi si committano).

Per ogni strato in assets/nature/terreno/<nome>/ (foto Poly Haven 1K) scrive in
assets/nature/terreno/_impacchettate/:
  <nome>_albedo_altezza.png   RGB = colore, A = altezza (displacement, normalizzata)
  <nome>_normal_rugosita.png  RGB = normal OpenGL, A = rugosità
e il file .import accanto (compressione VRAM, mipmap, niente "normal map":
Terrain3D legge i canali così come sono).
Poi mette un .gdignore nelle cartelle delle foto originali, così Godot non le
importa (restano sul disco come sorgente).

Uso (dalla cartella del progetto):  python -I tools/bosco/impacchetta_terreno.py
"""
from pathlib import Path
import sys

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets" / "nature" / "terreno"
OUT = SRC / "_impacchettate"
LAYERS = ["foglie", "aghi", "fango", "sentiero", "erba", "roccia", "ghiaia"]

IMPORT_TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="res://assets/nature/terreno/_impacchettate/{name}"

[params]

compress/mode=2
compress/high_quality=true
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=2
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=false
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""


def find(folder: Path, key: str) -> Path:
    for f in sorted(folder.iterdir()):
        if key in f.name.lower() and f.suffix.lower() == ".png":
            return f
    sys.exit(f"manca *{key}* in {folder}")


def gray8(path: Path, normalize: bool) -> Image.Image:
    im = Image.open(path)
    if im.mode in ("I;16", "I;16B", "I"):
        im = im.convert("I")
        lo, hi = im.getextrema()
        span = max(hi - lo, 1)
        if not normalize:
            lo, span = 0, 65535
        return im.point(lambda v: (v - lo) * 255.0 / span).convert("L")
    im = im.convert("L")
    if normalize:
        lo, hi = im.getextrema()
        span = max(hi - lo, 1)
        im = im.point(lambda v: (v - lo) * 255.0 / span)
    return im


def main() -> None:
    OUT.mkdir(exist_ok=True)
    for name in LAYERS:
        folder = SRC / name
        diff = Image.open(find(folder, "_diff_")).convert("RGB")
        nor = Image.open(find(folder, "_nor_gl_")).convert("RGB")
        height = gray8(find(folder, "_disp_"), True)
        rough = gray8(find(folder, "_rough_"), False)
        size = diff.size
        for im in (nor, height, rough):
            if im.size != size:
                sys.exit(f"{name}: dimensioni diverse")
        alb = Image.merge("RGBA", (*diff.split(), height))
        nrm = Image.merge("RGBA", (*nor.split(), rough))
        for img, suffix in ((alb, "albedo_altezza"), (nrm, "normal_rugosita")):
            fname = f"{name}_{suffix}.png"
            img.save(OUT / fname, optimize=True)
            (OUT / (fname + ".import")).write_text(IMPORT_TEMPLATE.format(name=fname), encoding="utf-8")
        (folder / ".gdignore").write_text("", encoding="utf-8")
        print(f"{name}: ok {size}")


if __name__ == "__main__":
    main()
