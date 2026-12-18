#!/usr/bin/env python3
"""Rasterise tools/snap.lua's op lists into 400x240 1-bit frames (and 3x copies)."""
import glob, json, math, os, sys
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMG = os.path.join(HERE, "source", "images")
FONT = os.path.expanduser("~/Developer/PlaydateSDK/Resources/Fonts/Asheville/Asheville Sans 14 Bold/Asheville-Sans-14-Bold")
WHITE, BLACK = 255, 0


def load_font():
    widths, order, tracking = {}, [], 0
    for line in open(FONT + ".fnt", encoding="utf-8"):
        line = line.rstrip("\n")
        if line.startswith("tracking="):
            tracking = int(line.split("=")[1])
        elif "\t" in line and not line.startswith("--"):
            parts = [x for x in line.split("\t") if x != ""]
            if len(parts) != 2:
                continue
            ch, w = parts
            if len(ch) == 2 and ch.isascii():
                break
            ch = " " if ch == "space" else ch
            widths[ch] = int(w)
            order.append(ch)
    tab = glob.glob(FONT + "-table-*.png")[0]
    cw, chh = [int(v) for v in tab[:-4].split("-")[-2:]]
    im = Image.open(tab).convert("RGBA")
    cols = im.size[0] // cw
    glyphs = {}
    for i, c in enumerate(order):
        g = im.crop(((i % cols) * cw, (i // cols) * chh, (i % cols) * cw + cw, (i // cols) * chh + chh))
        a, lum = g.split()[3], g.convert("L")
        glyphs[c] = Image.eval(Image.composite(Image.eval(lum, lambda v: 255 if v < 128 else 0), Image.new("L", g.size, 0), a.point(lambda v: 255 if v > 127 else 0)), lambda v: v)
    return widths, glyphs, tracking


FONTDATA = load_font()
TABLES = {}


def table(name):
    name = name.replace("images/", "")
    if name not in TABLES:
        path = glob.glob(os.path.join(IMG, name + "-table-*.png"))
        if path:
            w, h = [int(v) for v in path[0][:-4].split("-")[-2:]]
            TABLES[name] = (Image.open(path[0]).convert("RGBA"), w, h)
        else:
            TABLES[name] = (Image.open(os.path.join(IMG, name + ".png")).convert("RGBA"), None, None)
    return TABLES[name]


def pat_fill(c, mask, pat, col):
    for yy in range(240):
        for xx in range(400):
            if mask.getpixel((xx, yy)):
                if pat:
                    row = pat[yy % 8]
                    if len(pat) < 16 or (pat[8 + yy % 8] >> (7 - xx % 8)) & 1:
                        c.putpixel((xx, yy), WHITE if (row >> (7 - xx % 8)) & 1 else BLACK)
                else:
                    c.putpixel((xx, yy), col)


def render(ops):
    c = Image.new("L", (400, 240), 0)
    d = ImageDraw.Draw(c)
    col, pat, lw, mode, off = WHITE, None, 1, "copy", (0, 0)
    for op in ops:
        n, a = op[0], op[1:]
        O = lambda x, y: (x + off[0], y + off[1])
        if n == "clear":
            d.rectangle((0, 0, 399, 239), fill=WHITE if a[0] == 1 else BLACK)
        elif n == "setColor":
            col, pat = (WHITE if a[0] == 1 else BLACK), None
        elif n == "setPattern":
            pat = a[0]
        elif n == "setLineWidth":
            lw = a[0]
        elif n == "setImageDrawMode":
            mode = a[0]
        elif n == "setDrawOffset":
            off = (a[0], a[1])
        elif n == "fillRect":
            x, y, w, h = a
            x, y = O(x, y)
            if pat:
                for yy in range(int(y), int(y + h)):
                    row = pat[yy % 8]
                    for xx in range(int(x), int(x + w)):
                        if 0 <= xx < 400 and 0 <= yy < 240:
                            if len(pat) < 16 or (pat[8 + yy % 8] >> (7 - xx % 8)) & 1:
                                c.putpixel((xx, yy), WHITE if (row >> (7 - xx % 8)) & 1 else BLACK)
            elif w > 0 and h > 0:
                d.rectangle((x, y, x + w - 1, y + h - 1), fill=col)
        elif n == "drawRect":
            x, y, w, h = a
            x, y = O(x, y)
            for k in range(lw):
                d.rectangle((x + k, y + k, x + w - 1 - k, y + h - 1 - k), outline=col)
        elif n in ("fillCircleAtPoint", "drawCircleAtPoint"):
            x, y, r = a
            x, y = O(x, y)
            if n[0] == "f":
                m = Image.new("L", (400, 240), 0)
                ImageDraw.Draw(m).ellipse((x - r, y - r, x + r, y + r), fill=255)
                pat_fill(c, m, pat, col)
            else:
                d.ellipse((x - r, y - r, x + r, y + r), outline=col, width=lw)
        elif n == "fillEllipseInRect":
            x, y, w, h = a
            x, y = O(x, y)
            m = Image.new("L", (400, 240), 0)
            ImageDraw.Draw(m).ellipse((x, y, x + w - 1, y + h - 1), fill=255)
            pat_fill(c, m, pat, col)
        elif n == "fillPolygon":
            pts = [O(a[k], a[k + 1]) for k in range(0, len(a), 2)]
            m = Image.new("L", (400, 240), 0)
            ImageDraw.Draw(m).polygon(pts, fill=255)
            pat_fill(c, m, pat, col)
        elif n == "drawEllipseInRect":
            x, y, w, h = a
            x, y = O(x, y)
            d.ellipse((x, y, x + w, y + h), outline=col, width=lw)
        elif n == "fillTriangle":
            pts = [O(a[k], a[k + 1]) for k in (0, 2, 4)]
            if pat:
                m = Image.new("L", (400, 240), 0)
                ImageDraw.Draw(m).polygon(pts, fill=255)
                for yy in range(240):
                    row = pat[yy % 8]
                    for xx in range(400):
                        if m.getpixel((xx, yy)):
                            if len(pat) < 16 or (pat[8 + yy % 8] >> (7 - xx % 8)) & 1:
                                c.putpixel((xx, yy), WHITE if (row >> (7 - xx % 8)) & 1 else BLACK)
            else:
                d.polygon(pts, fill=col)
        elif n == "drawLine":
            x1, y1, x2, y2 = a
            d.line((O(x1, y1), O(x2, y2)), fill=col, width=lw)
        elif n == "drawText":
            s, x, y = a[0], a[1], a[2]
            widths, glyphs, tr = FONTDATA
            for ch in s:
                g = glyphs.get(ch)
                if g is not None:
                    fill = WHITE if mode == "fillWhite" else BLACK
                    c.paste(fill, (int(x), int(y)), g)
                x += widths.get(ch, 8) + tr
        elif n == "img":
            name, idx, x, y, flip, scale = a
            im, w, h = table(name)
            if w:
                cols = im.size[0] // w
                i = idx - 1
                im = im.crop(((i % cols) * w, (i // cols) * h, (i % cols) * w + w, (i // cols) * h + h))
            if scale != 1:
                im = im.resize((int(im.size[0] * scale), int(im.size[1] * scale)), Image.NEAREST)
            if flip:
                im = im.transpose(Image.FLIP_LEFT_RIGHT)
            if mode == "inverted":
                r_, g_, b_, al = im.split()
                inv = Image.eval(r_, lambda v: 255 - v)
                im = Image.merge("RGBA", (inv, inv, inv, al))
            x, y = O(x, y)
            rgba = Image.new("RGBA", (400, 240), (0, 0, 0, 0))
            rgba.paste(im, (int(x), int(y)))
            base = c.convert("RGBA")
            base.alpha_composite(rgba)
            c = base.convert("L")
            d = ImageDraw.Draw(c)
    return c.point(lambda v: 255 if v > 127 else 0)


def main():
    out = sys.argv[1]
    for f in sorted(glob.glob(os.path.join(out, "*.json"))):
        im = render(json.load(open(f)))
        base = f[:-5]
        im.save(base + ".png")
        im.resize((1200, 720), Image.NEAREST).save(base + "_3x.png")
    print("rendered", out)


if __name__ == "__main__":
    main()
