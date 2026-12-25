#!/usr/bin/env python3
"""Certification sweep: every FIA stand of every variant, once, on one frozen engine.

  cert_sweep.py run <dir> [workers] [variants]   start or resume (Ctrl-C / SIGTERM stops; finished chunks are kept)
  cert_sweep.py status <dir>                     progress and outcomes per variant
  cert_sweep.py digs <dir>                       every stand that is not identical to live FVS

<dir>/pop_<v>.txt lists the stands. Even positions run regime `none`, odd ones the variant's regimes in turn
(<dir>/regimes.txt); a second column in the stand list sets the regime instead. A chunk takes every K-th position, so each chunk samples the variant's whole range and all
variants advance together. ledger_fia.jl writes one row per stand; a stand that stops the process (endless loop,
crash) is recorded here from the marker file, and the chunk goes on after it. Nothing is skipped.
"""
import glob, os, shutil, signal, sqlite3, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__)); REPO = os.path.abspath(HERE + "/../../..")
CHUNK = int(os.environ.get("CHUNK", 4000)); DIGCAP = int(os.environ.get("DIGCAP", 100))
JL_TO = int(os.environ.get("JL_TO", 300))           # seconds without a new stand (live's own limit is LIVE_TO = 120)
START_TO = 1200                                     # the same during start-up: load, stand sub-database, compiling on the first stands
MIN_FREE = 8 << 30


def pops(d, only=None):
    regs = {f[0]: f[1:] for f in (l.split() for l in open(d + "/regimes.txt")) if f}
    for p in sorted(glob.glob(d + "/pop_*.txt")):
        v = p[-6:-4].upper()
        if not only or v in only:
            yield v, [l.split() for l in open(p) if l.strip()], regs.get(v, [])


def stride(n):
    k = max(1, -(-n // CHUNK))
    while k > 1 and any(k % q == 0 for q in range(2, int(k ** .5) + 1)) or k in (2, 3, 5, 7):
        k += 1                                      # prime and > 7, so a chunk meets every regime (2 x 4..7 of them)
    return k


def units(d, only=None):
    out = []
    for v, cns, regs in pops(d, only):
        K = stride(len(cns))
        for k in range(K):
            rows = [(cns[i][0], v, cns[i][1] if len(cns[i]) > 1 else regs[(i // 2) % len(regs)] if regs and i % 2 else "none") for i in range(k, len(cns), K)]
            if rows:
                out.append(((k + .5) / K, f"{v}:{k}/{K}", v, rows))
    return sorted(out, key=lambda u: u[:2])


def dbs(d):
    for p in sorted(glob.glob(d + "/w*.db")):
        yield sqlite3.connect(f"file:{p}?mode=ro", uri=True, timeout=30)


def query(d, sql):
    return [r for c in dbs(d) for r in c.execute(sql)]


class Sweep:
    def __init__(self, d, n, only):
        self.d, self.n, self.stop, self.lock = d, n, threading.Event(), threading.Lock()
        self.why = ""
        done = set(open(d + "/done.txt").read().split()) if os.path.exists(d + "/done.txt") else set()
        self.todo = [u for u in units(d, only) if u[1] not in done]

    def halt(self, why):
        self.why = self.why or why; self.stop.set()

    def record(self, w, v, mark, rc, hung):
        """Row for the stand that took the process down. True if there was one."""
        try:
            cn, rg, side = open(mark).read().split()
        except (OSError, ValueError):
            return False
        c = sqlite3.connect(f"{self.d}/w{w}.db", timeout=30)
        had = c.execute("select 1 from sweep where variant=? and cn=? and regime=?", (v, cn, rg)).fetchone()
        if not had:
            c.execute("insert into sweep (variant,cn,regime,n_cycles,bit_exact,div_cols,worst_col,signature,dig_class,swept_at) "
                      "values (?,?,?,0,0,?,'',?,'needs_dig',?)",
                      (v, cn, rg, f"process rc={rc} during {side}", "jl_timeout" if hung else "jl_crash", time.strftime("%FT%T")))
            c.commit()
        c.close()
        return not had

    def have(self, v):
        return set(query(self.d, f"select cn, regime from sweep where variant='{v}'"))

    def unit(self, w, u):
        _, uid, v, rows = u; wd = f"{self.d}/work{w}"; shutil.rmtree(wd, ignore_errors=True); os.makedirs(wd + "/tmp")
        lst, mark = wd + "/stands.txt", wd + "/mark"
        have = self.have(v)
        with open(lst, "w") as f:
            f.writelines("\t".join(r) + "\n" for r in rows if (r[0], r[2]) not in have)
        fails = 0
        while not self.stop.is_set():
            if os.path.exists(mark): os.remove(mark)
            env = dict(os.environ, SWEEP_DB=f"{self.d}/w{w}.db", SKIP_DONE="1", LEDGER=wd + "/ledger.csv", FIA_MARK=mark, TMPDIR=wd + "/tmp")
            with open(f"{self.d}/w{w}.log", "w") as log:
                p = subprocess.Popen(["nice", "-n", "10", "julia", "-t", "1", "--heap-size-hint=1500M", "--project=" + REPO,
                                      HERE + "/ledger_fia.jl", lst, v, "mix"], cwd=wd, env=env, stdout=log, stderr=log, start_new_session=True)
                t0 = seen = time.time(); hung = False; stands = 0
                while p.poll() is None:
                    time.sleep(1)
                    last = os.path.getmtime(mark) if os.path.exists(mark) else t0
                    if last != seen: seen, stands = last, stands + 1
                    hung = time.time() - last > (JL_TO if stands > 20 else START_TO)
                    if hung or self.stop.is_set():
                        try: os.killpg(p.pid, signal.SIGKILL)
                        except ProcessLookupError: pass
                        p.wait(); break
            if self.stop.is_set() and p.returncode != 0: return
            if p.returncode == 0: break
            if not self.record(w, v, mark, p.returncode, hung):
                fails += 1
                if fails == 3: return self.halt(f"worker {w} failed 3 times on {uid} without a stand to blame, see w{w}.log")
        else:
            return
        have = self.have(v)
        gone = [r[0] for r in rows if (r[0], r[2]) not in have]
        if gone: return self.halt(f"{uid}: {len(gone)} stands have no row, first {gone[0]}")
        with self.lock:
            with open(self.d + "/done.txt", "a") as f: f.write(uid + "\n")
            with open(self.d + "/progress.txt", "a") as f: f.write(f"{time.strftime('%F %T')} w{w} {uid} {len(rows)} stands {time.time() - t0:.0f}s\n")
            digs = sum(r[0] for r in query(self.d, "select count(*) from sweep where dig_class='needs_dig'"))
            if digs >= DIGCAP: self.halt(f"{digs} stands need a dig")
            if shutil.disk_usage(self.d).free < MIN_FREE: self.halt("disk almost full")

    def worker(self, w):
        while not self.stop.is_set():
            with self.lock:
                if not self.todo: return
                u = self.todo.pop(0)
            try: self.unit(w, u)
            except Exception as e: self.halt(f"worker {w}: {e!r}")

    def run(self):
        for s in (signal.SIGINT, signal.SIGTERM): signal.signal(s, lambda *_: self.halt("stopped by signal"))
        ts = [threading.Thread(target=self.worker, args=(i + 1,)) for i in range(self.n)]
        for t in ts: t.start(); time.sleep(2)
        for t in ts:
            while t.is_alive(): t.join(1)
        print("STOPPED: " + self.why if self.why else "COMPLETE"); status(self.d)
        return 1 if self.why else 0


def status(d):
    tot = {v: len(c) for v, c, _ in pops(d)}; out = {}
    for v, k, n in query(d, "select variant, dig_class, count(*) from sweep group by 1, 2"):
        out.setdefault(v, {}).setdefault(k, 0); out[v][k] += n
    n = sum(sum(o.values()) for o in out.values())
    print(f"{n} of {sum(tot.values())} stands ({100 * n / sum(tot.values()):.2f}%)")
    for v, t in tot.items():
        o = out.get(v, {}); print(f"  {v} {100 * sum(o.values()) / t:6.2f}%  " + "  ".join(f"{k} {c}" for k, c in sorted(o.items())))


def digs(d):
    for r in query(d, "select dig_class, signature, variant, regime, cn, worst_col, worst_cycle, max_rel_pct, max_abs_diff, div_cols "
                      "from sweep where dig_class <> 'bit_exact' order by 1, 2, 3, 4"): print(*r, sep="\t")


if __name__ == "__main__":
    if len(sys.argv) < 3: sys.exit(__doc__)
    cmd, d = sys.argv[1], os.path.abspath(sys.argv[2])
    if cmd == "run":
        sys.exit(Sweep(d, int(sys.argv[3]) if len(sys.argv) > 3 else os.cpu_count(), set(sys.argv[4].split(",")) if len(sys.argv) > 4 else None).run())
    {"status": status, "digs": digs}[cmd](d)
