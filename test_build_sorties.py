#!/usr/bin/env python3
"""The sortie compiler's rejections.  python3 test_build_sorties.py"""
import build_sorties as B

GOOD = """name: t
boats: 1
gyro: 20
zeppelin: 0
island 430 170 4
island 790 180 6
mine 610 120
"""
passes = fails = 0


def check(cond, msg):
    global passes, fails
    if cond:
        passes += 1
    else:
        fails += 1
        print("FAIL:", msg)


def rejects(text, why, ladder=None):
    try:
        s = B.validate(B.parse(text, "x.txt"))
        if ladder is not None:
            B.validate_ladder([B.validate(B.parse(ladder, "a.txt")), s])
    except B.SortieError:
        check(True, why)
        return
    check(False, "accepted: " + why)


check(B.validate(B.parse(GOOD, "g.txt"))["total"] == 10, "a good sortie compiles")
rejects(GOOD.replace("island 430 170 4", "island 430 110 4"), "an island too narrow to land beside its stockade")
rejects(GOOD.replace("island 790 180 6", "island 600 180 6"), "islands with too little sea between them")
rejects(GOOD.replace("island 790 180 6", "island 790 180 3"), "a sortie that fits in one trip")
rejects(GOOD.replace("mine 610 120", "mine 450 120"), "a mine over an island")
rejects(GOOD.replace("mine 610 120", "mine 610 40"), "a mine too high")
rejects(GOOD + "mine 650 120\n", "two mines on top of each other")
rejects(GOOD.replace("island 430 170 4", "island 200 170 4"), "an island in home waters")
rejects(GOOD.replace("boats: 1", "boats: 4"), "more gunboats than sea runs")
rejects(GOOD.replace("gyro: 20", "gyro: 4"), "autogyros too often")
rejects(GOOD.replace("island 430 170 4", "island 430 170 9"), "more castaways than seats on one island")
rejects(GOOD + "pirate 3\n", "an unknown line")
rejects(GOOD.replace("island 790 180 6", "island 790 180 6 cannon"), "an unknown island flag")
rejects(GOOD.replace("gyro: 20", "gyro: 30"), "autogyros less often than the sortie before", ladder=GOOD)
rejects(GOOD.replace("boats: 1", "boats: 0"), "fewer gunboats than the sortie before", ladder=GOOD)
rejects(GOOD.replace("mine 610 120\n", ""), "fewer mines than the sortie before", ladder=GOOD)
rejects(GOOD.replace("gyro: 20", "gyro: 0"), "autogyros switched off after they started", ladder=GOOD)
ss = B.load_all(B.os.path.join(B.HERE, "sorties"))
check(len(ss) == 8, "the shipped ladder compiles (8 sorties)")
print(f"{passes} passed, {fails} failed")
raise SystemExit(1 if fails else 0)
