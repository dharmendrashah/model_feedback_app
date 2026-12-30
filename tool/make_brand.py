"""Draw the Elitale mark (a white E on a teal disc) as the app icon, the adaptive icon layer and the splash logo.

Run from the mobile folder with Pillow: python tool/make_brand.py
"""
from PIL import Image, ImageDraw, ImageFont

TEAL = (47, 98, 99)       # #2F6263, the disc in the Elitale logo
DEEP = (31, 70, 71)       # #1F4647, the dark panels of the Elitale documents
FONT = "assets/fonts/DMSans.ttf"
OUT = "assets/brand"


def letter(draw, centre, size, fill):
    f = ImageFont.truetype(FONT, size)
    try:
        f.set_variation_by_axes([14, 800])  # optical size, weight
    except Exception:  # noqa: BLE001
        pass
    draw.text(centre, "E", font=f, fill=fill, anchor="mm")


def disc(size, colour, ratio=1.0, bg=None):
    s = size * 4
    im = Image.new("RGBA", (s, s), bg or (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    r = s * ratio / 2
    d.ellipse([s / 2 - r, s / 2 - r, s / 2 + r, s / 2 + r], fill=colour)
    letter(d, (s / 2, s / 2 + s * 0.012), int(s * ratio * 0.56), (255, 255, 255, 255))
    return im.resize((size, size), Image.LANCZOS)


# iOS icon: a full square, no transparency (the OS rounds it)
icon = Image.new("RGB", (1024, 1024), DEEP)
icon.paste(disc(1024, TEAL, 0.62), (0, 0), disc(1024, TEAL, 0.62))
icon.save(f"{OUT}/icon.png")
# Android adaptive: the foreground keeps the mark inside the 66 percent safe zone, the background is flat
disc(1024, TEAL, 0.46).save(f"{OUT}/icon_foreground.png")
Image.new("RGB", (1024, 1024), DEEP).save(f"{OUT}/icon_background.png")
# splash: the mark on a transparent square
disc(768, TEAL, 0.9).save(f"{OUT}/splash.png")
disc(512, TEAL, 1.0).save(f"{OUT}/mark.png")
