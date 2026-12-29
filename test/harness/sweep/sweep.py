#!/usr/bin/env python3
"""sweep.py: runs the cases of a folder made by cases.py in live FVS and in FVSjl and compares all that both write (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/sweep.py <folder> [--processes N] [--only ID ...] [--keep] [--stop-at 100]

Every case gets a line in <folder>/results.jsonl: equal, different (with the places), or which program stopped. A run that was interrupted goes on where it was. When live FVS crashes, the
private build that has only the guard against the crash is the reference (FVS_GUARDED). --keep leaves the folders of the cases that differ in <folder>/diff.
"""
import argparse, collections, json, os, queue, re, select, shutil, sqlite3, subprocess, threading, time

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.abspath(HERE + "/../../..")
ORACLES = os.environ.get("FVS_ORACLES", "/workspace/.fvsup/oracles"); GUARDED = os.environ.get("FVS_GUARDED", "/workspace/.fvsup/tmp/guarded")
UNLIKE = {"FVS_Cases": {"CaseID", "Version", "RunDateTime"}}                      # columns that hold the time or the program
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")


def plain(text):
    """The lines without what must differ: date, time, version, case number."""
    text = UUID.sub("<case>", text)
    text = re.sub(r"\d\d-\d\d-\d{4}(S?) +\d\d:\d\d:\d\d(\.\d+)?", r"<time>\1", text)          # TT's head line has a letter of the title behind the date
    return [re.sub(r"VERSION +(ON +\()?[0-9a-f]{8} *(\) *)?(--)?", r"VERSION \1 ", l).rstrip() for l in text.replace("\r", "").split("\n")]


def live(variant, d, limit):
    for exe, name in ((f"{ORACLES}/FVS{variant.lower()}_up", "live"), (f"{GUARDED}/FVS{variant.lower()}", "guarded")):
        p = subprocess.run(["sh", "-c", f"ulimit -c 0; ulimit -f 200000; exec timeout {limit} {exe} --keywordfile=s.key"], cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors="replace")
        if p.returncode in (0, 10, 20, 30, 40, 50): return p.returncode, name, ""
        where = " < ".join(m for m in re.findall(r" in (?:master\.0\.)?(\w+)", p.stderr)[:6] if m not in ("master", "main"))
        why = f"{'no end' if p.returncode == 124 else p.returncode} {where}"
        if name == "live": first = why
        for f in os.listdir(d):
            if f not in ("s.key", "stands.db"): os.remove(f"{d}/{f}")
        if not os.path.exists(f"{GUARDED}/FVS{variant.lower()}"): break
    return None, "live", first


class Worker:
    def __init__(self): self.p = None

    def start(self):
        env = dict(os.environ, FVSJL_DB_NOSYNC="1")
        self.p = subprocess.Popen(["julia", "-O1", "--startup-file=no", f"--project={ROOT}", HERE + "/worker.jl"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, bufsize=1, env=env)
        self.warm = 0

    def run(self, variant, d, limit):
        if self.p is None or self.p.poll() is not None: self.start()
        self.p.stdin.write(f"{variant}\t{d}\n"); self.p.stdin.flush()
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
    return {float(l[20:30].strip() or 3) if re.fullmatch(r"[\d. ]*", l[20:30]) else 3.0 for l in key.split("\n") if l[:8].strip().upper() in ("TREELIST", "CUTLIST", "ATRTLIST")}


def compare(a, b):
    """The places where two folders differ: [(file or table, column or kind, number, example)]."""
    out = []; key = open(a + "/s.key").read(); skip = {"s.trl"} if len(list_units(key)) > 1 else set(); fa, fb = ({f for f in os.listdir(d) if f not in ("s.key", "stands.db", "jl_error.txt") and f not in skip and not f.startswith("fort.")} for d in (a, b))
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
            bad = [(x, y) for x, y in zip(la, lb) if x != y]
            if len(la) != len(lb): out.append((f, "lines", abs(len(la) - len(lb)), f"{len(la)} {len(lb)}"))
            if bad: out.append((f, "text", len(bad), f"{bad[0][0].strip()[:110]} | {bad[0][1].strip()[:110]}"))
    return out


def one(x, w, folder, k, limit, keep):
    ds = [f"{folder}/w{k}/{n}" for n in ("live", "jl")]
    for d in ds:
        shutil.rmtree(d, ignore_errors=True); os.makedirs(d); os.link(folder + "/stands.db", d + "/stands.db"); open(d + "/s.key", "w").write(x["key"])
    t = time.time(); rc, by, why = live(x["variant"], ds[0], limit); tl = time.time() - t
    rj, tj = w.run(x["variant"], ds[1], limit); r = dict(id=x["id"], stand=x["stand"], level=x["level"], live=rc, by=by, jl=rj, tl=round(tl, 2), tj=round(tj, 2))
    err = open(ds[1] + "/jl_error.txt").read() if os.path.exists(ds[1] + "/jl_error.txt") else ""
    if rj == 99 or isinstance(rj, str): r.update(state="FVSjl stops" if rc is not None else "both stop", error=(err or str(rj))[:1500], why=why)
    elif rc is None: r.update(state="FVS stops", why=why)
    else:
        diff = compare(*ds)
        if rc != rj: diff.insert(0, ("exit status", f"{rc} {rj}", 1, ""))
        r.update(state="different" if diff else "equal", diff=diff[:40], why=why)
    if keep and r["state"] in ("different", "FVSjl stops"): shutil.rmtree(f"{folder}/diff/{x['id']}", ignore_errors=True); shutil.copytree(f"{folder}/w{k}", f"{folder}/diff/{x['id']}")
    return r


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("folder"); a.add_argument("--processes", type=int, default=1); a.add_argument("--only", nargs="*"); a.add_argument("--keep", action="store_true")
    a.add_argument("--stop-at", type=int, default=100); a.add_argument("--limit", type=int, default=60); a = a.parse_args(); folder = os.path.abspath(a.folder); path = folder + "/results.jsonl"
    done = {json.loads(l)["id"] for l in open(path)} if os.path.exists(path) else set(); q = queue.Queue(); lock = threading.Lock(); n = collections.Counter()
    for x in map(json.loads, open(folder + "/cases.jsonl")):
        if (x["id"] in a.only) if a.only else (x["id"] not in done): q.put(x)
    total = q.qsize()

    def lane(k):
        w = Worker()
        while sum(n[s] for s in ("different", "FVSjl stops")) < a.stop_at:
            try: x = q.get_nowait()
            except queue.Empty: break
            r = one(x, w, folder, k, a.limit, a.keep)
            with lock:
                n[r["state"]] += 1
                with open(path, "a") as h: h.write(json.dumps(r) + "\n")
        if w.p: w.p.stdin.close(); w.p.wait()
        shutil.rmtree(f"{folder}/w{k}", ignore_errors=True)
    th = [threading.Thread(target=lane, args=(k,)) for k in range(a.processes)]; [t.start() for t in th]; [t.join() for t in th]
    print(folder, "of", total, dict(n))
