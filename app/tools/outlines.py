#!/usr/bin/env python3
"""Makes app/www/map.json: outlines of states, counties and provinces for the map of stands, and names of counties and forest types.

    python3 -I app/tools/outlines.py cb_2021_us_county_5m.zip ne_50m_admin_1_states_provinces.zip FIADB.db app/www/map.json

Sources, all in the public domain:
  https://www2.census.gov/geo/tiger/GENZ2021/shp/cb_2021_us_county_5m.zip   (US Census Bureau, cartographic boundary files; 2021 still has the counties of Connecticut)
  https://naciscdn.org/naturalearth/50m/cultural/ne_50m_admin_1_states_provinces.zip   (Natural Earth, for Canada)
  tables COUNTY and REF_FOREST_TYPE of the FIA database (USDA Forest Service)
Coordinates are thousandths of a degree: first point, then steps. A border is stored once, so neighbours fit together after they are simplified.
"""
import json, math, sqlite3, struct, sys, zipfile
from collections import defaultdict

def shapes(path):
    z = zipfile.ZipFile(path); name = next(n for n in z.namelist() if n.endswith(".shp"))[:-4]; b = z.read(name + ".shp"); d = z.read(name + ".dbf")
    n, head, size = struct.unpack("<IHH", d[4:12]); fields = []; p = 32
    while d[p] != 13: fields.append((d[p:p + 11].split(b"\0")[0].decode(), d[p + 16])); p += 32
    p = 100
    for i in range(n):
        o = head + i * size + 1; rec = {}
        for k, l in fields: rec[k] = d[o:o + l].decode("utf-8", "replace").strip(" \0"); o += l
        length, = struct.unpack(">I", b[p + 4:p + 8]); q = p + 8; rings = []
        if struct.unpack("<I", b[q:q + 4])[0] == 5:
            parts, points = struct.unpack("<II", b[q + 36:q + 44]); at = list(struct.unpack(f"<{parts}I", b[q + 44:q + 44 + 4 * parts])) + [points]; o = q + 44 + 4 * parts
            c = struct.unpack(f"<{2 * points}d", b[o:o + 16 * points]); rings = [[(round(x * 1e4), round(y * 1e4)) for x, y in zip(c[2 * a:2 * e:2], c[2 * a + 1:2 * e:2])] for a, e in zip(at, at[1:])]
        yield rec, rings; p = q + 2 * length

def area(r): return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(r, r[1:] + r[:1])) / 2
def middle(r):
    a = area(r) or 1; x0, y0 = r[0]; s = [(p[0] - x0, p[1] - y0) for p in r]; x = y = 0
    for p, q in zip(s, s[1:] + s[:1]): c = p[0] * q[1] - q[0] * p[1]; x += (p[0] + q[0]) * c; y += (p[1] + q[1]) * c
    return round((x / (6 * a) + x0) / 10), round((y / (6 * a) + y0) / 10)
def simpler(line, tol):
    keep = {0, len(line) - 1}; todo = [(0, len(line) - 1)]; k = math.cos(math.radians(line[0][1] / 1e4)) ** 2
    if line[0] == line[-1] and len(line) > 3: m = max(range(len(line)), key=lambda i: (line[i][0] - line[0][0]) ** 2 * k + (line[i][1] - line[0][1]) ** 2); keep.add(m); todo = [(0, m), (m, len(line) - 1)]
    while todo:
        a, b = todo.pop(); (x0, y0), (x1, y1) = line[a], line[b]; dx, dy = x1 - x0, y1 - y0; l = dx * dx * k + dy * dy; far = -1; best = tol * tol
        for i in range(a + 1, b):
            x, y = line[i][0] - x0, line[i][1] - y0; t = max(0, min(1, (x * dx * k + y * dy) / l)) if l else 0; e = (x - t * dx) ** 2 * k + (y - t * dy) ** 2
            if e > best: best, far = e, i
        if far > 0: keep.add(far); todo += [(a, far), (far, b)]
    return [line[i] for i in sorted(keep)]

def outlines(areas, tol, least):
    """areas: (group, rings). Gives closed outer lines, borders between groups, borders within groups."""
    owner = defaultdict(list)
    for g, (group, rings) in enumerate(areas):
        for r in rings:
            for a, b in zip(r, r[1:]):
                if a != b: owner[(min(a, b), max(a, b))].append(g)
    kind = {e: 0 if len(o) == 1 else 1 if areas[o[0]][0] != areas[o[1]][0] else 2 for e, o in owner.items()}; near = defaultdict(list)
    for (a, b), k in kind.items(): near[a].append((b, k)); near[b].append((a, k))
    knot = {p for p, n in near.items() if len(n) != 2 or n[0][1] != n[1][1]}; used = set(); arcs = ([], [], [])
    def walk(a, b, k):
        line = [a, b]; used.add((min(a, b), max(a, b)))
        while line[-1] not in knot and line[-1] != line[0]:
            q = next(n for n, _ in near[line[-1]] if n != line[-2]); used.add((min(line[-1], q), max(line[-1], q))); line.append(q)
        arcs[k].append(simpler(line, tol))
    for start in (knot, list(near)):
        for a in start:
            for b, k in near[a]:
                if (min(a, b), max(a, b)) not in used: walk(a, b, k)
    ends = defaultdict(list); rings = []
    for i, l in enumerate(arcs[0]): ends[l[0]].append(i); ends[l[-1]].append(i)
    done = set()
    for i, l in enumerate(arcs[0]):
        if i in done: continue
        done.add(i); r = list(l)
        while r[-1] != r[0]:
            j = next((j for j in ends[r[-1]] if j not in done), None)
            if j is None: break
            done.add(j); m = arcs[0][j]; r += (m if m[0] == r[-1] else m[::-1])[1:]
        if len(r) > 3 and abs(area(r[:-1])) > least: rings.append(r)
    return rings, arcs[1], arcs[2]
def steps(line):
    q = [(round(x / 10), round(y / 10)) for x, y in line]; q = [p for i, p in enumerate(q) if i == 0 or p != q[i - 1]]
    return [q[0][0], q[0][1]] + [v for a, b in zip(q, q[1:]) for v in (b[0] - a[0], b[1] - a[1])] if len(q) > 1 else None

if __name__ == "__main__":
    census, earth, fiadb, out = sys.argv[1:]; us = list(shapes(census)); ca = [(r, s) for r, s in shapes(earth) if r["iso_a2"] == "CA"]
    land, state, county = outlines([(r["STATEFP"], s) for r, s in us], 60, 40_000); l2, s2, _ = outlines([(r["name"], s) for r, s in ca], 120, 1_000_000); pack = lambda ls: [x for x in map(steps, ls) if x]
    largest = lambda s: max(s, key=lambda r: abs(area(r[:-1])))[:-1]; states = {}
    for r, s in us:
        code = int(r["STATEFP"]); big = largest(s); m = middle(big); w = abs(area(big)); states.setdefault(code, [r["STATE_NAME"], 0, 0, 0]); v = states[code]; v[1] += m[0] * w; v[2] += m[1] * w; v[3] += w
    db = sqlite3.connect(f"file:{fiadb}?mode=ro", uri=True); counties = [[int(r["STATEFP"]), int(r["COUNTYFP"]), r["NAMELSAD"], *middle(largest(s))] for r, s in us]; have = {(c[0], c[1]) for c in counties}
    counties += [[s, c, n] for s, c, n in db.execute("SELECT DISTINCT STATECD, COUNTYCD, COUNTYNM FROM COUNTY") if (s, c) not in have]
    types = [[int(v), m] for v, m in db.execute("SELECT VALUE, MEANING FROM REF_FOREST_TYPE ORDER BY VALUE") if m]
    data = {"source": "US Census Bureau, cartographic boundary files 2021; Natural Earth; FIADB (USDA Forest Service). Public domain. Made by app/tools/outlines.py", "land": pack(land + l2), "states": pack(state + s2), "counties": pack(county),
            "state": [[c, v[0], round(v[1] / v[3]), round(v[2] / v[3])] for c, v in sorted(states.items())] + [[0, r["name"], *middle(largest(s))] for r, s in ca], "county": sorted(counties, key=lambda c: c[:2]), "type": types}
    with open(out, "w", encoding="utf-8") as f: json.dump(data, f, separators=(",", ":"), ensure_ascii=False)
    print({k: len(v) for k, v in data.items()}, {k: len(json.dumps(v, separators=(",", ":"))) for k, v in data.items()})
