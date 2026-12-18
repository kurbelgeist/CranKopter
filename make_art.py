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

PW, PH = 17, 26


def person(pose):
    # 17x26: a big round head, a solid torso, thick limbs; a black rim keeps
    # them readable on sand, rock and sea alike
    f = 1.15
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

def shade(img, test, level):
    """Lay an ordered dither of white over the black body pixels where test(x, y)."""
    B4 = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b_, a = px[x, y]
            if a and r == 0 and test(x, y) and B4[y % 4][x % 4] < level:
                px[x, y] = (255, 255, 255, 255)
    return img


def gunboat():
    # a pirate gunboat, facing right: a raked hull with a white band and
    # portholes, a wheelhouse, a raked funnel, a twin-barrel turret forward,
    # and a black flag at the stern
    s = Sprite(60, 28)
    hull = [(1, 15), (58, 12), (52, 26), (7, 26)]
    s.poly("ink", hull)
    s.poly("cut", [(4, 17), (54.5, 14.3), (50.5, 24), (8.6, 24)])
    s.poly("ink", [(5, 18.2), (54, 15.6), (53.2, 17.4), (5.4, 20)])          # the white band
    for x in (14, 22, 30, 38):
        s.ellipse("ink", x, 20.6, x + 2.6, 23.2)                              # portholes
    # the wheelhouse, with a roof that overhangs
    s.rect("ink", 18, 6, 34, 15)
    s.rect("cut", 20, 8.2, 32, 13.4)
    for x in (21.2, 25.2, 29.2):
        s.rect("ink", x, 9.2, x + 2, 12.2)
    s.poly("ink", [(16, 5), (36, 5), (35, 7.2), (17, 7.2)])
    # the funnel, raked aft, with a black band
    s.poly("ink", [(23, 5), (28, 5), (26, 0.5), (20, 0.5)])
    s.poly("cut", [(22.3, 2.4), (26.6, 2.4), (26.2, 3.4), (21.8, 3.4)])
    # the turret and its twin barrels, up and forward
    s.ellipse("ink", 38, 8, 48, 15)
    s.rect("ink", 37, 12, 49, 15)
    s.ellipse("cut", 41.5, 9.4, 44.5, 12)
    s.line("ink", [(45, 10), (54.5, 3)], 1.8)
    s.line("ink", [(46.5, 11.5), (56, 4.6)], 1.8)
    # the stern mast and its black flag with a skull
    s.line("ink", [(7, 16), (7, 1.5)], 1.4)
    s.poly("ink", [(7.6, 1.5), (16, 1.5), (16, 8), (7.6, 8)])
    s.poly("cut", [(8.8, 2.6), (14.8, 2.6), (14.8, 6.9), (8.8, 6.9)])
    s.ellipse("ink", 10.4, 3.2, 13.2, 5.6)
    s.rect("ink", 11, 5.4, 12.6, 6.4)
    # the bow wave
    s.line("ink", [(52, 26.5), (57, 23)], 1.2)
    img = s.image()
    # shade the lower hull: a dark mass that still reads as a hull
    return shade(img, lambda x, y: y >= 23 and 8 < x < 52, 4)


def gyro(prop):
    # a pirate autogyro, facing right: a white teardrop fuselage, an open
    # cockpit with a goggled pilot, a pusher prop, a skull on the fin
    s = Sprite(50, 30)
    s.rect("ink", 24, 2, 27, 11)                                # rotor mast
    s.ellipse("ink", 21.5, 0, 29.5, 4)                          # the hub
    s.poly("ink", [(12, 13), (22, 9), (34, 9), (42, 12.5), (45, 17), (41, 21.5), (24, 23), (12, 20)])
    # the open cockpit: a black well, the pilot's head and goggles in it
    s.poly("cut", [(27, 10.4), (38.6, 10.6), (40.6, 14.2), (27, 14.2)])
    s.ellipse("ink", 29.6, 6.6, 36, 13)
    s.rect("cut", 31, 8.4, 36.4, 10.2)
    s.ellipse("ink", 33.4, 8.6, 35.4, 10)
    # the scarf streaming back over the fuselage
    s.line("cut", [(29.6, 12.6), (25, 11.6), (21, 13.2), (17, 12)], 1.5)
    # a black stripe, and the windscreen
    s.poly("cut", [(14, 17), (42.6, 17), (42, 18.6), (14.4, 18.6)])
    s.line("ink", [(39.6, 10.2), (42.2, 6.6)], 1.4)
    s.line("ink", [(44, 17.6), (49.5, 17.6)], 1.6)              # the nose gun
    # the tail boom and a white fin with a black skull
    s.line("ink", [(13, 16), (4, 14)], 2.2)
    s.poly("ink", [(0.5, 5.5), (7, 6), (8.2, 15), (5, 20), (0.5, 19.5)])
    s.ellipse("cut", 1.8, 9, 5.8, 13)
    s.rect("cut", 2.6, 12.4, 5, 14.6)
    s.ellipse("ink", 2.6, 10.2, 3.8, 11.4)
    s.ellipse("ink", 3.9, 10.2, 5.1, 11.4)
    # the pusher prop, spinning
    if prop:
        s.line("ink", [(10.4, 8.5), (10.4, 23.5)], 1.4)
    else:
        s.line("ink", [(8, 10.5), (12.8, 21.5)], 1.4)
    s.ellipse("ink", 9, 14, 12.4, 17.4)
    # wheels
    s.line("ink", [(22, 22), (19.5, 26)], 1.4)
    s.line("ink", [(33, 22), (35.5, 26)], 1.4)
    s.outline_ellipse(16.5, 24, 22, 29.5, 1.4)
    s.outline_ellipse(33, 24, 38.5, 29.5, 1.4)
    return s.image()


ZW, ZH = 112, 46


def zeppelin():
    # the pirates' airship, facing left: a ribbed hull shaded underneath, a
    # skull on its flank, cross fins, a gondola with windows and an engine
    s = Sprite(ZW, ZH)
    s.poly("ink", [(84, 15), (108, 2), (110, 11), (96, 19)])
    s.poly("ink", [(84, 25), (108, 38), (110, 29), (96, 21)])
    s.poly("cut", [(88, 15.5), (106.5, 5), (107.5, 10.5), (96, 17.5)])
    s.poly("cut", [(88, 24.5), (106.5, 35), (107.5, 29.5), (96, 22.5)])
    s.line("ink", [(92, 13), (108, 6.5)], 1)
    s.line("ink", [(92, 27), (108, 33.5)], 1)
    s.ellipse("ink", 2, 3, 102, 36)
    s.ellipse("cut", 4.6, 5.6, 99.4, 33.4)
    # ribs
    for x in (18, 32, 46, 60, 74, 87):
        k = abs(x - 52) / 50
        h = 14 * (1 - k * k) ** 0.5
        s.line("ink", [(x, 19.5 - h), (x, 19.5 + h)], 0.9)
    # a highlight along the top
    s.line("ink", [(20, 9), (40, 6.8), (64, 6.8), (82, 9)], 1.6)
    # the skull and crossbones on the flank
    s.ellipse("cut", 36, 11, 60, 29)
    s.line("ink", [(39.5, 26.5), (56.5, 13)], 1.8)
    s.line("ink", [(39.5, 13), (56.5, 26.5)], 1.8)
    s.ellipse("cut", 42, 11.5, 54, 23)
    s.rect("cut", 44, 19, 52, 25)
    s.ellipse("ink", 43, 12.5, 53, 22)
    s.rect("ink", 45, 20, 51, 24)
    s.ellipse("cut", 44.6, 15, 47.6, 18.2)
    s.ellipse("cut", 48.4, 15, 51.4, 18.2)
    s.rect("cut", 47.4, 21, 48.6, 24)
    # gondola and engine
    s.line("ink", [(34, 34), (36, 38)], 1.4)
    s.line("ink", [(62, 34), (60, 38)], 1.4)
    s.poly("ink", [(30, 37), (66, 37), (63, 44.5), (34, 44.5)])
    s.poly("cut", [(32.5, 38.6), (63.6, 38.6), (61.6, 43), (35.2, 43)])
    for x in (36, 42, 48, 54):
        s.rect("ink", x, 39.6, x + 3.4, 41.8)
    s.ellipse("ink", 66, 37.5, 74, 42.5)
    s.line("ink", [(75.5, 35), (75.5, 45)], 1.4)
    img = s.image()
    # shade the hull's belly
    cx, cy, rx, ry = 52, 19.5, 47, 14
    return shade(img, lambda x, y: ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 < 1 and y > 25, 5)


def zeppelin_panels():
    """A mask of the hull (where main.lua flashes it when hit)."""
    s = Sprite(ZW, ZH)
    s.ellipse("ink", 6, 7, 98, 32)
    return s.image()


def mine():
    s = Sprite(18, 18)
    for a in range(0, 360, 45):
        r = math.radians(a + 22.5)
        x1, y1 = 9 + math.cos(r) * 7.6, 9 + math.sin(r) * 7.6
        s.line("ink", [(9 + math.cos(r) * 4.5, 9 + math.sin(r) * 4.5), (x1, y1)], 1.6)
        s.ellipse("ink", x1 - 1.3, y1 - 1.3, x1 + 1.3, y1 + 1.3)
    s.ellipse("ink", 3.2, 3.2, 14.8, 14.8)
    s.ellipse("cut", 5.2, 5.2, 12.8, 12.8)
    s.line("ink", [(6.6, 9), (7.6, 6.8), (9.6, 6)], 1.3)      # a glint
    img = s.image()
    return shade(img, lambda x, y: x + y > 19 and (x - 9) ** 2 + (y - 9) ** 2 < 15, 6)


def shore_gun():
    # a cannon on a wheeled carriage behind a sandbag wall, aimed up and back
    # toward home
    s = Sprite(30, 20)
    s.line("ink", [(17, 10), (4, 2)], 4.2)                    # the barrel
    s.line("cut", [(15, 9), (6, 3.4)], 1.4)
    for t in (0.3, 0.6):
        x, y = 17 - 13 * t, 10 - 8 * t
        s.line("ink", [(x - 1.2, y + 2.4), (x + 1.2, y - 1.6)], 1.4)   # bands
    s.outline_ellipse(13, 6, 23, 16, 1.6)                     # the wheel
    for a in range(0, 180, 45):
        r = math.radians(a)
        s.line("ink", [(18 - math.cos(r) * 4, 11 - math.sin(r) * 4), (18 + math.cos(r) * 4, 11 + math.sin(r) * 4)], 1)
    # sandbags, two rows
    for x in (1, 8.5, 16, 23):
        s.outline_ellipse(x, 15, x + 7.5, 20, 1.2)
    for x in (4.5, 20):
        s.outline_ellipse(x, 11.4, x + 7.5, 16.4, 1.2)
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
    # a table whose size changed leaves its old file behind, and pdc would
    # ship both under one name: clear them first
    for f in os.listdir(IMG):
        if "-table-" in f:
            os.remove(os.path.join(IMG, f))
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
