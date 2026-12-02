"""Adds a caption above each raw App Store screenshot.

Usage: python scripts/frame-screenshots.py <raw dir> <out dir>

Raw screenshots come from the "App Store screenshots" workflow (6.9" iPhone,
1320x2868). Output is the same size, ready to upload to App Store Connect.
Needs Pillow.
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 1320, 2868
NAVY = (5, 43, 79)
GOLD = (245, 192, 51)
WHITE = (255, 255, 255)

# Order tells the story; the first three can show in search results.
# Short phrases that add to the screen rather than describe it.
CAPTIONS = {
    "1-payoff": ("Watch your machine", "pay for itself"),
    "2-dial-in": ("Dial in", "every shot"),
    "3-quick-log": ("Log a cup", "in two taps"),
    "4-together": ("Brew together,", "save together"),
    "5-beans": ("Fresh beans,", "never run dry"),
    "6-history": ("Every cup,", "remembered"),
    "7-dark": ("Easy on the eyes", "at 6 a.m."),
}

FONT_CANDIDATES = [
    "/System/Library/Fonts/SFNS.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "C:/Windows/Fonts/seguisb.ttf",
    "C:/Windows/Fonts/segoeuib.ttf",
    "C:/Windows/Fonts/arialbd.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]


def font(size):
    for path in FONT_CANDIDATES:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def rounded(img, radius):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, img.size[0], img.size[1]], radius, fill=255)
    out = Image.new("RGBA", img.size)
    out.paste(img, (0, 0), mask)
    return out


def frame(src, dst, lines):
    canvas = Image.new("RGB", (W, H), NAVY)
    draw = ImageDraw.Draw(canvas)
    big = font(104)
    y = 170
    for i, line in enumerate(lines):
        f = big
        w = draw.textlength(line, font=f)
        draw.text(((W - w) / 2, y), line, font=f, fill=WHITE if i == 0 else GOLD)
        y += 128

    shot = Image.open(src).convert("RGB")
    scale = 0.80
    sw, sh = int(shot.width * scale), int(shot.height * scale)
    shot = rounded(shot.resize((sw, sh), Image.LANCZOS), 90)
    x, top = (W - sw) // 2, 520

    shadow = Image.new("RGBA", (sw + 120, sh + 120), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([60, 60, sw + 60, sh + 60], 90, fill=(0, 0, 0, 140))
    shadow = shadow.filter(ImageFilter.GaussianBlur(30))
    canvas.paste(shadow, (x - 60, top - 40), shadow)
    canvas.paste(shot, (x, top), shot)
    canvas.save(dst, "PNG")


def main():
    raw, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    for name in sorted(os.listdir(raw)):
        stem = os.path.splitext(name)[0]
        if stem in CAPTIONS:
            frame(os.path.join(raw, name), os.path.join(out, name), CAPTIONS[stem])
            print("framed", name)


if __name__ == "__main__":
    main()
