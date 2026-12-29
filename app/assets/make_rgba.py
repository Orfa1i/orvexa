"""Convert the Vista aurora background to raw RGBA8 for ui.Window.upload_image.

Usage: python app/assets/make_rgba.py  (writes dist/assets/vista-aurora.rgba)
Output size must match AURORA_W / AURORA_H in app/app.blood.
"""
import pathlib
import sys

from PIL import Image

W, H = 1920, 1274
root = pathlib.Path(__file__).resolve().parents[2]
src = root / "app" / "assets" / "vista-aurora.jpg"
out = root / "dist" / "assets" / "vista-aurora.rgba"
img = Image.open(src).convert("RGBA").resize((W, H), Image.LANCZOS)
out.parent.mkdir(parents=True, exist_ok=True)
data = img.tobytes()
assert len(data) == W * H * 4
out.write_bytes(data)
print(f"wrote {out} ({len(data)} bytes)")
sys.exit(0)
