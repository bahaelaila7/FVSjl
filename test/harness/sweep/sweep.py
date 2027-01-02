#!/usr/bin/env python3
"""sweep.py: runs the cases of a folder made by cases.py in live FVS and in FVSjl and compares all that both write (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/sweep.py <folder> ... [--processes N] [--only ID ...] [--keep] [--stop-at 100] [--hold] [--trace]

Every case gets a line in <folder>/results.jsonl: equal, different (with the places), or which program stopped. A run that was interrupted goes on where it was. Two
references run: live FVS, and FVS with the repairs of docs/patches that FVSjl has as well (FVS_REPAIRED). A case is equal when FVSjl agrees with the second one; "by" says whether live FVS gives the
same ("live") or not ("repaired"; "first" keeps what live FVS has instead). A third one (FVS_CLEAN) decides where FVS uses a variable that it has not set ("locals at 0"); it must have the same patches as the second one (patches.txt in both folders), or it is not used: FVSjl could be equal to it because a repair is missing in both. --keep leaves the folders of the cases that differ in <folder>/diff. --trace records in <folder>/trace which functions Julia
compiled, and in each result how many of them the case was the first to need ("new").
"""
import argparse, collections, json, os, queue, re, select, shutil, sqlite3, subprocess, sys, threading, time, traceback
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import classes, evidence

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.environ.get("FVSJL_ROOT", os.path.abspath(HERE + "/../../.."))
ORACLES = os.environ.get("FVS_ORACLES", "/workspace/.fvsup/oracles"); REPAIRED = os.environ.get("FVS_REPAIRED", "/workspace/.postswap/sweep-final/ref2")
INSECTS = os.environ.get("FVS_INSECTS", "/workspace/.postswap/sweep-final/ref4ins")   # the repaired reference with the models of insects and blister rust, which FVS is built without today
UNTRAPPED = os.environ.get("FVS_UNTRAPPED", REPAIRED + "_nt")                             # the same programs without the stop at an invalid number, division by 0, overflow and underflow
CLEAN = os.environ.get("FVS_CLEAN", "/workspace/.postswap/sweep-final/refclean")          # the repaired reference with all locals at 0 at the start of every call: nothing in it is undefined
_patches = lambda d: open(d + "/patches.txt").read() if os.path.exists(d + "/patches.txt") else None
CLEAN_OK = _patches(CLEAN) is not None and _patches(CLEAN) == _patches(REPAIRED)
UNLIKE = {"FVS_Cases": {"CaseID", "Version", "RunDateTime"}}                      # columns that hold the time or the program
# What DEBUG prints of variables that FVS has not set (unset.tsv). Each value is dropped on both sides; every other value of the line counts.
UNSET = [(m, re.compile(r, re.M)) for m, r, _ in (l.rstrip("\n").split("\t") for l in open(HERE + "/unset.tsv") if not l.startswith("#"))]
MARKS = {m.strip() for m, _ in UNSET} | {"FMSVOL", "HABTYP"}; ALWAYS = os.environ.get("FVS_CLEAN_ALL") == "1"
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")


def plain(text, seen=None, strict=False):
    """The lines without what must differ: date, time, version, case number. seen: gets what each rule of unset.tsv has matched. strict: without these rules."""
    text = UUID.sub("<case>", text)
    text = re.sub(r"\d\d-\d\d-\d{4}(S?) +\d\d:\d\d:\d\d(\.\d+)?", r"<time>\1", text)          # TT's head line has a letter of the title behind the date
    for mark, r in () if strict else UNSET:
        if mark not in text: continue
        if seen is not None: seen[mark.strip()] = [m.group() for m in r.finditer(text)]
        text = r.sub(lambda m: "".join(m.groups()), text)
    return [re.sub(r"VERSION +(ON +\()?[0-9a-f]{8} *(\) *)?(--)?", r"VERSION \1 ", l).rstrip() for l in text.replace("\r", "").split("\n")]


def commands(x, *own):
    """The runs of a case: one, or up to a stop point and on from its file. `own`: FVSjl's option for a file like FVS's, which loses what FVS loses (such as the ages of the trees)."""
    return [["--keywordfile=s.key"]] if not x.get("stop") else [["--keywordfile=s.key", f"--stoppoint={x['stop'][0]},{x['stop'][1]},stop.rst", *own], ["--restart=stop.rst"]]


def fvs(exe, d, x, limit):
    """Exit status of the Fortran program, or None and where it stopped."""
    rc = None
    for args in commands(x):
        if args[0].startswith("--restart") and not os.path.exists(d + "/stop.rst"): break           # the stop point was not reached
        p = subprocess.run(["sh", "-c", f'ulimit -c 0; ulimit -f 200000; {"ulimit -s unlimited; " if exe.startswith(CLEAN) else ""}exec timeout {limit} {exe} "$@"', "sh", *args], cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors="replace")
        if p.returncode not in (0, 10, 20, 30, 40, 50):
            where = " < ".join(m for m in re.findall(r" in (?:master\.0\.)?(\w+)", p.stderr)[:6] if m not in ("master", "main")); return None, f"{'no end' if p.returncode == 124 else p.returncode} {where}"
        rc = p.returncode
    return rc, ""


class Worker:
    def __init__(self, trace=None): self.p = None; self.trace = trace; self.starts = 0; self.at = 0

    def start(self):
        env = dict(os.environ, FVSJL_DB_NOSYNC="1"); self.starts += 1; self.at = 0
        self.file = f"{self.trace}-{self.starts}.jl" if self.trace else None
        self.p = subprocess.Popen(["julia", "-O1", "--startup-file=no", f"--project={ROOT}"] + ([f"--trace-compile={self.file}"] if self.file else []) + [HERE + "/worker.jl"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, bufsize=1, env=env)
        self.warm = collections.Counter()

    def new(self):
        """The number of functions compiled since the last call."""
        if not self.file or not os.path.exists(self.file): return 0
        with open(self.file, "rb") as h: h.seek(self.at); t = h.read()
        self.at += len(t); return t.count(b"\n")

    def run(self, variant, d, x, limit):
        if self.p is None or self.p.poll() is not None: self.start()
        self.p.stdin.write("\t".join([variant, d, "\x1e".join("\x1f".join(a) for a in commands(x, "--stopformat=fvs"))]) + "\n"); self.p.stdin.flush()
        ok, _, _ = select.select([self.p.stdout], [], [], limit if self.warm[variant] > 20 else limit + 600)       # the first cases of a variant compile
        l = self.p.stdout.readline() if ok else ""
        if not l.startswith("R "): self.p.kill(); self.p.wait(); self.p = None; return ("no end" if not ok else "process ended"), limit
        self.warm[variant] += 1; _, rc, t = l.split(); return int(rc), float(t)


def tables(path):
    if not os.path.exists(path): return {}
    c = sqlite3.connect(f"file:{path}?mode=ro", uri=True); c.text_factory = lambda b: b.decode("utf-8", "replace"); out = {}
    for (t,) in c.execute("SELECT name FROM sqlite_master WHERE type = 'table'").fetchall():
        q = c.execute(f'SELECT * FROM "{t}" ORDER BY rowid'); cols = [x[0] for x in q.description]; out[t] = (cols, q.fetchall())
    c.close(); return out


def list_units(key):
    """The files' units that the tree list cards ask for. Two units with one file: FVS writes over its own text (gfortran keeps a place for each unit), FVSjl keeps all of it."""
    return {float(l[20:30]) if re.fullmatch(r" *\d+\.?\d* *", l[20:30]) else 3.0 for l in key.split("\n") if l[:8].strip().upper() in ("TREELIST", "CUTLIST", "ATRTLIST")}


LOOSE = {"FMSVOL": " FMSVOL ISPC=",                     # SALVVOL prints these when FMEVSAL's DEBUG, never set (fmevmon.f:312), happens to be true: in the report, or before it is open in fort.1
         "HABTYP": " LEAVING HABTYP KODTYP"}             # DEBUG of the Region 6 HABTYP is not set when PVREF6 finds an error (ec/habtyp.f:87-111)


def scratch(l):
    """The scratch file of the reports, left behind by a stopped run, as GENPRT reads it (genrpt.f:77-93): each report's lines behind its number."""
    out = {}; block = False; n = 0
    for x in l:
        if block:
            if x.rstrip() == "$#*%": block = False
            else: out.setdefault(n, []).append(x.rstrip())
            continue
        n = int(x[1:6]) if x[1:6].strip().isdigit() else 0; t = x[7:].rstrip()
        if t == "$#*%": block = True
        elif n > 0: out.setdefault(n, []).append(t)
    return [f"{k} {t}" for k in sorted(out) for t in out[k]]


def lines(d, f, key, code="utf-8", seen=None, strict=False):
    """What counts of a text file of the run in folder d."""
    with open(f"{d}/{f}", "rb") as h: l = plain(h.read().decode(code, "replace"), seen, strict)
    if f.endswith("_genrpt.txt"): return scratch(l)
    if "\nDEBUG" in key.upper() or strict: return l
    if seen is not None: seen.update({n: [x for x in l if x.startswith(m)] for n, m in LOOSE.items()})
    return [x for x in l if not x.startswith(tuple(LOOSE.values()))]


def outputs(d, key):
    """The files that the run in folder d has left. s.trl with two units for one file is compared in a run of its own (one_unit)."""
    return {f for f in os.listdir(d) if f not in {"s.key", "s.tre", "stands.db", "jl_error.txt", "stop.rst"} and not (f == "s.trl" and len(list_units(key)) > 1)}


def excused(d, f, key):
    """The rule by which the FVS run in folder d may have the file f and FVSjl not; None if there is none. A file that only FVSjl has, or both with different text, always counts."""
    if f == "fort.97" and os.path.exists(d + "/added.kcp"): key += "\n" + open(d + "/added.kcp", encoding="latin-1").read()      # the cards behind ADDFILE (cases.py)
    if f == "fort.97" and re.search(r"(?im)^DFTM *$", key): return "fort.97"                      # the scratch file of the tussock moth (unit 10, dftmin.f:91): the insect reference has it on unit 97, which nothing opens; TMOUT copies it into the report
    if f == "fort.16": return "fort.16"                                                       # written to the unit of the report after a fatal error or a stop has closed it (cmdline.f FILCLOSE); FVSjl ends there
    if os.path.exists(d + "/stop.rst") and f in ("s_genrpt.txt", "fort.93"): return f         # the scratch file of the reports, kept from the first part of a stopped run (its reports are in s.out), and the mistletoe
    if f.startswith("fort.") and f != "fort.13" and not any(x.strip() for x in lines(d, f, key)): return "empty fort file"      # tables that FVS writes to a unit that is not open (misprt.f:675-682). Empty: FVS has read from a unit that is not open
    if f.endswith(("_RegenRpt.txt", "_genrpt.txt")) and os.path.getsize(f"{d}/{f}") == 0: return "empty scratch file"           # left behind when the keywords end ahead of PROCESS
    return None


def one_unit(key):
    """The keywords with every tree list card on unit 3. With two units for one file FVS writes over its own text (gfortran keeps a place for each unit), FVSjl keeps all of it."""
    return "\n".join(l[:20] + "         3" + l[30:] if l[:8].strip().upper() in ("TREELIST", "CUTLIST", "ATRTLIST") and re.fullmatch(r" *\d+\.?\d* *", l[20:30]) else l for l in key.split("\n"))


def compare(a, b, used=None, only=None, strict=False):
    """The places where two folders differ, a from FVS and b from FVSjl: [(file or table, column or kind, number, example)]. used: a set that gets the rules without which there would be a difference."""
    used = set() if used is None else used; out = []; key = open(a + "/s.key").read(); fa, fb = outputs(a, key), outputs(b, key)
    if only: fa &= {only}; fb &= {only}
    for f in sorted(fa - fb):
        r = excused(a, f, key)
        if r: used.add(r); fa.discard(f)
    for f in sorted(fa ^ fb): out.append((f, "only in " + ("live" if f in fa else "FVSjl"), 1, str(os.path.getsize(f"{a if f in fa else b}/{f}"))))
    for f in sorted(fa & fb):
        if f.endswith(".db"):
            ta, tb = tables(f"{a}/{f}"), tables(f"{b}/{f}")
            for t in sorted(set(ta) ^ set(tb)): out.append((t, "table only in " + ("live" if t in ta else "FVSjl"), 1, ""))
            for t in sorted(set(ta) & set(tb)):
                (ca, ra), (cb, rb) = ta[t], tb[t]
                if ca != cb: out.append((t, "columns", 1, str(set(ca) ^ set(cb))[:200])); continue
                if len(ra) != len(rb): out.append((t, "rows", abs(len(ra) - len(rb)), f"{len(ra)} {len(rb)}"))
                for j, col in enumerate(ca):
                    if col == "CaseID" or col in UNLIKE.get(t, ()): continue
                    bad = [(x[j], y[j]) for x, y in zip(ra, rb) if x[j] != y[j]]
                    if bad and t.startswith("FVS_Stats_Species") and col.startswith("Species") and "SPCODES" in key.upper():      # dbsstats.f compares two letters: for a code of three or four its three names are not set
                        k = cb.index("SpeciesFVS"); left = [(x[j], y[j]) for x, y in zip(ra, rb) if x[j] != y[j] and len(str(y[k]).strip()) <= 2]
                        if len(left) < len(bad): used.add("names of a long species code"); bad = left
                    if bad: out.append((t, col, len(bad), f"{bad[0][0]} {bad[0][1]}"))
        else:
            sa, sb = {}, {}; la, lb = lines(a, f, key, seen=sa, strict=strict), lines(b, f, key, seen=sb, strict=strict)
            used |= {r for r in {*sa, *sb} if sa.get(r, []) != sb.get(r, [])}
            bad = [(x, y) for x, y in zip(la, lb) if x != y]
            if len(la) != len(lb): out.append((f, "lines", abs(len(la) - len(lb)), f"{len(la)} {len(lb)}"))
            if bad: out.append((f, "text", len(bad), f"{bad[0][0].strip()[:110]} | {bad[0][1].strip()[:110]}"))
    return out


def one(x, w, folder, k, limit, keep):
    ds = {n: f"{folder}/w{k}/{n}" for n in ("live", "jl", "repaired")}; v = x["variant"]

    def fresh(n, key=x["key"]):
        d = ds[n]; shutil.rmtree(d, ignore_errors=True); os.makedirs(d); os.link(x.get("db", folder + "/stands.db"), d + "/stands.db")
        for f, t in dict(x.get("files", {}), **{"s.key": key}).items(): open(f"{d}/{f}", "w").write(t)
        return d

    def against(n, rc):
        u = rules[n] = set(); diff = compare(ds[n], ds["jl"], u)
        if rc != rj: diff.insert(0, ("exit status", f"{rc} {rj}", 1, ""))
        return diff[:40]

    rules = {}; ins = x.get("insects"); live, second = (f"{INSECTS}/FVS{v.lower()}",) * 2 if ins else (f"{ORACLES}/FVS{v.lower()}_up", f"{REPAIRED}/FVS{v.lower()}")
    t = time.time(); rc, why = fvs(live, fresh("live"), x, limit); tl = time.time() - t; by = "insects" if ins else "live"
    r2, why2 = (rc, why) if ins else fvs(second, fresh("repaired"), x, limit)
    rj, tj = w.run(v, fresh("jl"), x, limit); jl = isinstance(rj, int) and rj != 99
    r = dict(id=x["id"], stand=x["stand"], form=x["form"], level=x["level"], live=rc, ref=r2, jl=rj, tl=round(tl, 2), tj=round(tj, 2), new=w.new()); r.update({"refused": x["refused"]} if x.get("refused") else {})
    diff = against("live", rc) if jl and rc is not None else None
    if r2 is None and rc is not None and jl and not ins and "-8" in why2 and os.path.exists(f"{UNTRAPPED}/FVS{v.lower()}"):      # only the corrected FVS stops, at a trap: the one that goes on
        r2, why2 = fvs(f"{UNTRAPPED}/FVS{v.lower()}", fresh("repaired"), x, limit); r["untrapped"] = True
    if r2 is not None and jl and not ins:                                                # the reference is FVS with the repairs that FVSjl has too; "first": what live FVS has instead
        d2 = against("repaired", r2)
        if diff or diff is None: r["first"] = diff[:6] if diff else why; by = "repaired"
        elif d2: by = "live, not repaired"                                   # equal to live FVS where the reference is not: a repair is missing in FVSjl
        diff, rc = d2, r2
    elif rc is None: rc = r2; why += " | " + why2
    if jl:                                                                               # before a second run changes the folders (classes.py)
        n = next((n for n, c in (("repaired", None if ins else r2), ("live", r["live"])) if c is not None), "jl")
        r.update(unread=classes.unread(ds[n], x), lacks=n != "jl" and classes.lacks(ds[n], ds["jl"]), inside=classes.inside(ds["jl"], rj))
        if x.get("wants") and n != "jl": e = evidence.evidence(ds[n]); r["acts"] = sorted(w for w in {*x["wants"]} if evidence.acted(e, w)); r["wants"] = x["wants"]     # only then the case counts for the extension
    err = open(ds["jl"] + "/jl_error.txt").read() if os.path.exists(ds["jl"] + "/jl_error.txt") else ""
    if not jl: r.update(state="FVSjl stops" if rc is not None else "both stop", error=(err or str(rj))[:1500], why=why)
    elif rc is None:
        r.update(state="FVS stops", why=why); exe = f"{UNTRAPPED}{'ins' if ins else ''}/FVS{v.lower()}"
        if "-8" in why and os.path.exists(exe):                                            # stopped by a trap, often where nothing is wrong (an underflow to 0): compared with the program that goes on. Different: its number may be none, FVS cannot run the case
            n = "live" if ins else "repaired"; r3, why3 = fvs(exe, fresh(n), x, limit); d3 = against(n, r3) if r3 is not None else [("stops", why3, 1, "")]
            r.update(untrapped=d3[:6]) if d3 else r.update(state="equal", by="no traps")
    else:
        if len(list_units(x["key"])) > 1:                                                 # the tree lists of the same case with one unit
            n = "live" if by in ("live", "insects") else "repaired"; key = one_unit(x["key"]); rules[n].add("s.trl, one unit")
            fvs(live if n == "live" else second, fresh(n, key), x, limit); w.run(v, fresh("jl", key), x, limit); diff += compare(ds[n], ds["jl"], only="s.trl")
        r["rules"] = sorted(rules["live" if by in ("live", "insects") else "repaired"])
        r.update(state="different" if diff else "equal", by=by, diff=diff, why=why)
    # Where a variable that FVS has not set may be the cause, the program in which every local starts at 0 decides, without the rules of unset.tsv. "clean": equal, or what is different there.
    if not ins and jl and CLEAN_OK and os.path.exists(f"{CLEAN}/FVS{v.lower()}") and (ALWAYS or r["state"] == "different" or MARKS & set(r.get("rules", ()))):
        if len(list_units(x["key"])) > 1: w.run(v, fresh("jl"), x, limit)
        r3, why3 = fvs(f"{CLEAN}/FVS{v.lower()}", fresh("repaired"), x, limit)
        d3 = compare(ds["repaired"], ds["jl"], strict=True) if r3 is not None else [("stops", why3, 1, "")]
        if r3 is not None and r3 != rj: d3.insert(0, ("exit status", f"{r3} {rj}", 1, ""))
        r["clean"] = d3[:12] or "equal"
        if r["state"] == "different" and not d3: r.update(state="equal", by="locals at 0")
    if keep and r["state"] in ("different", "FVSjl stops"): shutil.rmtree(f"{folder}/diff/{x['id']}", ignore_errors=True); shutil.copytree(f"{folder}/w{k}", f"{folder}/diff/{x['id']}")
    return {k: v for k, v in r.items() if k not in ("unread", "lacks", "inside") or v} | {"class": classes.classify(r)}


def run(folder, a, workers):
    """The cases of one folder that have no result yet; the number of each class."""
    path = folder + "/results.jsonl"; done = {json.loads(l)["id"] for l in open(path)} if os.path.exists(path) else set(); q = queue.Queue(); lock = threading.Lock(); n = collections.Counter()
    for x in map(json.loads, open(folder + "/cases.jsonl")):
        if (x["id"] in a.only) if a.only else (x["id"] not in done): q.put(x)
    total = q.qsize()
    if a.trace: os.makedirs(folder + "/trace", exist_ok=True)

    def lane(k):
        workers[k] = w = workers[k] or Worker(f"{folder}/trace/{k}" if a.trace else None)
        while n["different"] < a.stop_at and shutil.disk_usage(folder).free > a.free * 1e9:
            try: x = q.get_nowait()
            except queue.Empty: break
            for last in (False, True):                                                                  # once again after an error of this program (a folder that the system had not made yet)
                try: r = one(x, w, folder, k, a.limit, a.keep); break
                except Exception:
                    if last: r = {"id": x["id"], "stand": x["stand"], "form": x["form"], "level": x["level"], "live": None, "jl": None, "tl": 0, "tj": 0, "new": 0, "state": "harness", "error": traceback.format_exc()[-800:], "class": "different"}
            with lock:
                n[r["class"]] += 1
                with open(path, "a") as h: h.write(json.dumps(r) + "\n")
        shutil.rmtree(f"{folder}/w{k}", ignore_errors=True)
    th = [threading.Thread(target=lane, args=(k,)) for k in range(a.processes)]; [t.start() for t in th]; [t.join() for t in th]
    print(folder, "of", total, dict(n), flush=True); return n


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("folders", nargs="+", help="one after the other, in the same Julia processes"); a.add_argument("--processes", type=int, default=1); a.add_argument("--only", nargs="*"); a.add_argument("--keep", action="store_true")
    a.add_argument("--stop-at", type=int, default=100); a.add_argument("--hold", action="store_true", help="no further folder after one with a different case"); a.add_argument("--limit", type=int, default=60); a.add_argument("--trace", action="store_true")
    a.add_argument("--free", type=float, default=5, help="stop when less than this many GB of the disk are free"); a = a.parse_args(); workers = [None] * a.processes
    if not CLEAN_OK: print(f"{CLEAN} is not used: its patches.txt is missing or not that of {REPAIRED}", flush=True)
    for f in a.folders:
        n = run(os.path.abspath(f), a, workers)
        if a.hold and n["different"] or n["different"] >= a.stop_at: break
    for w in workers:
        if w and w.p: w.p.stdin.close(); w.p.wait()
