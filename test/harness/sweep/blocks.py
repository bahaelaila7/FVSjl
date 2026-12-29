#!/usr/bin/env python3
"""blocks.py: the keyword blocks of the test fixtures, for the generator of the final sweep (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/blocks.py            writes blocks.json beside this file and prints what it holds

The examples of the keyword guide (docs/guide/keywords) are added for the keywords that no fixture has. test/unit/test_keyword_docs.jl checks them.

A block is what a fixture's keyword file holds besides the stand itself: the cards that live FVS is known to accept. It is stored with the variants whose fixtures have it,
the first year of its stand (its dates are moved to the inventory year of the new stand) and its keywords.
"""
import collections, glob, json, os, random, re

HERE = os.path.dirname(os.path.abspath(__file__)); FIX = os.path.abspath(HERE + "/../../fixtures")
VARIANTS = "ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws".split()
# cards of the stand and of the run, with the number of lines that follow them; the generator writes its own
FRAME = dict(STDIDENT=1, NOAUTOES=0, DESIGN=0, STDINFO=0, SITECODE=0, INVYEAR=0, NUMCYCLE=0, ECHOSUM=0, TREEDATA=0, STANDCN=1, REWIND=0, TREEFMT=2)
END_OF_STAND = {"PROCESS", "STOP"}
# cards that name another file, stop the reader, or belong to landscape runs: these have cases of their own
FILES = {"OPEN", "CLOSE", "ADDFILE", "DSNIN", "DSNESTAB", "SQLIN", "READCORD", "READCORH", "READCORR", "REUSCORD", "REUSCORH", "REUSCORR", "ENDFILE", "FVSSTAND", "CLIMDATA", "LANDSCAP", "BMPPIN", "PPE", "ADDTREES", "CHEAPO", "DEBUG"}
SKIP_DIRS = {"tiered", "tiered_ti10", "ppe", "wwpb_ppin", "debug", "cmdline", "api", "canonical", "fia"}


def word(line):
    m = re.match(r"([A-Za-z][A-Za-z0-9_]*)", line)
    return m[1].upper() if m else ""


def variant_of(path):
    for t in re.split(r"[/_.\-]", path.lower()):
        if t[:2] in VARIANTS and (len(t) == 2 or re.fullmatch(r"[a-z]{2}t?\d*", t)):
            return t[:2].upper()


def stands(lines):
    out = []
    for l in lines:
        if word(l) == "STOP": break
        if word(l) == "PROCESS": yield out; out = []
        else: out.append(l)


def block(lines):
    out, i, year = [], 0, None
    while i < len(lines):
        k = word(lines[i])
        if k in FRAME and lines[i][:1].isalpha():
            if k == "INVYEAR":
                try: year = int(float(lines[i][10:20]))
                except ValueError: pass
            i += 1 + FRAME[k]
        else:
            out.append(lines[i].rstrip()); i += 1
    while out and not out[-1]: out.pop()
    return out, year


def strip_databases(b):
    """Without the DATABASE blocks: the generator says which tables are written."""
    out, inside = [], False
    for l in b:
        if word(l) == "DATABASE": inside = True
        if not inside: out.append(l)
        if inside and word(l) == "END": inside = False
    return out


OPENER = dict(ESTAB="ESTAB", COVER="COVER", CLIMATE="CLIMATE", DFB="DFB", MPB="MPB", DFTM="DFTM", FMIN="FMIN", RDIN="RDIN", MISTOE="MISTOE", BMIN="BMIN", ORGANON="ORGANON", BRUST="BRUST",
              WSBW="WSBW", ECON="ECON")                                      # lists of fvs_keywords.txt that are blocks closed by END


def names():
    out = {}
    for l in open(FIX + "/fvs_keywords.txt"):
        if l.strip() and l[0] != "#": a, _, r = l.partition(":"); out[a.strip()] = r.split()
    return out


def wrap(b, lists):
    """A guide example that shows only a keyword of a block, with the block around it."""
    k = word(b[0])
    if any(k[:8] == x.upper()[:8] for x in lists["main"]): return b
    for a, o in OPENER.items():
        if any(k[:8] == x.upper()[:8] for x in lists[a]): return [o] + b + ([] if word(b[-1]) == "END" else ["END"])
    return b


def library():
    lib, lists = {}, names()
    for f in sorted(glob.glob(FIX + "/**/*.key", recursive=True)):
        rel = os.path.relpath(f, FIX); d = rel.split("/")[0]
        if d in SKIP_DIRS: continue
        with open(f, errors="replace") as h: lines = h.read().replace("\r", "").split("\n")
        for s in stands(lines):
            b, year = block(s); b = strip_databases(b); ks = [word(l) for l in b if word(l)]
            if not ks or len(b) > 60 or any(k[:8] in {x[:8] for x in FILES} for k in ks): continue
            e = lib.setdefault("\n".join(b), dict(variants=set(), year=year, source=rel, keywords=sorted(set(ks))))
            v = variant_of(rel)
            if v: e["variants"].add(v)
    have = {k[:8] for e in lib.values() for k in e["keywords"]}
    for f in sorted(glob.glob(os.path.abspath(FIX + "/../../docs/guide/keywords") + "/*.md")):
        if os.path.basename(f) == "landscape.md": continue
        for m in re.finditer(r"^```text\n(.*?)^```", open(f).read(), re.M | re.S):
            b, _ = block(m[1].split("\n")); b = strip_databases(b); ks = [word(l) for l in b if word(l)]
            if not ks or any(k[:8] in {x[:8] for x in FILES} for k in ks) or all(k[:8] in have for k in ks): continue
            b = wrap(b, lists); ks = [word(l) for l in b if word(l)]
            lib.setdefault("\n".join(b), dict(variants=set(), year=None, source="guide:" + os.path.basename(f), keywords=sorted(set(ks))))
    have = {k[:8] for e in lib.values() for k in e["keywords"]}
    rnd = random.Random(4)                                                   # keywords of the blocks that are still missing: without fields, and with small numbers
    for a, o in OPENER.items():
        for k in lists[a]:
            k = k.upper()
            if k == "END" or k[:8] in {x[:8] for x in FILES} or k in ("COMMENT", "NODEBUG", "WEATHER", "OBSCHED", "CANKDATA") or k[:8] in have: continue
            for n in range(3):
                f = "".join(f"{rnd.choice([0, 1, 1, 2, 3, 5, 10, 0.5, 0.1]):10.1f}" for _ in range(rnd.randint(1, 4))) if n else ""
                lib["\n".join([o, f"{k:<10}{f}".rstrip(), "END"])] = dict(variants=set(), year=None, source="made", keywords=[o, k, "END"])
    return [dict(cards=t, variants=sorted(e["variants"]), year=e["year"], source=e["source"], keywords=e["keywords"]) for t, e in lib.items()]


if __name__ == "__main__":
    lib = library()
    with open(HERE + "/blocks.json", "w") as h: json.dump(lib, h, indent=0)
    n = collections.Counter(v for b in lib for v in b["variants"] or ["?"]); kw = collections.Counter(k for b in lib for k in b["keywords"])
    print(len(lib), "blocks;", len(kw), "different first words;", "by variant:", dict(sorted(n.items())))
    got = {k[:8] for k in kw}
    for a, r in names().items():
        miss = [k for k in r if k.upper()[:8] not in got]
        print(f"  {a}: {len(r) - len(miss)} of {len(r)}; not in a block: {' '.join(miss)[:300]}")
