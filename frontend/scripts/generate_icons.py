"""Generate Cansays app icons for web, Android and iOS from one vector-like motif."""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]


def gradient_image(size: int) -> Image.Image:
    small = Image.new("RGB", (256, 256))
    px = small.load()
    c0, c1, c2 = (0x4F, 0x46, 0xE5), (0x7C, 0x3A, 0xED), (0x06, 0xB6, 0xD4)
    for y in range(256):
        for x in range(256):
            t = (x + y) / 510.0
            if t < 0.5:
                k = t / 0.5
                col = tuple(int(c0[i] + (c1[i] - c0[i]) * k) for i in range(3))
            else:
                k = (t - 0.5) / 0.5
                col = tuple(int(c1[i] + (c2[i] - c1[i]) * k) for i in range(3))
            px[x, y] = col
    return small.resize((size, size), Image.Resampling.BICUBIC).convert("RGBA")


def make_icon(size: int = 1024, *, maskable: bool = False, rounded: bool = True) -> Image.Image:
    ss = 2
    S = size * ss
    grad = gradient_image(S)
    if maskable:
        base = grad
        scale = 0.78
    else:
        if rounded:
            mask = Image.new("L", (S, S), 0)
            ImageDraw.Draw(mask).rounded_rectangle((0, 0, S - 1, S - 1), radius=int(S * 0.225), fill=255)
            base = Image.new("RGBA", (S, S), (0, 0, 0, 0))
            base.paste(grad, (0, 0), mask)
        else:
            base = grad
        scale = 1.0

    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    cx = S / 2
    cy = S / 2
    # White C ring + play glyph, centred and scaled inside the safe area.
    m = scale
    stroke = int(S * 0.088 * m)
    r = S * 0.255 * m
    bbox = (cx - r, cy - r, cx + r, cy + r)
    draw.arc(bbox, start=41, end=319, fill=(255, 255, 255, 255), width=stroke)
    # Round the arc caps.
    cap = stroke / 2
    import math
    for deg in (41, 319):
        rad = math.radians(deg)
        px = cx + r * math.cos(rad)
        py = cy + r * math.sin(rad)
        draw.ellipse((px - cap, py - cap, px + cap, py + cap), fill=(255, 255, 255, 255))

    def P(x: float, y: float) -> tuple[float, float]:
        return (cx + (x - 0.5) * S * m, cy + (y - 0.5) * S * m)

    tri = [P(0.455, 0.385), P(0.635, 0.5), P(0.455, 0.615)]
    draw.polygon(tri, fill=(255, 255, 255, 255))
    draw.line(tri + [tri[0]], fill=(255, 255, 255, 255), width=int(S * 0.05 * m), joint="curve")
    dot_x, dot_y = P(0.775, 0.225)
    dot_r = S * 0.045 * m
    draw.ellipse((dot_x - dot_r, dot_y - dot_r, dot_x + dot_r, dot_y + dot_r), fill=(0xFF, 0xD1, 0x66, 255))

    base = Image.alpha_composite(base, layer)
    return base.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    # App / web assets
    assets = ROOT / "assets"
    assets.mkdir(exist_ok=True)
    icon1024 = make_icon(1024, maskable=False, rounded=True)
    icon1024.save(assets / "app_icon.png")
    maskable1024 = make_icon(1024, maskable=True, rounded=False)

    web = ROOT / "web"
    (web / "icons").mkdir(exist_ok=True)
    make_icon(32, rounded=True).save(web / "favicon.png")
    make_icon(192, rounded=True).save(web / "icons" / "Icon-192.png")
    make_icon(512, rounded=True).save(web / "icons" / "Icon-512.png")
    make_icon(192, maskable=True, rounded=False).save(web / "icons" / "Icon-maskable-192.png")
    make_icon(512, maskable=True, rounded=False).save(web / "icons" / "Icon-maskable-512.png")

    # Android legacy mipmaps (square with rounded corners reads well on all launchers)
    android_res = ROOT / "android" / "app" / "src" / "main" / "res"
    for density, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        target = android_res / f"mipmap-{density}" / "ic_launcher.png"
        if target.parent.exists():
            make_icon(px, maskable=False, rounded=True).save(target)

    # iOS AppIcon set (opaque, no alpha allowed for App Store)
    ios_dir = ROOT / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    contents_path = ios_dir / "Contents.json"
    if contents_path.exists():
        contents = json.loads(contents_path.read_text(encoding="utf-8"))
        for entry in contents.get("images", []):
            filename = entry.get("filename")
            size_text = entry.get("size", "1024x1024")
            scale_text = entry.get("scale", "1x").replace("x", "")
            if not filename:
                continue
            try:
                points = float(size_text.split("x")[0])
                scale = float(scale_text)
            except ValueError:
                continue
            px = int(round(points * scale))
            icon = make_icon(px, maskable=False, rounded=False).convert("RGB")
            icon.save(ios_dir / filename)
    print("Icons generated")


if __name__ == "__main__":
    main()
