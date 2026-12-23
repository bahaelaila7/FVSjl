#!/usr/bin/env python3
"""Write allsp.tre: a synthetic CI tree list (TREEFMT of allsp.key.in) with every CI species (19) at DBH 3-31 in,
one top-killed (damage 96) and one broken-top (97) record each, and two standing-dead (history 8) records each.
    python3 gen_trees.py allsp.tre"""
import math, sys
SP = "WP WL DF GF WH RC LP ES AF PP WB PY AS WJ MC LM CW OS OH".split()
WOOD = {"WJ", "MC", "PY"}
def rec(tid, plot, prob, ith, sp, dbh, dg, ht, icr, dmg, sev, htg, tht):
    l = [' '] * 80
    def put(c, s):
        for k, ch in enumerate(s): l[c - 1 + k] = ch
    put(1, f"{tid:4d}"); put(24, f"{plot:04d}"); put(31, f"{prob:02d}"); put(33, str(ith)); put(34, f"{sp:<3s}")
    put(37, f"{int(round(dbh*10)):03d}")
    if dg: put(40, f"{int(round(dg*10)):02d}")
    if ht: put(45, f"{int(ht):03d}")
    if icr: put(48, str(icr))
    put(52, f"{dmg:02d}"); put(54, sev)
    put(60, f"{htg:3d}"); put(63, f"{tht:3d}")
    return ''.join(l).rstrip()
out = []; tid = 0
for k, sp in enumerate(SP):
    f = 0.55 if sp in WOOD else 1.0
    for j, d in enumerate([3.0, 6.0, 8.5, 12.0, 17.0, 24.0, 31.0]):
        tid += 1
        h = 4.5 + f * 115 * (1 - math.exp(-0.035 * d))
        out.append(rec(tid, 101 + (tid % 11), 1, 1, sp, d, 1.0, h, 4 + j % 4, 0, "111", 0, 0))
    tid += 1   # top-killed (dead top, 96): full height 70*f, top at 0.7
    h = int(4.5 + f * 115 * (1 - math.exp(-0.035 * 14.0)))
    out.append(rec(tid, 101 + (tid % 11), 1, 1, sp, 14.0, 1.0, h, 5, 96, "222", 0, int(h * 0.7)))
    tid += 1   # broken top (97), board-foot size
    h = int(4.5 + f * 115 * (1 - math.exp(-0.035 * 22.0)))
    out.append(rec(tid, 101 + (tid % 11), 1, 1, sp, 22.0, 1.0, h, 4, 97, "222", 0, int(h * 0.6)))
for sp in SP:
    f = 0.55 if sp in WOOD else 1.0
    for d in (9.0, 19.0):
        tid += 1
        h = int(4.5 + f * 115 * (1 - math.exp(-0.035 * d)))
        out.append(rec(tid, 101 + (tid % 11), 1, 8, sp, d, 0, h, 0, 0, "322", 0, 0))
open(sys.argv[1], "w").write("\n".join(out) + "\n")
