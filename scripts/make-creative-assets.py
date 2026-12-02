"""Makes the App Store "Header" and "Search Results" creative assets.

Usage: python scripts/make-creative-assets.py <raw screenshots dir> <out dir>

Specs (App Store Connect, creative assets, iOS 27+):
  Header          21:9, 3840 x 1646 PNG, art safe area 1646 x 661 at (1097, 493)
  Search results   3:2, 3840 x 2560 PNG, art safe area 2168 x 1030 at (836, 765)
Key art (icon, name, phrase) stays inside the safe area; the savings curve,
beans and phones outside it are background that may be cropped. No alpha.
Needs Pillow.
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICON = os.path.join(ROOT, "BeanCounter/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png")
NAVY_TOP = (4, 34, 64)
NAVY_BOTTOM = (9, 58, 102)
GOLD = (245, 192, 51)
CREMA = (222, 150, 74)
CASH = (88, 178, 133)
WHITE = (255, 255, 255)

FONTS = [
    "/System/Library/Fonts/SFNS.ttf",
    "C:/Windows/Fonts/seguisb.ttf",
    "C:/Windows/Fonts/segoeuib.ttf",
    "C:/Windows/Fonts/arialbd.ttf",
]


def font(size):
    for p in FONTS:
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def background(w, h):
    img = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / (h - 1)
        d.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(NAVY_TOP, NAVY_BOTTOM)))
    return img


def beans(img, count, seed, avoid):
    """Faint coffee beans scattered outside the safe area."""
    rnd = random.Random(seed)
    w, h = img.size
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    ax, ay, aw, ah = avoid
    placed = 0
    while placed < count:
        x, y = rnd.randint(0, w), rnd.randint(0, h)
        if ax - 140 < x < ax + aw + 140 and ay - 140 < y < ay + ah + 140:
            continue
        s = rnd.randint(70, 150)
        bean = Image.new("RGBA", (s * 2, s * 2), (0, 0, 0, 0))
        bd = ImageDraw.Draw(bean)
        bd.ellipse([s * 0.45, s * 0.2, s * 1.55, s * 1.8], fill=(*CREMA, 34))
        bd.arc([s * 0.65, s * 0.25, s * 1.35, s * 1.75], 250, 470, fill=(*NAVY_TOP, 150), width=max(6, s // 9))
        bean = bean.rotate(rnd.randint(0, 360), resample=Image.BICUBIC)
        layer.alpha_composite(bean, (x - s, y - s))
        placed += 1
    img.paste(layer, (0, 0), layer)


def curve(img, base_y, amp, seed):
    """A rising savings line with a soft green fill under it, edge to edge."""
    w, h = img.size
    rnd = random.Random(seed)
    pts = []
    v = 0.0
    for i in range(0, 61):
        v += rnd.uniform(0.4, 1.4)
        pts.append(v)
    top = pts[-1]
    xy = [(w * i / 60, base_y - amp * (p / top) ** 1.1) for i, p in enumerate(pts)]
    fill = Image.new("RGBA", img.size, (0, 0, 0, 0))
    fd = ImageDraw.Draw(fill)
    fd.polygon(xy + [(w, h), (0, h)], fill=(*CASH, 38))
    fill = fill.filter(ImageFilter.GaussianBlur(2))
    img.paste(fill, (0, 0), fill)
    line = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(line)
    ld.line(xy, fill=(*CASH, 210), width=14, joint="curve")
    img.paste(line, (0, 0), line)


def rounded(im, r):
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, *im.size], r, fill=255)
    out = Image.new("RGBA", im.size)
    out.paste(im, (0, 0), mask)
    return out


def phone(img, shot_path, center_x, top, height, angle):
    if not os.path.exists(shot_path):
        return
    s = Image.open(shot_path).convert("RGB")
    w = int(s.width * height / s.height)
    s = rounded(s.resize((w, height), Image.LANCZOS), int(w * 0.13))
    frame = Image.new("RGBA", (w + 36, height + 36), (0, 0, 0, 0))
    ImageDraw.Draw(frame).rounded_rectangle([0, 0, w + 35, height + 35], int(w * 0.15), fill=(20, 20, 22, 255))
    frame.alpha_composite(s, (18, 18))
    frame = frame.rotate(angle, resample=Image.BICUBIC, expand=True)
    shadow = Image.new("RGBA", frame.size, (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 120), (0, 0), frame.split()[3])
    shadow = shadow.filter(ImageFilter.GaussianBlur(40))
    x = center_x - frame.width // 2
    img.paste(shadow, (x + 30, top + 50), shadow)
    img.paste(frame, (x, top), frame)


def lockup(img, box, icon_size, title_size, lines, line_size):
    """App icon, name and phrase, centered in the safe area box."""
    x, y, w, h = box
    icon = rounded(Image.open(ICON).convert("RGB").resize((icon_size, icon_size), Image.LANCZOS), int(icon_size * 0.225))
    d = ImageDraw.Draw(img)
    tf, lf = font(title_size), font(line_size)
    text_w = max([d.textlength("BeanCounter", font=tf)] + [d.textlength(l, font=lf) for l in lines])
    gap = int(icon_size * 0.16)
    total_w = icon_size + gap + text_w
    text_h = title_size * 1.15 + len(lines) * line_size * 1.2
    left = x + (w - total_w) / 2
    img.paste(icon, (int(left), int(y + (h - icon_size) / 2)), icon)
    ty = y + (h - text_h) / 2
    d.text((left + icon_size + gap, ty), "BeanCounter", font=tf, fill=WHITE)
    ty += title_size * 1.15
    for l in lines:
        d.text((left + icon_size + gap, ty), l, font=lf, fill=GOLD)
        ty += line_size * 1.2
    assert total_w <= w and text_h <= h, "lockup overflows the safe area"


def main():
    shots, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)

    # Header: one clear idea, centered.
    w, h, safe = 3840, 1646, (1097, 493, 1646, 661)
    img = background(w, h)
    beans(img, 26, 3, safe)
    curve(img, h * 0.98, h * 0.55, 7)
    lockup(img, safe, 400, 150, ["Watch your machine", "pay for itself"], 96)
    img.save(os.path.join(out, "header-3840x1646.png"), "PNG")

    # Search results: the same lockup, with the app on either side.
    w, h, safe = 3840, 2560, (836, 765, 2168, 1030)
    img = background(w, h)
    beans(img, 34, 5, safe)
    curve(img, h * 0.99, h * 0.45, 11)
    phone(img, os.path.join(shots, "1-payoff.png"), 290, 260, 2000, 6)
    phone(img, os.path.join(shots, "2-dial-in.png"), w - 290, 260, 2000, -6)
    lockup(img, safe, 520, 190, ["Watch your machine", "pay for itself"], 120)
    img.save(os.path.join(out, "search-3840x2560.png"), "PNG")
    print("wrote", sorted(os.listdir(out)))


if __name__ == "__main__":
    main()
