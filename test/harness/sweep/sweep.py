#!/usr/bin/env python3
"""sweep.py: runs the cases of a folder made by cases.py in live FVS and in FVSjl and compares all that both write (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/sweep.py <folder> [--processes N] [--only ID ...] [--keep] [--stop-at 100] [--trace]

Every case gets a line in <folder>/results.jsonl: equal, different (with the places), or which program stopped. A run that was interrupted goes on where it was. The first
reference is live FVS. If it crashes, or FVSjl differs from it, the build with the repairs of docs/patches (sweep_reference.patch and those before it) is the second one (FVS_REPAIRED): a case that agrees with that is equal, "by" says
"repaired", and "first" keeps what was different from live FVS. --keep leaves the folders of the cases that differ in <folder>/diff. --trace records in <folder>/trace which functions Julia
compiled, and in each result how many of them the case was the first to need ("new").
"""
import argparse, collections, json, os, queue, re, select, shutil, sqlite3, subprocess, threading, time, traceback

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.environ.get("FVSJL_ROOT", os.path.abspath(HERE + "/../../.."))
ORACLES = os.environ.get("FVS_ORACLES", "/workspace/.fvsup/oracles"); REPAIRED = os.environ.get("FVS_REPAIRED", "/workspace/.postswap/sweep-final/ref")
UNLIKE = {"FVS_Cases": {"CaseID", "Version", "RunDateTime"}}                      # columns that hold the time or the program
# What DEBUG prints of variables that FVS has not set, or not for this line. Each value is dropped on both sides; every other value of the line counts.
UNSET = [("HTTYPE,H,I1 = ", re.compile(r"(HTTYPE,H,I1 = .*?) +-?\d+ *$", re.M)),                                   # fvsvol.f:202, :371: the statement that sets I1 is a comment
         ("ENTERING NATCRS", re.compile(r"(ENTERING NATCRS .*?) [TF] [TF]( +-?\d+ *)$", re.M)),                       # vols.f:183: CTKFLG and BTKFLG come from NATCRS, printed at its entry
         ("LEAVING VOLS, I", re.compile(r"(LEAVING VOLS, I,CFV,BFV= +\d+) .*$", re.M)),                               # vols.f:502: ten places, also those without a tree ("IN VOLS" has the values of the trees)
         ("PFCOMP2", re.compile(r"( PFCOMP2) +\d\.\d+E\+(?:09|[1-3]\d) ")),                                               # ak/dgf.f:517: a local that only the species with a permafrost equation set
         ("MAP=", re.compile(r"(  TEMPH= .*? MAP=) +-?\d+ ")),                                                                # wc/htgf.f:409: MAPPHD is never set
         ("ENTERING FMPOFL", re.compile(r"(ENTERING FMPOFL CYCLE = *\d+ IYR= *\d+ FMD=)(?:\*{4}|   0)(?= *$)", re.M)),                        # fmpofl.f:138: FMD before the first FMCFMD of the run
         ("CALLING ESTAB: IDT=", re.compile(r"(CALLING ESTAB: IDT=)(?: *0|\d{5}|-\d+|\*+)(?=;)", re.M)),                              # esnutr.f: IDT is set only by a disturbance or a tally of this call
         ("-K = ", re.compile(r"((?:1ST|2ND)-K =) +(?:0|\d{7,}) ")),                                                         # wc/regent.f:528: K is not set in the calibration
         ("PROB(I),WK4(I)=", re.compile(r"(IN SDICLS I,IWHO,DBHSTAGE,PROB\(I\),WK4\(I\)= +\d+ +1 +\S+ +\S+) +\S+ *$", re.M))]  # sdicls.f: IWHO 1 does not use WK4
UNSET[-1:] = [UNSET[-1],
         ("IN MORTS I,ISPC,D,WK2,IORG=", re.compile(r"(IN MORTS, I=.*?RELDBH=) *[\d.*]+", re.M)),                                # op/morts.f:340: RELDBH1 is not set for a tree with ORGANON's mortality
         ("LV2ATV F", re.compile(r"( 9000 HTGF, HTG= *[\d.*]+ CON=) *[-\d.*]+", re.M)),                                        # bc/htgf.f:1647, regent.f:1407: of the version 2 equations
         ("LV2ATV F", re.compile(r"(REGENT: LSPPOK) [TF]", re.M))]
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")


def plain(text):
    """The lines without what must differ: date, time, version, case number."""
    text = UUID.sub("<case>", text)
    text = re.sub(r"\d\d-\d\d-\d{4}(S?) +\d\d:\d\d:\d\d(\.\d+)?", r"<time>\1", text)          # TT's head line has a letter of the title behind the date
    for mark, r in UNSET:
        if mark in text: text = r.sub(lambda m: "".join(m.groups()), text)
    return [re.sub(r"VERSION +(ON +\()?[0-9a-f]{8} *(\) *)?(--)?", r"VERSION \1 ", l).rstrip() for l in text.replace("\r", "").split("\n")]


def commands(x, *own):
    """The runs of a case: one, or up to a stop point and on from its file. `own`: FVSjl's option for a file like FVS's, which loses what FVS loses (such as the ages of the trees)."""
    return [["--keywordfile=s.key"]] if not x.get("stop") else [["--keywordfile=s.key", f"--stoppoint={x['stop'][0]},{x['stop'][1]},stop.rst", *own], ["--restart=stop.rst"]]


def fvs(exe, d, x, limit):
    """Exit status of the Fortran program, or None and where it stopped."""
    rc = None
    for args in commands(x):
        if args[0].startswith("--restart") and not os.path.exists(d + "/stop.rst"): break           # the stop point was not reached
        p = subprocess.run(["sh", "-c", f'ulimit -c 0; ulimit -f 200000; exec timeout {limit} {exe} "$@"', "sh", *args], cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors="replace")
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
        self.warm = 0

    def new(self):
        """The number of functions compiled since the last call."""
        if not self.file or not os.path.exists(self.file): return 0
        with open(self.file, "rb") as h: h.seek(self.at); t = h.read()
        self.at += len(t); return t.count(b"\n")

    def run(self, variant, d, x, limit):
        if self.p is None or self.p.poll() is not None: self.start()
        self.p.stdin.write("\t".join([variant, d, "\x1e".join("\x1f".join(a) for a in commands(x, "--stopformat=fvs"))]) + "\n"); self.p.stdin.flush()
        ok, _, _ = select.select([self.p.stdout], [], [], limit if self.warm > 20 else limit + 600)       # the first cases compile
        l = self.p.stdout.readline() if ok else ""
        if not l.startswith("R "): self.p.kill(); self.p.wait(); self.p = None; return ("no end" if not ok else "process ended"), limit
        self.warm += 1; _, rc, t = l.split(); return int(rc), float(t)


def tables(path):
    if not os.path.exists(path): return {}
    c = sqlite3.connect(f"file:{path}?mode=ro", uri=True); c.text_factory = lambda b: b.decode("utf-8", "replace"); out = {}
    for (t,) in c.execute("SELECT name FROM sqlite_master WHERE type = 'table'").fetchall():
        q = c.execute(f'SELECT * FROM "{t}" ORDER BY rowid'); cols = [x[0] for x in q.description]; out[t] = (cols, q.fetchall())
    c.close(); return out


def list_units(key):
    """The files' units that the tree list cards ask for. Two units with one file: FVS writes over its own text (gfortran keeps a place for each unit), FVSjl keeps all of it."""
    return {float(l[20:30]) if re.fullmatch(r" *\d+\.?\d* *", l[20:30]) else 3.0 for l in key.split("\n") if l[:8].strip().upper() in ("TREELIST", "CUTLIST", "ATRTLIST")}


def compare(a, b):
    """The places where two folders differ: [(file or table, column or kind, number, example)]."""
    out = []; key = open(a + "/s.key").read(); skip = {"s.trl"} if len(list_units(key)) > 1 else set(); fa, fb = ({f for f in os.listdir(d) if f not in ("s.key", "s.tre", "stands.db", "jl_error.txt", "stop.rst") and f not in skip and not f.startswith("fort.")} for d in (a, b))
    fa = {f for f in fa if f in fb or not (f.endswith("_RegenRpt.txt") and os.path.getsize(f"{a}/{f}") == 0)}      # a scratch file without a line that FVS leaves behind when the keywords end ahead of PROCESS
    if os.path.exists(b + "/stop.rst"): fa.discard("s_genrpt.txt"); fb.discard("s_genrpt.txt")                          # the scratch file of the reports, kept from the first part of a stopped run: its reports are in s.out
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
                    if bad: out.append((t, col, len(bad), f"{bad[0][0]} {bad[0][1]}"))
        else:
            la, lb = (plain(open(f"{d}/{f}", errors="replace").read()) for d in (a, b))
            if f == "s.out" and "\nDEBUG" not in key.upper(): la = [l for l in la if not l.startswith(" FMSVOL ISPC=")]       # SALVVOL prints these when FMEVSAL's DEBUG, never set (fmevmon.f:312), happens to be true
            if f == "s.out" and "\nDEBUG" not in key.upper(): la = [l for l in la if not l.startswith(" LEAVING HABTYP KODTYP")]       # DEBUG of the Region 6 HABTYP is not set when PVREF6 finds an error (ec/habtyp.f:87-111)
            bad = [(x, y) for x, y in zip(la, lb) if x != y]
            if len(la) != len(lb): out.append((f, "lines", abs(len(la) - len(lb)), f"{len(la)} {len(lb)}"))
            if bad: out.append((f, "text", len(bad), f"{bad[0][0].strip()[:110]} | {bad[0][1].strip()[:110]}"))
    return out


def one(x, w, folder, k, limit, keep):
    ds = {n: f"{folder}/w{k}/{n}" for n in ("live", "jl", "repaired")}; v = x["variant"]

    def fresh(n):
        d = ds[n]; shutil.rmtree(d, ignore_errors=True); os.makedirs(d); os.link(x.get("db", folder + "/stands.db"), d + "/stands.db")
        for f, t in dict(x.get("files", {}), **{"s.key": x["key"]}).items(): open(f"{d}/{f}", "w").write(t)
        return d

    def against(n, rc):
        diff = compare(ds[n], ds["jl"])
        if rc != rj: diff.insert(0, ("exit status", f"{rc} {rj}", 1, ""))
        return diff[:40]

    shutil.rmtree(ds["repaired"], ignore_errors=True)
    t = time.time(); rc, why = fvs(f"{ORACLES}/FVS{v.lower()}_up", fresh("live"), x, limit); tl = time.time() - t; by = "live"
    rj, tj = w.run(v, fresh("jl"), x, limit); jl = isinstance(rj, int) and rj != 99
    r = dict(id=x["id"], stand=x["stand"], form=x["form"], level=x["level"], live=rc, jl=rj, tl=round(tl, 2), tj=round(tj, 2), new=w.new())
    diff = against("live", rc) if jl and rc is not None else None
    if rc is None or diff or not jl:                                         # live FVS crashed, or is it a fault of FVS that FVSjl does not have?
        r2, why2 = fvs(f"{REPAIRED}/FVS{v.lower()}", fresh("repaired"), x, limit)
        if r2 is not None and jl:
            d2 = against("repaired", r2)
            if not d2 or diff is None: r["first"] = diff[:6] if diff else why; diff, by, rc = d2, "repaired", r2
        elif rc is None: rc = r2; why += " | " + why2
    err = open(ds["jl"] + "/jl_error.txt").read() if os.path.exists(ds["jl"] + "/jl_error.txt") else ""
    if not jl: r.update(state="FVSjl stops" if rc is not None else "both stop", error=(err or str(rj))[:1500], why=why)
    elif rc is None: r.update(state="FVS stops", why=why)
    else: r.update(state="different" if diff else "equal", by=by, diff=diff, why=why)
    if keep and r["state"] in ("different", "FVSjl stops"): shutil.rmtree(f"{folder}/diff/{x['id']}", ignore_errors=True); shutil.copytree(f"{folder}/w{k}", f"{folder}/diff/{x['id']}")
    return r


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("folder"); a.add_argument("--processes", type=int, default=1); a.add_argument("--only", nargs="*"); a.add_argument("--keep", action="store_true")
    a.add_argument("--stop-at", type=int, default=100); a.add_argument("--limit", type=int, default=60); a.add_argument("--trace", action="store_true")
    a.add_argument("--free", type=float, default=5, help="stop when less than this many GB of the disk are free"); a = a.parse_args(); folder = os.path.abspath(a.folder); path = folder + "/results.jsonl"
    done = {json.loads(l)["id"] for l in open(path)} if os.path.exists(path) else set(); q = queue.Queue(); lock = threading.Lock(); n = collections.Counter()
    for x in map(json.loads, open(folder + "/cases.jsonl")):
        if (x["id"] in a.only) if a.only else (x["id"] not in done): q.put(x)
    total = q.qsize()
    if a.trace: os.makedirs(folder + "/trace", exist_ok=True)

    def lane(k):
        w = Worker(f"{folder}/trace/{k}" if a.trace else None)
        while sum(n[s] for s in ("different", "FVSjl stops")) < a.stop_at and shutil.disk_usage(folder).free > a.free * 1e9:
            try: x = q.get_nowait()
            except queue.Empty: break
            try: r = one(x, w, folder, k, a.limit, a.keep)
            except Exception: r = dict(id=x["id"], stand=x["stand"], form=x["form"], level=x["level"], live=None, jl=None, tl=0, tj=0, new=0, state="harness", error=traceback.format_exc()[-800:])
            with lock:
                n[r["state"]] += 1
                with open(path, "a") as h: h.write(json.dumps(r) + "\n")
        if w.p: w.p.stdin.close(); w.p.wait()
        shutil.rmtree(f"{folder}/w{k}", ignore_errors=True)
    th = [threading.Thread(target=lane, args=(k,)) for k in range(a.processes)]; [t.start() for t in th]; [t.join() for t in th]
    print(folder, "of", total, dict(n))
