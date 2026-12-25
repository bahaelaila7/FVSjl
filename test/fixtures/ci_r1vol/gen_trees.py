#!/usr/bin/env python3
"""Write allsp.tre: a synthetic CI tree list (TREEFMT of allsp.key.in) with every CI species (19) at DBH 3-31 in,
one top-killed (damage 96) and one broken-top (97) record each, and two standing-dead (history 8) records each.
    python3 gen_trees.py allsp.tre
or woodbig.tre (TREEFMT of woodbig.key.in): a small conifer stand plus western juniper (WJ, 14) and curl-leaf mountain
mahogany (MC, 15) at DBH 3-4 and 92-112 — ci/regent.f:177-182 XMIN/XMAX 90/99 hand them to ci/htgf.f CASE(14)/(15)
(blended 90-99, alone from 99): MC heights 6-25 ft span FINDAG's search, the HTMAX=20 cap and the H >= 20 branch.
    python3 gen_trees.py woodbig.tre woodbig"""
import math, sys
if len(sys.argv) > 2 and sys.argv[2] == "woodbig":
    T = [(1, "DF", 8.0, 48, 6), (1, "DF", 14.0, 70, 5), (2, "DF", 20.0, 88, 5), (2, "PP", 16.0, 75, 4), (3, "LP", 9.0, 55, 4),
         (3, "GF", 12.0, 60, 6), (1, "WJ", 3.0, 9, 5), (2, "WJ", 92.0, 30, 4), (3, "WJ", 96.5, 34, 7), (1, "WJ", 105.0, 38, 6),
         (2, "MC", 4.0, 8, 6), (3, "MC", 93.0, 15, 6), (1, "MC", 101.0, 12, 3), (2, "MC", 108.0, 25, 5), (3, "MC", 99.5, 19, 8),
         (1, "MC", 112.0, 6, 9)]   # (plot, species, DBH, HT, crown code)
    open(sys.argv[1], "w").write("".join(f"{pl:4d}{k:4d}{5:6.0f}1{sp:<3s}{d:5.1f}   {h:4.0f}       {icr:1d}\n"
                                         for k, (pl, sp, d, h, icr) in enumerate(T, 1)))
    sys.exit(0)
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
