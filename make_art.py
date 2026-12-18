#!/usr/bin/env python3
"""In-game sprites, title and launcher art for CranKopter.

    python3 make_art.py            -> source/images/*-table-W-H.png, source/images/title.png,
                                      source/launcher/{card,icon,launchImage}.png,
                                      source/sprites.lua (sizes for main.lua and the snap tool)

Sprites are line art drawn at 4x and reduced to 1-bit with a hard threshold,
white ink with an opaque black fill inside, transparent elsewhere, so they
read on the dark night field. The title comes from codex's woodcut concept
(../art/title-concept.png) when it exists.
"""
import math
import os
from PIL import Image, ImageDraw, ImageFont, ImageOps

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "source")
IMG = os.path.join(SRC, "images")
ART = os.path.join(HERE, "..", "art")
FONT = "/System/Library/Fonts/Supplemental/Futura.ttc"
SS = 4  # supersampling


class Sprite:
    """Two layers at SS scale: ink (white strokes/masses) and body (opaque black fill)."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.ink = Image.new("L", (w * SS, h * SS), 0)
        self.body = Image.new("L", (w * SS, h * SS), 0)
        self.di = ImageDraw.Draw(self.ink)
        self.db = ImageDraw.Draw(self.body)

    def S(self, pts):
        return [(x * SS, y * SS) for x, y in pts]

    def fill(self, kind, *a, **k):
        """Fill a shape: kind 'ink' = white, 'body' = black (opaque), 'cut' = erase ink to black."""
        if kind == "ink":
            getattr(self.di, a[0])(*a[1:], fill=255, **k)
            getattr(self.db, a[0])(*a[1:], fill=255, **k)
        elif kind == "body":
            getattr(self.db, a[0])(*a[1:], fill=255, **k)
        elif kind == "cut":
            getattr(self.di, a[0])(*a[1:], fill=0, **k)
            getattr(self.db, a[0])(*a[1:], fill=255, **k)

    # shapes in 1x units
    def ellipse(self, kind, x0, y0, x1, y1):
        self.fill(kind, "ellipse", (x0 * SS, y0 * SS, x1 * SS, y1 * SS))

    def rect(self, kind, x0, y0, x1, y1):
        self.fill(kind, "rectangle", (x0 * SS, y0 * SS, x1 * SS - 1, y1 * SS - 1))

    def poly(self, kind, pts):
        self.fill(kind, "polygon", self.S(pts))

    def line(self, kind, pts, w):
        col = 255 if kind == "ink" else 0
        self.di.line(self.S(pts), fill=col, width=int(w * SS), joint="curve")
        self.db.line(self.S(pts), fill=255, width=int(w * SS), joint="curve")
        for x, y in pts:
            r = w * SS / 2
            self.di.ellipse((x * SS - r, y * SS - r, x * SS + r, y * SS + r), fill=col)
            self.db.ellipse((x * SS - r, y * SS - r, x * SS + r, y * SS + r), fill=255)

    def outline_ellipse(self, x0, y0, x1, y1, w=2):
        self.ellipse("ink", x0, y0, x1, y1)
        self.ellipse("cut", x0 + w, y0 + w, x1 - w, y1 - w)

    def image(self, angle=0, pivot=None, rim=False):
        ink, body = self.ink, self.body
        if angle:
            c = (pivot[0] * SS, pivot[1] * SS) if pivot else None
            ink = ink.rotate(-angle, resample=Image.BICUBIC, center=c)
            body = body.rotate(-angle, resample=Image.BICUBIC, center=c)
        ink = ink.resize((self.w, self.h), Image.LANCZOS).point(lambda v: 255 if v >= 120 else 0)
        body = body.resize((self.w, self.h), Image.LANCZOS).point(lambda v: 255 if v >= 110 else 0)
        if rim:
            from PIL import ImageFilter
            body = ink.filter(ImageFilter.MaxFilter(3))
        out = Image.new("RGBA", (self.w, self.h), (0, 0, 0, 0))
        px, pi, pb = out.load(), ink.load(), body.load()
        for y in range(self.h):
            for x in range(self.w):
                if pi[x, y]:
                    px[x, y] = (255, 255, 255, 255)
                elif pb[x, y]:
                    px[x, y] = (0, 0, 0, 255)
        return out


def table(name, frames):
    w, h = frames[0].size
    out = Image.new("RGBA", (w * len(frames), h), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        out.paste(f, (i * w, 0))
    out.save(os.path.join(IMG, f"{name}-table-{w}-{h}.png"))
    return w, h


# ------------------------------------------------------------------ the copter

CW, CH = 56, 32


def copter_side():
    s = Sprite(CW, CH)
    # tail boom, tapering, and the fin with its little rotor
    s.poly("ink", [(26, 12), (26, 19), (8, 16), (4, 15), (4, 12), (8, 12.5)])
    s.poly("ink", [(3, 4), (8, 11), (8, 16), (2, 16)])
    s.outline_ellipse(0, 7, 9, 16, 1.6)
    s.rect("ink", 4, 11, 5.5, 12.5)
    # the cabin: a white body with a big glass bubble in front
    s.ellipse("ink", 20, 7, 48, 27)
    s.poly("cut", [(36, 9.5), (45.5, 13), (47, 18), (36, 18)])
    s.ellipse("cut", 34, 9.5, 46.5, 22)
    s.rect("cut", 34, 18, 40, 21)
    s.line("ink", [(38, 11.5), (42.5, 13.5)], 1.6)   # a glint on the glass
    # the rescue cross on the body
    s.rect("cut", 26.5, 12, 29.5, 21)
    s.rect("cut", 23.5, 15, 32.5, 18)
    # the mast
    s.rect("ink", 31, 3, 34, 8)
    s.rect("ink", 27, 2, 38, 4)
    # the skids
    s.line("ink", [(27, 26), (25, 29.5)], 2)
    s.line("ink", [(41, 26), (43, 29.5)], 2)
    s.line("ink", [(19, 30), (47, 30), (51, 27.5)], 2.2)
    # the searchlight under the nose
    s.ellipse("ink", 43, 22, 48, 26.5)
    return s


def copter_front():
    s = Sprite(CW, CH)
    s.ellipse("ink", 15, 6, 41, 28)
    s.ellipse("cut", 18, 9, 38, 22)
    s.line("ink", [(22, 12), (25, 10.5)], 1.6)
    s.rect("ink", 26, 2, 30, 8)
    s.rect("ink", 18, 2, 38, 4)
    s.line("ink", [(20, 25), (14, 30)], 2)
    s.line("ink", [(36, 25), (42, 30)], 2)
    s.line("ink", [(9, 30), (19, 30)], 2.2)
    s.line("ink", [(37, 30), (47, 30)], 2.2)
    s.ellipse("ink", 25, 23, 31, 28.5)
    return s


def copter_frames():
    side = copter_side()
    frames = [side.image(a, pivot=(34, 18)) for a in (-14, -7, 0, 7, 14)]
    frames.append(copter_front().image())
    return frames


# ------------------------------------------------------------------ castaways

PW, PH = 20, 30


def person(pose):
    # 20x30: a big round head, a solid torso, thick limbs; a black rim keeps
    # them readable on sand, rock and sea alike
    f = 1.33
    s = Sprite(PW, PH)

    def L(pts, w):
        s.line("ink", [(x * f + 0.5, y * f + 0.5) for x, y in pts], w * f)
    s.ellipse("ink", 4.2 * f, 0.6 * f, 10.8 * f, 7.2 * f)                 # head
    if pose == "lost":
        s.rect("cut", 5.6 * f, 3.4 * f, 9.6 * f, 4.6 * f)
    s.poly("ink", [(5 * f, 7.6 * f), (10 * f, 7.6 * f), (10.4 * f, 14.6 * f), (4.6 * f, 14.6 * f)])  # torso
    if pose == "stand":
        L([(5.6, 9), (3.2, 14)], 2.1)
        L([(9.4, 9), (11.8, 14)], 2.1)
        L([(6.4, 14), (5, 21)], 2.4)
        L([(8.6, 14), (10, 21)], 2.4)
    elif pose in ("walk1", "walk2"):
        k = 1 if pose == "walk1" else -1
        L([(7.5, 9), (7.5 + 4 * k, 13.5)], 2.1)
        L([(7.5, 9), (7.5 - 4 * k, 13.5)], 2.1)
        L([(7.5, 14), (7.5 + 4 * k, 21)], 2.4)
        L([(7.5, 14), (7.5 - 3 * k, 21)], 2.4)
    elif pose in ("wave1", "wave2"):
        k = 1 if pose == "wave1" else -1
        L([(5.6, 9), (3 + k, 3), (2 + 2 * k, 0.6)], 2.1)
        L([(9.4, 9), (12 + k, 3), (13 + 2 * k - 1, 0.6)], 2.1)
        L([(6.4, 14), (5, 21)], 2.4)
        L([(8.6, 14), (10, 21)], 2.4)
    return s.image(rim=True)


# ------------------------------------------------------------------ the enemy

def gunboat():
    s = Sprite(52, 22)
    s.poly("ink", [(1, 12), (51, 12), (46, 21), (6, 21)])
    s.poly("cut", [(8, 15), (44, 15), (43, 17), (9, 17)])
    for x in range(11, 42, 6):
        s.ellipse("ink", x, 15.2, x + 2, 16.8)
    s.rect("ink", 16, 5, 30, 12)
    s.rect("cut", 18, 7, 21, 10)
    s.rect("cut", 23, 7, 26, 10)
    s.rect("ink", 21, 1, 23, 5)                 # funnel
    s.ellipse("ink", 33, 7, 41, 13)            # turret
    s.line("ink", [(37, 9), (46, 2)], 2.6)     # the flak gun, up and forward
    s.line("ink", [(10, 12), (10, 3)], 1.4)    # mast
    s.poly("ink", [(10, 3), (16, 4.5), (10, 6.5)])
    return s.image()


def gyro(prop):
    s = Sprite(44, 26)
    s.rect("ink", 20.5, 3, 23.5, 11)            # rotor mast
    s.poly("ink", [(9, 13), (24, 10), (34, 12), (37, 16), (32, 20), (12, 19)])
    s.ellipse("cut", 26, 11.5, 33, 16.5)        # cockpit
    s.ellipse("ink", 28, 11, 32, 14.5)          # the pilot's head
    s.line("ink", [(9, 15), (2, 13)], 2)        # tail
    s.poly("ink", [(1, 8), (5, 13), (4, 18), (0, 17)])
    # pusher prop behind the cabin, spinning
    if prop:
        s.line("ink", [(7, 9), (8, 20)], 1.8)
    else:
        s.line("ink", [(6, 13), (10, 15)], 1.8)
    s.line("ink", [(20, 19), (18, 24)], 1.6)
    s.line("ink", [(28, 19), (30, 24)], 1.6)
    s.ellipse("ink", 15.5, 22, 20.5, 26)
    s.ellipse("ink", 27.5, 22, 32.5, 26)
    return s.image()


def zeppelin():
    s = Sprite(104, 42)
    # fins at the back (right; the airship faces left)
    s.poly("ink", [(80, 14), (102, 2), (103, 10), (92, 18)])
    s.poly("ink", [(80, 24), (102, 36), (103, 28), (92, 20)])
    s.ellipse("ink", 2, 3, 96, 33)
    s.ellipse("cut", 4.5, 5.5, 93.5, 30.5)
    # the gondola and its struts
    s.line("ink", [(36, 31), (38, 35)], 1.6)
    s.line("ink", [(58, 31), (56, 35)], 1.6)
    s.rect("ink", 32, 34, 62, 41)
    for x in (36, 42, 48, 54):
        s.rect("cut", x, 36, x + 3, 39)
    return s.image()


def zeppelin_panels():
    """A mask of the hull's inside (where main.lua lays its grey)."""
    s = Sprite(104, 42)
    s.ellipse("ink", 6, 7, 92, 29)
    return s.image()


def mine():
    s = Sprite(16, 16)
    for a in range(0, 360, 45):
        r = math.radians(a)
        s.line("ink", [(8 + math.cos(r) * 4, 8 + math.sin(r) * 4), (8 + math.cos(r) * 7.2, 8 + math.sin(r) * 7.2)], 1.8)
    s.ellipse("ink", 3, 3, 13, 13)
    s.ellipse("cut", 5.6, 5.6, 10.4, 10.4)
    s.ellipse("ink", 6.8, 6.8, 9.2, 9.2)
    return s.image()


def shore_gun():
    s = Sprite(26, 16)
    s.ellipse("ink", 1, 8, 25, 20)              # sandbag mound
    for x in (4, 10, 16):
        s.line("cut", [(x, 11), (x + 5, 11)], 1)
    s.ellipse("ink", 8, 4, 18, 12)
    s.line("ink", [(13, 8), (5, 0.5)], 2.6)     # the barrel, up and back toward home
    return s.image()


# ------------------------------------------------------------------ scenery

def stockade(broken):
    s = Sprite(44, 40)
    posts = range(2, 42, 5)
    for i, x in enumerate(posts):
        top = 12 + (i * 7) % 4
        if broken:
            top = [34, 31, 36, 33, 35, 30, 34, 32][i % 8]
            s.poly("ink", [(x, 40), (x, top + 2), (x + 2, top), (x + 4, top + 3), (x + 4, 40)])
        else:
            s.poly("ink", [(x, 40), (x, top + 3), (x + 2, top), (x + 4, top + 3), (x + 4, 40)])
    if not broken:
        s.rect("cut", 1, 22, 43, 23.6)          # the cross rails
        s.rect("cut", 1, 32, 43, 33.6)
        s.rect("cut", 16, 26, 28, 40)           # the barred gate
        s.rect("ink", 18, 26, 19.6, 40)
        s.rect("ink", 21.2, 26, 22.8, 40)
        s.rect("ink", 24.4, 26, 26, 40)
        # the pirates' flag
        s.rect("ink", 21, 0, 22.6, 13)
        s.poly("ink", [(22.6, 0.5), (36, 1.5), (33, 4.5), (36, 7.5), (22.6, 7.5)])
        s.line("cut", [(26, 2), (31, 6)], 1.2)
        s.line("cut", [(31, 2), (26, 6)], 1.2)
    return s.image()


def palm(k):
    s = Sprite(34, 46)
    # a leaning trunk in segments
    pts = [(16 + k * 2, 46), (16 + k * 3, 36), (17 + k * 5, 26), (19 + k * 7, 16), (21 + k * 8, 10)]
    for a, b in zip(pts, pts[1:]):
        s.line("ink", [a, b], 3.2)
    for a, b in zip(pts[1:], pts[2:]):
        s.line("cut", [(a[0] - 1.5, a[1] - 0.5), (a[0] + 1.5, a[1] - 0.5)], 0.8)
    cx, cy = pts[-1]
    for ang, ln in ((-170, 15), (-140, 13), (-35, 15), (-5, 14), (-100, 9), (160, 10)):
        r = math.radians(ang)
        mid = (cx + math.cos(r) * ln * 0.55, cy + math.sin(r) * ln * 0.55 - 3)
        end = (cx + math.cos(r) * ln, cy + math.sin(r) * ln + 4)
        s.line("ink", [(cx, cy), mid, end], 2.6)
    return s.image()


# ------------------------------------------------------------------ title + launcher

def one_bit(im, thr=128):
    return im.convert("L").point(lambda v: 255 if v > thr else 0).convert("1")


def lettering(d, text, x, y, size):
    f = ImageFont.truetype(FONT, size, index=4)   # Futura Condensed ExtraBold
    d.text((x, y), text, font=f, fill=255, stroke_width=3, stroke_fill=0)
    return d.textbbox((x, y), text, font=f)


def title():
    path = os.path.join(ART, "title-concept.png")
    if os.path.exists(path):
        c = Image.open(path).convert("L")
        c = ImageOps.fit(c, (400, 240), Image.LANCZOS)
        im = one_bit(c, 110).convert("L")
    else:
        im = Image.new("L", (400, 240), 0)
    d = ImageDraw.Draw(im)
    lettering(d, "CranKopter", 12, 14, 46)
    f = ImageFont.truetype(FONT, 15, index=4)
    d.text((16, 70), "NIGHT RESCUE ON THE LEVER", font=f, fill=255, stroke_width=2, stroke_fill=0)
    im = im.convert("1")
    im.save(os.path.join(IMG, "title.png"))
    return im


def launcher(t):
    L = os.path.join(SRC, "launcher")
    os.makedirs(L, exist_ok=True)
    t.save(os.path.join(L, "launchImage.png"))
    path = os.path.join(ART, "title-concept.png")
    if os.path.exists(path):
        c = Image.open(path).convert("L")
        c = ImageOps.fit(c, (350, 155), Image.LANCZOS, centering=(0.8, 0.6))
        card = one_bit(c, 110).convert("L")
    else:
        card = Image.new("L", (350, 155), 0)
    d = ImageDraw.Draw(card)
    lettering(d, "CranKopter", 8, 8, 42)
    card.convert("1").save(os.path.join(L, "card.png"))
    # icon 32x32: the copter's bubble and rotor
    ic = Image.new("L", (32, 32), 0)
    d = ImageDraw.Draw(ic)
    d.line((2, 5, 30, 5), fill=255, width=2)
    d.rectangle((15, 5, 17, 9), fill=255)
    d.ellipse((7, 9, 27, 26), fill=255)
    d.ellipse((16, 11, 25, 21), fill=0)
    d.line((2, 17, 8, 17), fill=255, width=3)
    d.line((8, 29, 28, 29), fill=255, width=2)
    d.line((12, 25, 11, 29), fill=255, width=2)
    d.line((23, 25, 24, 29), fill=255, width=2)
    one_bit(ic, 128).save(os.path.join(L, "icon.png"))


def main():
    os.makedirs(IMG, exist_ok=True)
    sizes = {}
    sizes["copter"] = table("copter", copter_frames())
    sizes["person"] = table("person", [person(p) for p in ("stand", "walk1", "walk2", "wave1", "wave2")])
    sizes["boat"] = table("boat", [gunboat()])
    sizes["gyro"] = table("gyro", [gyro(True), gyro(False)])
    sizes["zep"] = table("zep", [zeppelin(), zeppelin_panels()])
    sizes["mine"] = table("mine", [mine()])
    sizes["gun"] = table("gun", [shore_gun()])
    sizes["stockade"] = table("stockade", [stockade(False), stockade(True)])
    sizes["palm"] = table("palm", [palm(-1), palm(1)])
    with open(os.path.join(SRC, "sprites.lua"), "w") as f:
        f.write("-- Generated by make_art.py. NEVER EDIT.\nSprites = {\n")
        for k, (w, h) in sorted(sizes.items()):
            f.write(f"\t{k} = {{ w = {w}, h = {h} }},\n")
        f.write("}\n")
    launcher(title())
    # a contact sheet at 3x for looking at
    sheet = Image.new("RGB", (420, 200), (40, 40, 40))
    x, y = 4, 4
    for k in ("copter", "person", "boat", "gyro", "zep", "mine", "gun", "stockade", "palm"):
        w, h = sizes[k]
        im = Image.open(os.path.join(IMG, f"{k}-table-{w}-{h}.png"))
        if x + im.size[0] > 420:
            x, y = 4, y + 50
        sheet.paste(im, (x, y), im)
        x += im.size[0] + 6
    sheet.resize((1260, 600), Image.NEAREST).save(os.path.join(HERE, "..", "art", "sprite-sheet.png"))
    print("wrote sprites, title and launcher")


if __name__ == "__main__":
    main()
