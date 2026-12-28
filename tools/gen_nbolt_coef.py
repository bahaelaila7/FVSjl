#!/usr/bin/env python3
"""gen_nbolt_coef.py <fvs source dir> > data/nbolt_coef.csv

The coefficients B1..B6 of NBOLT (cs|ls|ne|sn/nbolt.f; `sn9` = SN's CSB1..CSB6, used when KODFOR >= 900), one row per species."""
import re, sys


def table(path, name):
    s = open(path, encoding="latin1").read().replace("\r", "")
    s = "\n".join(l for l in s.split("\n") if not re.match(r"[cC*!]", l))
    cols = []
    for i in range(1, 7):
        b = re.search(r"DATA\s+%s%d/(.*?)/" % (name, i), s, re.S).group(1)
        b = re.sub(r"\n {5}\S", "", b).replace(" ", "").replace("\n", "")
        col = []
        for x in b.split(","):
            n, _, y = x.rpartition("*")
            col += [y] * int(n or 1)
        cols.append(col)
    return list(zip(*cols))


print("table,sp,b1,b2,b3,b4,b5,b6")
for tab, d, name in (("cs", "cs", "B"), ("ls", "ls", "B"), ("ne", "ne", "B"), ("sn", "sn", "B"), ("sn9", "sn", "CSB")):
    for k, row in enumerate(table(f"{sys.argv[1]}/{d}/nbolt.f", name), 1):
        print(",".join([tab, str(k), *row]))
