"""Draws the badges for our other add-ons in the description's top row, in the shields.io "for-the-badge" style:
the add-on's logo and name on grey, and what it is on a colour.

    python tools/make_badge.py

Pmail's was made before this script. Needs Pillow and Windows' Verdana.
"""
import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
FONTS = pathlib.Path("C:/Windows/Fonts")
HEIGHT, GREY, WHITE = 28, (85, 85, 85), (255, 255, 255)
SPACING = 1  # between letters

# file, name, what it is, colour, logo
BADGES = [
    ("profiteer-services.png", "PROFITEER SERVICES", "CUSTOMER FINDER", (164, 98, 12),
     ROOT.parent / "wow-profiteerservices-addon" / "media" / "logo.png"),
]


def width(text, font):
    return sum(round(font.getlength(c)) + SPACING for c in text) - SPACING


def write(draw, x, text, font):
    for c in text:
        draw.text((x, HEIGHT / 2 + 0.5), c, font=font, fill=WHITE, anchor="lm")
        x += round(font.getlength(c)) + SPACING


def badge(name, kind, colour, logo):
    bold = ImageFont.truetype(str(FONTS / "verdanab.ttf"), 10)
    left = round(9 + 16 + 6 + width(name, bold) + 11)
    image = Image.new("RGBA", (round(left + 12 + width(kind, bold) + 12), HEIGHT), colour + (255,))
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, left - 1, HEIGHT), fill=GREY)
    icon = Image.open(logo).convert("RGBA").resize((16, 16), Image.LANCZOS)
    image.paste(icon, (9, 6), icon)
    write(draw, 31, name, bold)
    write(draw, left + 12, kind, bold)
    return image


for file, name, kind, colour, logo in BADGES:
    image = badge(name, kind, colour, logo)
    image.save(ROOT / "media" / "badges" / file, optimize=True)
    print(file, image.size)
