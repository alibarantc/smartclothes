"""Draws simple, original flat garment illustrations for screenshot runs.

Usage: python3 make_garment_images.py <out_dir>
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 480
BG = (241, 237, 228)


def canvas():
    img = Image.new("RGB", (SIZE, SIZE), BG)
    return img, ImageDraw.Draw(img)


def tee(color):
    img, d = canvas()
    d.polygon([(130, 110), (190, 90), (290, 90), (350, 110), (420, 180),
               (370, 220), (340, 195), (340, 400), (140, 400), (140, 195),
               (110, 220), (60, 180)], fill=color)
    d.arc((200, 70, 280, 130), 0, 180, fill=BG, width=14)
    return img


def shirt(color):
    img = tee(color)
    d = ImageDraw.Draw(img)
    d.line((240, 100, 240, 400), fill=(255, 255, 255), width=4)
    for y in range(140, 400, 50):
        d.ellipse((232, y, 248, y + 16), fill=(255, 255, 255))
    return img


def pants(color):
    img, d = canvas()
    d.polygon([(150, 70), (330, 70), (360, 420), (265, 420), (240, 180),
               (215, 420), (120, 420)], fill=color)
    d.rectangle((150, 70, 330, 95), fill=tuple(max(c - 25, 0) for c in color))
    return img


def coat(color):
    img, d = canvas()
    d.polygon([(140, 80), (340, 80), (420, 160), (400, 430), (80, 430),
               (60, 160)], fill=color)
    d.polygon([(200, 80), (240, 200), (280, 80)], fill=BG)
    for y in (230, 290, 350):
        d.ellipse((230, y, 250, y + 20), fill=(60, 50, 40))
    return img


def shoe(color):
    img, d = canvas()
    d.rounded_rectangle((60, 270, 420, 360), radius=40, fill=color)
    d.polygon([(90, 280), (150, 180), (280, 190), (300, 280)], fill=color)
    d.rectangle((60, 340, 420, 370), fill=(250, 250, 250))
    return img


GARMENTS = {
    "tee-white": lambda: tee((250, 250, 248)),
    "tee-black": lambda: tee((45, 45, 48)),
    "shirt-blue": lambda: shirt((150, 180, 215)),
    "sweater-green": lambda: tee((96, 110, 70)),
    "jeans": lambda: pants((60, 90, 140)),
    "chino": lambda: pants((200, 175, 130)),
    "coat": lambda: coat((110, 85, 60)),
    "sneaker": lambda: shoe((235, 235, 235)),
    "boots": lambda: shoe((80, 55, 40)),
}

if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for name, draw in GARMENTS.items():
        draw().save(out / f"{name}.png")
    print(f"{len(GARMENTS)} images in {out}")
