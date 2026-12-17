"""Generates every SmartClothes app icon from one geometric "S" design.

Run from the repository root:  python3 tool/icon/make_app_icon.py
Needs Pillow. Writes iOS, Android (legacy, adaptive, monochrome,
notification) and website icons. Shapes are drawn 4x larger and scaled
down, so edges are smooth.
"""
from pathlib import Path

from PIL import Image, ImageDraw

OLIVE = (0x55, 0x6B, 0x2F, 255)
OLIVE_D = (0x2C, 0x37, 0x17, 255)
CREAM = (0xF6, 0xF1, 0xE4, 255)
GOLD = (0xD8, 0xC3, 0x8E, 255)
WHITE = (255, 255, 255, 255)
SS = 4  # supersampling

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "android/app/src/main/res"
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def glyph(draw, size, scale, cx, cy, top, bottom, dot):
    """The "S": two half-discs with tabs and a dot, designed on a 1024 grid
    around (512, 512); [scale] shrinks it, (cx, cy) is its centre."""
    k = size / 1024 * scale

    def p(x, y):
        return (cx * size / 1024 + (x - 512) * k, cy * size / 1024 + (y - 512) * k)

    def box(x0, y0, x1, y1):
        a, b = p(x0, y0), p(x1, y1)
        return (a[0], a[1], b[0], b[1])

    r = 230
    draw.pieslice(box(512 - r, 340 - r, 512 + r, 340 + r), 90, 270, fill=top)
    draw.rectangle(box(512, 110, 662, 230), fill=top)
    draw.pieslice(box(512 - r, 684 - r, 512 + r, 684 + r), 270, 450, fill=bottom)
    draw.rectangle(box(362, 794, 512, 914), fill=bottom)
    if dot is not None:
        draw.ellipse(box(470, 470, 554, 554), fill=dot)


def render(px, background, scale, colors, radius=0.0, mode="RGBA"):
    big = px * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if background is not None:
        if radius:
            d.rounded_rectangle((0, 0, big - 1, big - 1), radius=big * radius, fill=background)
        else:
            d.rectangle((0, 0, big, big), fill=background)
    glyph(d, big, scale, 512, 512, *colors)
    img = img.resize((px, px), Image.LANCZOS)
    return img.convert(mode) if mode != "RGBA" else img


def save(img, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)
    print(path.relative_to(ROOT), img.size, img.mode)


def main():
    colors = (OLIVE, OLIVE_D, GOLD)
    white = (WHITE, WHITE, None)

    # iOS: one 1024 px marketing icon, no alpha (App Store rule).
    save(render(1024, CREAM, 1.0, colors, mode="RGB"),
         ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png")

    for name, f in DENSITIES.items():
        # Legacy launcher icon (Android 7 and older): rounded square.
        save(render(round(48 * f), CREAM, 0.86, colors, radius=0.2),
             RES / f"mipmap-{name}/ic_launcher.png")
        # Adaptive icon layers, 108 dp; the glyph stays in the 66 dp safe zone.
        save(render(round(108 * f), None, 0.66, colors),
             RES / f"mipmap-{name}/ic_launcher_foreground.png")
        save(render(round(108 * f), None, 0.66, white),
             RES / f"mipmap-{name}/ic_launcher_monochrome.png")
        # Notification small icon: white silhouette on transparent, 24 dp.
        save(render(round(24 * f), None, 0.92, white),
             RES / f"drawable-{name}/ic_stat_smartclothes.png")

    # Website (privacy / support pages).
    save(render(512, CREAM, 1.0, colors, radius=0.2), ROOT / "site/icon.png")
    save(render(180, CREAM, 1.0, colors, mode="RGB"), ROOT / "site/apple-touch-icon.png")


if __name__ == "__main__":
    main()
