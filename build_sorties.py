#!/usr/bin/env python3
"""Compile sorties/*.txt into source/sorties.lua, rejecting bad sorties.

A sortie file:

    name: Gull Rock
    boats: 1            # gunboats on the water at once
    gyro: 26            # seconds between autogyro passes at the start (0 = none)
    zeppelin: 0         # 1 = a zeppelin comes over in this sortie
    island 430 170 4    # centre x, width, castaways in its stockade [gun] [high]
                        # (high: a rocky island whose sand sits 22 px higher)
    mine 600 118        # a kite mine: x, y (screen y, 70..165)

The home pad sits at x 52..150. Rejected (exit non-zero): a malformed line, an
island too narrow to land beside its stockade, islands closer than a gap the
copter can descend into, a mine over an island or its approach, two mines on top
of each other, a sortie that one trip could finish, fewer sea runs than gunboats,
and any pressure dial that relaxes from one sortie to the next.

    python3 build_sorties.py           # writes source/sorties.lua
    python3 build_sorties.py --show    # also prints each sortie's summary
"""
import glob
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SEATS = 8
STOCKADE = 18          # the stockade's half width
COPTER = 22            # the copter's half width (skids 14 + margin)
FIRST_X = 330          # nothing closer to home than this (island centre)
GAP = 110              # open sea between islands, edge to edge
SEA_RUN = 120          # a gunboat needs this much open sea to patrol
HOME_EDGE = 260        # the sea starts mattering here
TAIL = 260             # sea beyond the last island


class SortieError(Exception):
    pass


def parse(text, name="?"):
    s = {"file": name, "name": name, "boats": 0, "gyro": 0, "zeppelin": 0, "islands": [], "mines": []}
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.split("#")[0].strip()
        if not line:
            continue
        try:
            if ":" in line:
                k, v = [x.strip() for x in line.split(":", 1)]
                if k == "name":
                    s["name"] = v
                elif k in ("boats", "gyro", "zeppelin"):
                    s[k] = int(v)
                else:
                    raise SortieError(f"{name}:{n}: unknown key {k!r}")
                continue
            p = line.split()
            if p[0] == "island" and 4 <= len(p) <= 6:
                flags = p[4:]
                if not set(flags) <= {"gun", "high"} or len(set(flags)) != len(flags):
                    raise SortieError(f"{name}:{n}: island flags are 'gun' and 'high'")
                s["islands"].append({"x": int(p[1]), "w": int(p[2]), "n": int(p[3]), "gun": "gun" in flags, "high": "high" in flags})
            elif p[0] == "mine" and len(p) == 3:
                s["mines"].append({"x": int(p[1]), "y": int(p[2])})
            else:
                raise SortieError(f"{name}:{n}: cannot read {line!r}")
        except ValueError:
            raise SortieError(f"{name}:{n}: bad number in {line!r}")
    return s


def validate(s):
    nm = s["file"]
    isl = s["islands"]
    if not isl:
        raise SortieError(f"{nm}: no islands")
    if s["boats"] < 0 or s["gyro"] < 0 or s["zeppelin"] not in (0, 1):
        raise SortieError(f"{nm}: dial out of range")
    if 0 < s["gyro"] < 8:
        raise SortieError(f"{nm}: autogyros more often than every 8 s")
    prev_right = None
    for i in isl:
        if i["x"] < FIRST_X:
            raise SortieError(f"{nm}: island at {i['x']} is inside the home waters")
        # room to land on either side of the stockade
        side = i["w"] / 2 - STOCKADE - 8
        if side < 2 * COPTER:
            raise SortieError(f"{nm}: island at {i['x']} too narrow to land beside its stockade")
        if i["w"] > 240:
            raise SortieError(f"{nm}: island at {i['x']} wider than a screen allows")
        if not 2 <= i["n"] <= SEATS:
            raise SortieError(f"{nm}: island at {i['x']} holds {i['n']} (2..{SEATS})")
        left = i["x"] - i["w"] / 2
        if prev_right is not None:
            if left <= prev_right:
                raise SortieError(f"{nm}: islands out of order or overlapping at {i['x']}")
            if left - prev_right < GAP:
                raise SortieError(f"{nm}: only {left - prev_right:.0f} px of sea before island {i['x']}")
        prev_right = i["x"] + i["w"] / 2
    width = int(prev_right + TAIL)
    total = sum(i["n"] for i in isl)
    if total <= SEATS:
        raise SortieError(f"{nm}: {total} castaways fit in one trip")
    # sea runs a gunboat can patrol
    edges = [HOME_EDGE] + [v for i in isl for v in (i["x"] - i["w"] / 2, i["x"] + i["w"] / 2)] + [width - 20]
    runs = [(edges[k], edges[k + 1]) for k in range(0, len(edges), 2) if edges[k + 1] - edges[k] >= SEA_RUN]
    if len(runs) < s["boats"]:
        raise SortieError(f"{nm}: {s['boats']} gunboats but {len(runs)} sea runs")
    for m in s["mines"]:
        if not 70 <= m["y"] <= 165:
            raise SortieError(f"{nm}: mine at {m['x']} has height {m['y']} (70..165)")
        if m["x"] < HOME_EDGE or m["x"] > width - 40:
            raise SortieError(f"{nm}: mine at {m['x']} outside the sortie")
        for i in isl:
            if abs(m["x"] - i["x"]) < i["w"] / 2 + 40:
                raise SortieError(f"{nm}: mine at {m['x']} over island {i['x']} or its approach")
    ms = sorted(s["mines"], key=lambda m: m["x"])
    for a, b in zip(ms, ms[1:]):
        if b["x"] - a["x"] < 80:
            raise SortieError(f"{nm}: mines at {a['x']} and {b['x']} too close")
    s["width"] = width
    s["total"] = total
    s["runs"] = [[int(a), int(b)] for a, b in runs]
    s["guns"] = sum(1 for i in isl if i["gun"])
    s["highs"] = sum(1 for i in isl if i["high"])
    return s


def gyro_key(g):
    return 10 ** 6 if g == 0 else g


def validate_ladder(ss):
    for a, b in zip(ss, ss[1:]):
        for k in ("boats", "zeppelin", "total", "guns", "width", "highs"):
            if b[k] < a[k]:
                raise SortieError(f"{b['file']}: {k} relaxes from {a[k]} to {b[k]}")
        if len(b["mines"]) < len(a["mines"]):
            raise SortieError(f"{b['file']}: fewer mines than {a['file']}")
        if gyro_key(b["gyro"]) > gyro_key(a["gyro"]):
            raise SortieError(f"{b['file']}: autogyros come less often than in {a['file']}")


def emit(ss):
    out = ["-- Generated by build_sorties.py from sorties/*.txt. NEVER EDIT.", "Sorties = {"]
    for s in ss:
        isl = ", ".join("{ x = %d, w = %d, n = %d, gun = %s, high = %s }" % (i["x"], i["w"], i["n"], "true" if i["gun"] else "false", "true" if i["high"] else "false") for i in s["islands"])
        mines = ", ".join("{ x = %d, y = %d }" % (m["x"], m["y"]) for m in s["mines"])
        runs = ", ".join("{ %d, %d }" % (a, b) for a, b in s["runs"])
        out.append('\t{ name = %s, boats = %d, gyro = %d, zeppelin = %d, width = %d, total = %d,' % (
            lua_str(s["name"]), s["boats"], s["gyro"], s["zeppelin"], s["width"], s["total"]))
        out.append("\t\tislands = { %s }," % isl)
        out.append("\t\tmines = { %s }," % mines)
        out.append("\t\truns = { %s } }," % runs)
    out.append("}")
    return "\n".join(out) + "\n"


def lua_str(v):
    return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'


def load_all(folder):
    files = sorted(glob.glob(os.path.join(folder, "*.txt")))
    if not files:
        raise SortieError("no sorties")
    ss = [validate(parse(open(f).read(), os.path.basename(f))) for f in files]
    validate_ladder(ss)
    return ss


def main():
    try:
        ss = load_all(os.path.join(HERE, "sorties"))
    except SortieError as e:
        print("REJECTED:", e)
        sys.exit(1)
    with open(os.path.join(HERE, "source", "sorties.lua"), "w") as f:
        f.write(emit(ss))
    if "--show" in sys.argv:
        for s in ss:
            print(f"{s['file']}  {s['name']:<14} islands {len(s['islands'])}  castaways {s['total']:>2}  "
                  f"boats {s['boats']}  gyro {s['gyro']:>2}  mines {len(s['mines'])}  guns {s['guns']}  "
                  f"zeppelin {s['zeppelin']}  high {s['highs']}  width {s['width']}")
    print(f"wrote source/sorties.lua ({len(ss)} sorties)")


if __name__ == "__main__":
    main()
