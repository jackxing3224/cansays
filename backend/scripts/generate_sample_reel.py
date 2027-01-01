"""Generate the bundled 12 second Cansays demo reel used by the local streamer demo.

Usage:
    python scripts/generate_sample_reel.py
Requires Pillow and imageio-ffmpeg (only needed to regenerate the asset; the
encoded sample is committed under demo_assets/sample_reel.mp4).
"""
from __future__ import annotations

import math
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "demo_assets"
FRAMES_DIR = OUT_DIR / "_frames"
W, H = 1280, 720
FPS = 12
DURATION = 12.0
TOTAL_FRAMES = int(FPS * DURATION)


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    for candidate in (
        f"C:/Windows/Fonts/{name}",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ):
        if Path(candidate).exists():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


F_TITLE = font("segoeuib.ttf", 118)
F_TAG = font("segoeui.ttf", 34)
F_PILL = font("segoeuib.ttf", 23)
F_SMALL = font("segoeui.ttf", 20)
F_MARK = font("segoeuib.ttf", 58)


def lerp_color(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    t = max(0.0, min(1.0, t))
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def ease(t: float) -> float:
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def background(t: float) -> Image.Image:
    sw, sh = 160, 90
    base = Image.new("RGB", (sw, sh))
    px = base.load()
    for y in range(sh):
        for x in range(0, sw, 2):
            v = y / sh
            c1 = lerp_color((9, 13, 34), (30, 27, 75), v)
            c2 = lerp_color((17, 24, 60), (14, 60, 92), 0.5 + 0.5 * math.sin(t * 0.2 + x / sw * 3.14))
            col = lerp_color(c1, c2, 0.35 + 0.35 * (x / sw))
            px[x, y] = col
            px[min(sw - 1, x + 1), y] = col
    base = base.filter(ImageFilter.GaussianBlur(2)).resize((W, H), Image.Resampling.BICUBIC)
    overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)

    def blob(cx: float, cy: float, radius: float, color: tuple[int, int, int], alpha: int) -> None:
        draw.ellipse((cx - radius, cy - radius * 0.86, cx + radius, cy + radius * 0.86), fill=(*color, alpha))

    blob(220 + 80 * math.sin(t * 0.9), 170 + 50 * math.cos(t * 0.7), 270, (79, 70, 229), 160)
    blob(1070 + 70 * math.cos(t * 0.8 + 1), 520 + 60 * math.sin(t * 0.6), 310, (6, 182, 212), 125)
    blob(960 + 90 * math.sin(t * 0.5 + 2), 100 + 40 * math.cos(t * 0.9), 210, (236, 72, 153), 95)
    overlay = overlay.filter(ImageFilter.GaussianBlur(115))
    image = Image.alpha_composite(base.convert("RGBA"), overlay)

    # Fine grain / grid + vignette for a premium editorial feel.
    vignette = Image.new("L", (W, H), 0)
    vd = ImageDraw.Draw(vignette)
    vd.ellipse((-260, -200, W + 260, H + 220), fill=255)
    vignette = vignette.filter(ImageFilter.GaussianBlur(160))
    dark = Image.new("RGBA", (W, H), (4, 6, 20, 200))
    image = Image.composite(image, dark, vignette)
    lines = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lines)
    step = 64
    offset = int((t * 14) % step)
    for x in range(-step + offset, W + step, step):
        ld.line([(x, 0), (x, H)], fill=(255, 255, 255, 9), width=1)
    for y in range(-step + offset, H + step, step):
        ld.line([(0, y), (W, y)], fill=(255, 255, 255, 7), width=1)
    return Image.alpha_composite(image, lines)


def rounded_gradient(size: tuple[int, int], top_left, bottom_right, radius: int) -> Image.Image:
    w, h = size
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    grad = Image.new("RGBA", (w, h))
    gp = grad.load()
    for y in range(h):
        for x in range(w):
            c = lerp_color(top_left, bottom_right, (x / w + y / h) / 2)
            gp[x, y] = (*c, 255)
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radius=radius, fill=255)
    img.paste(grad, (0, 0), mask)
    return img


LOGO = rounded_gradient((110, 110), (99, 102, 241), (6, 182, 212), 30)


def draw_centered(draw: ImageDraw.ImageDraw, text: str, fnt, y: float, fill, spacing: int = 0) -> None:
    if spacing:
        widths = [draw.textlength(ch, font=fnt) for ch in text]
        total = sum(widths) + spacing * (len(text) - 1)
        x = (W - total) / 2
        for ch, cw in zip(text, widths):
            draw.text((x, y), ch, font=fnt, fill=fill)
            x += cw + spacing
    else:
        width = draw.textlength(text, font=fnt)
        draw.text(((W - width) / 2, y), text, font=fnt, fill=fill)


def render_frame(index: int) -> Image.Image:
    t = index / FPS
    image = background(t)
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    # Card frame
    draw.rounded_rectangle((64, 54, W - 64, H - 54), radius=34, outline=(255, 255, 255, 34), width=2)
    draw.ellipse((100, 90, 112, 102), fill=(52, 211, 153, 235))
    draw.text((124, 84), "CANSAYS  /  OPEN MEDIA REEL", font=F_SMALL, fill=(226, 232, 255, 190))
    draw.text((W - 178, 84), "2026", font=F_SMALL, fill=(226, 232, 255, 150))

    intro = ease((t - 0.2) / 1.0)
    outro = 1.0 - 0.35 * ease((t - (DURATION - 1.6)) / 1.4)
    pulse = 1.0 + 0.025 * math.sin(t * 2.4)

    # Logo mark with glow
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.rounded_rectangle((W / 2 - 60, 186, W / 2 + 60, 306), radius=34, fill=(99, 102, 241, 150))
    glow = glow.filter(ImageFilter.GaussianBlur(26))
    image = Image.alpha_composite(image, glow)

    logo_size = int(110 * pulse)
    logo = LOGO.resize((logo_size, logo_size), Image.Resampling.LANCZOS)
    lx, ly = (W - logo_size) // 2, 186 + (110 - logo_size) // 2
    layer.alpha_composite(logo, (lx, ly))
    draw = ImageDraw.Draw(layer)
    # Play triangle inside logo
    cx, cy = W / 2 + 5, 241
    draw.polygon([(cx - 16, cy - 24), (cx - 16, cy + 24), (cx + 26, cy)], fill=(255, 255, 255, 245))

    # Title with soft fade + upward slide
    title_alpha = int(255 * intro * outro)
    title_y = 330 - 24 * (1 - intro)
    draw_centered(draw, "Cansays", F_TITLE, title_y, (255, 255, 255, title_alpha), spacing=2)
    tag_alpha = int(235 * ease((t - 0.9) / 1.0) * outro)
    draw_centered(draw, "FIND IT.  STREAM IT.", F_TAG, 486, (165, 243, 252, tag_alpha), spacing=8)

    # Feature pills appearing one after another
    labels = ["SEARCH MAGNETS", "STREAM VIDEO", "ANY DEVICE"]
    pill_widths = [236, 226, 210]
    gap = 22
    total_w = sum(pill_widths) + gap * (len(pill_widths) - 1)
    x = (W - total_w) / 2
    for i, (label, pw) in enumerate(zip(labels, pill_widths)):
        appear = ease((t - 1.8 - i * 0.45) / 0.8)
        a = int(appear * 240 * outro)
        y = 570 + (1 - appear) * 16
        draw.rounded_rectangle((x, y, x + pw, y + 52), radius=26, fill=(255, 255, 255, int(26 * appear * outro)), outline=(255, 255, 255, int(70 * appear * outro)), width=1)
        tw = draw.textlength(label, font=F_PILL)
        draw.text((x + (pw - tw) / 2, y + 13), label, font=F_PILL, fill=(238, 242, 255, a))
        x += pw + gap

    # Animated progress line
    progress = min(1.0, t / DURATION)
    bar_x0, bar_x1, bar_y = 112, W - 112, H - 82
    draw.rounded_rectangle((bar_x0, bar_y, bar_x1, bar_y + 4), radius=2, fill=(255, 255, 255, 36))
    draw.rounded_rectangle((bar_x0, bar_y, bar_x0 + (bar_x1 - bar_x0) * progress, bar_y + 4), radius=2, fill=(103, 232, 249, 230))
    draw.ellipse((bar_x0 + (bar_x1 - bar_x0) * progress - 6, bar_y - 4, bar_x0 + (bar_x1 - bar_x0) * progress + 6, bar_y + 8), fill=(255, 255, 255, 245))

    return Image.alpha_composite(image, layer).convert("RGB")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if FRAMES_DIR.exists():
        shutil.rmtree(FRAMES_DIR)
    FRAMES_DIR.mkdir(parents=True)
    for i in range(TOTAL_FRAMES):
        render_frame(i).save(FRAMES_DIR / f"frame_{i:04d}.png", optimize=False)
        if i % 24 == 0:
            print(f"rendered {i}/{TOTAL_FRAMES}", flush=True)
    import imageio_ffmpeg

    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    output = OUT_DIR / "sample_reel.mp4"
    cmd = [
        ffmpeg, "-y", "-hide_banner", "-loglevel", "error",
        "-framerate", str(FPS), "-i", str(FRAMES_DIR / "frame_%04d.png"),
        "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=44100",
        "-c:v", "libx264", "-preset", "slow", "-crf", "25", "-pix_fmt", "yuv420p",
        "-profile:v", "high", "-level", "4.0",
        "-c:a", "aac", "-b:a", "64k", "-shortest",
        "-movflags", "+faststart", str(output),
    ]
    subprocess.run(cmd, check=True)
    shutil.rmtree(FRAMES_DIR, ignore_errors=True)
    print(f"wrote {output} ({output.stat().st_size / 1024:.0f} KB)")


if __name__ == "__main__":
    sys.exit(main())
