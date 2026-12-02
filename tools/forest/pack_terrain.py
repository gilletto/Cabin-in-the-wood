"""Packs the terrain textures for Terrain3D (once only, then they are committed).

For each layer in assets/nature/terrain/<folder>/ (Poly Haven 1K photos) writes into
assets/nature/terrain/_packed/:
  <name>_albedo_height.png     RGB = colour, A = height (displacement, normalised)
  <name>_normal_roughness.png  RGB = OpenGL normal, A = roughness
and the .import file next to it (VRAM compression, mipmaps, no "normal map":
Terrain3D reads the channels as they are).
Then it puts a .gdignore in the folders of the original photos, so Godot does not
import them (they stay on disk as the source).

Usage (from the project folder):  python -I tools/forest/pack_terrain.py
"""
from pathlib import Path
import sys

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets" / "nature" / "terrain"
OUT = SRC / "_packed"
# (output name, source folder on disk)
LAYERS = [("leaves", "leaves"), ("needles", "needles"), ("mud", "mud"), ("path", "path"),
          ("grass", "grass"), ("rock", "rock"), ("gravel", "gravel")]

IMPORT_TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="res://assets/nature/terrain/_packed/{name}"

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
    sys.exit(f"missing *{key}* in {folder}")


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
    for name, src_folder in LAYERS:
        folder = SRC / src_folder
        diff = Image.open(find(folder, "_diff_")).convert("RGB")
        nor = Image.open(find(folder, "_nor_gl_")).convert("RGB")
        height = gray8(find(folder, "_disp_"), True)
        rough = gray8(find(folder, "_rough_"), False)
        size = diff.size
        for im in (nor, height, rough):
            if im.size != size:
                sys.exit(f"{name}: different sizes")
        alb = Image.merge("RGBA", (*diff.split(), height))
        nrm = Image.merge("RGBA", (*nor.split(), rough))
        for img, suffix in ((alb, "albedo_height"), (nrm, "normal_roughness")):
            fname = f"{name}_{suffix}.png"
            img.save(OUT / fname, optimize=True)
            (OUT / (fname + ".import")).write_text(IMPORT_TEMPLATE.format(name=fname), encoding="utf-8")
        (folder / ".gdignore").write_text("", encoding="utf-8")
        print(f"{name}: ok {size}")


if __name__ == "__main__":
    main()
